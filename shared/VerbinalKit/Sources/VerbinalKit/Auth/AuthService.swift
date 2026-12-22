// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import os.log

/// Where the sign-in is kept between launches: the Keychain, or a test's own.
public protocol CredentialStore: Sendable {
    /// A nil password removes one stored before.
    func save(token: String, username: String, password: String?)
    func clear()
}

public struct KeychainCredentialStore: CredentialStore {
    public init() {}

    public func save(token: String, username: String, password: String?) {
        KeychainStorage.saveCredentials(token: token, username: username, password: password)
    }

    public func clear() { KeychainStorage.clearToken() }
}

public final class AuthService: Sendable {
    private let network: NetworkClient
    /// Where the services are, read on each request (plan 53 A2).
    private let endpointsSource: any EndpointsSource
    private var endpoints: APIEndpoints { endpointsSource.current }
    private let credentials: any CredentialStore
    /// Sign-ins and sign-outs so far: a request CADC answers late must not
    /// undo one made while it was out.
    private struct Generation: Sendable {
        var signIns = 0
        var signOuts = 0
    }
    private let generation = OSAllocatedUnfairLock(initialState: Generation())
    private let logger = Logger(subsystem: "com.codebg.Verbinal", category: "Auth")

    public init(network: NetworkClient, endpoints: any EndpointsSource = APIEndpoints(),
                credentials: any CredentialStore = KeychainCredentialStore()) {
        self.network = network
        self.endpointsSource = endpoints
        self.credentials = credentials
    }

    /// Logs in with username/password. Returns an AuthResult.
    public func login(username: String, password: String, rememberMe: Bool = true) async -> AuthResult {
        let signOuts = generation.withLock { $0.signOuts }
        do {
            // POST form-urlencoded to /ac/login — response is plain text token.
            // `allowAuthRetry: false`: a 401 here means bad credentials, and
            // the interceptor's recovery path runs THIS flow — re-entering it
            // would recurse (see NetworkClient.get's allowAuthRetry note).
            let (data, _) = try await network.post(
                endpoints.loginURL,
                formData: ["username": username, "password": password],
                allowAuthRetry: false
            )

            guard let token = String(data: data, encoding: .utf8)?
                .trimmingCharacters(in: .whitespacesAndNewlines),
                  !token.isEmpty else {
                return AuthResult(success: false, errorMessage: "Empty token received")
            }

            guard !Task.isCancelled, generation.withLock({ $0.signOuts }) == signOuts else {
                return AuthResult(success: false, errorMessage: Self.signedOutMeanwhile)
            }

            // Set token on network client for subsequent requests
            await network.setToken(token)

            // Get canonical username from /whoami (case-sensitive for storage paths).
            // Not validateToken(): the sign-in holds whether or not /whoami answers.
            let canonicalUsername: String
            if let apiUsername = try? await network.getText(endpoints.whoAmIURL, allowAuthRetry: false),
               !apiUsername.isEmpty {
                canonicalUsername = apiUsername
            } else {
                canonicalUsername = username.lowercased()
            }

            // Persist token + username (+ optionally password) to Keychain.
            //
            // Remember-me ON → also save the password so silentReauth
            // can re-login when the CADC token expires *or* when the
            // app is rebuilt in dev (a frequent symptom: token TTL
            // shorter than the developer's iteration cycle, or
            // signing-config drift invalidating the previously stored
            // token). Off → token + username only; the older
            // saveCredentials variant defensively wipes any
            // previously stored password.
            //
            // Stored under kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
            // so the password is readable only by this app's Keychain
            // access group on this device, while unlocked.
            let kept = rememberMe ? password : nil
            let cancelled = Task.isCancelled
            // Checked and written under one lock, so a sign-out cannot fall between.
            let saved = generation.withLock { generation in
                guard !cancelled, generation.signOuts == signOuts else { return false }
                generation.signIns += 1
                credentials.save(token: token, username: canonicalUsername, password: kept)
                return true
            }
            guard saved else {
                await drop(token)
                return AuthResult(success: false, errorMessage: Self.signedOutMeanwhile)
            }

            // Fetch user info. No 401 recovery: it signs in again, or out,
            // over the sign-in just made.
            let userInfo = await getUserInfo(username: canonicalUsername, allowAuthRetry: false)

            return AuthResult(
                success: true,
                token: token,
                username: canonicalUsername,
                userInfo: userInfo
            )
        } catch let error as NetworkError {
            if case .unauthorized = error {
                return AuthResult(
                    success: false,
                    errorMessage: "Invalid username or password.",
                    isCredentialRejection: true
                )
            }
            return AuthResult(
                success: false,
                errorMessage: error.localizedDescription,
                isCredentialRejection: false
            )
        } catch {
            return AuthResult(
                success: false,
                errorMessage: error.localizedDescription,
                isCredentialRejection: false
            )
        }
    }

    /// Validates a token by calling /whoami with it, on that request alone:
    /// the token requests carry changes only when CADC accepts this one,
    /// and is never cleared here — a check of an older token must not undo
    /// a newer sign-in (plan 52 E1). Returns `.valid(username)`, `.expired`,
    /// `.unavailable(note)` or `.networkError`.
    ///
    /// Waits `RequestTimeout.lookup`, not the standard timeout: this call
    /// gates the launch spinner, and on a half-dead network (associated
    /// Wi-Fi, no upstream) the person would otherwise stare at "Checking
    /// authentication…" for minutes.
    ///
    /// `allowAuthRetry: false` is load-bearing: this call is what the
    /// `onUnauthorized` interceptor runs to decide whether a 401'd request
    /// deserves a retry. If the probe itself went through the interceptor,
    /// an expired token would recurse 401 → validate → 401 → … forever,
    /// pinning app launch on the "Checking authentication…" spinner.
    public func validateToken(_ token: String) async -> TokenValidation {
        let before = generation.withLock { $0 }
        // The header set here goes wherever the URL says, so the URL is checked here.
        let whoAmI = endpoints.whoAmIURL
        guard await network.mayCarryToken(URL(string: whoAmI)) else {
            return .networkError(String(localized: "CADC's account service is not on a trusted host"))
        }
        do {
            let username = try await network.getText(
                whoAmI,
                additionalHeaders: ["Authorization": "Bearer \(token)"],
                timeout: RequestTimeout.lookup,
                allowAuthRetry: false
            )
            guard !username.isEmpty else { return .expired }
            let after = generation.withLock { $0 }
            guard after.signOuts == before.signOuts else { return .networkError(Self.signedOutMeanwhile) }
            // A newer sign-in's token is not replaced by the one checked here.
            if after.signIns == before.signIns {
                await network.setToken(token)
                if generation.withLock({ $0.signOuts }) != before.signOuts { await drop(token) }
            }
            return .valid(username)
        } catch let error as NetworkError {
            switch error {
            case .unauthorized:
                return .expired
            case .httpError(let code, _) where code == 403:
                // A refusal is an expiry — unless the account service says it
                // is not available, as a read-only one refuses every token.
                if let why = await accountServiceUnavailable() { return .unavailable(why) }
                return .expired
            default:
                // Actual network failure
                return .networkError(error.localizedDescription)
            }
        } catch {
            return .networkError(error.localizedDescription)
        }
    }

    private static var signedOutMeanwhile: String { String(localized: "Signed out before CADC answered") }

    /// Takes a token no longer wanted off the requests, unless another has replaced it.
    private func drop(_ token: String) async {
        if await network.token == token { await network.setToken(nil) }
    }

    /// Why CADC's account service is not available, as its VOSI availability
    /// says; nil when it is, or when it cannot say.
    public func accountServiceUnavailable() async -> String? {
        let url = endpoints.availabilityURL(of: ServiceCapability.whoami.resourceID, else: endpoints.loginBaseURL)
        guard let (data, _) = try? await network.get(url, accept: "text/xml", timeout: RequestTimeout.lookup, allowAuthRetry: false),
              let said = VOSIAvailability(data), !said.available else { return nil }
        return said.note ?? "not available"
    }

    /// Fetches user profile info from the CADC user service (XML response).
    public func getUserInfo(username: String, allowAuthRetry: Bool = true) async -> UserInfo? {
        do {
            let (data, _) = try await network.get(endpoints.userURL(username), accept: "text/xml",
                                                  allowAuthRetry: allowAuthRetry)
            guard let xmlString = String(data: data, encoding: .utf8) else { return nil }
            logger.debug("User XML response: \(xmlString, privacy: .private)")
            return parseUserXML(xmlString, username: username)
        } catch {
            logger.warning("Failed to fetch user info: \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }

    /// Parses CADC user XML to extract profile details; nil when it holds
    /// none, as an error page does. An empty element is no detail.
    private func parseUserXML(_ xml: String, username: String) -> UserInfo? {
        guard let root = try? XMLTreeElement.parse(Data(xml.utf8)) else { return nil }
        let elements = root.descendants
        func detail(_ name: String) -> String? {
            let text = elements.first { $0.name == name }?.text.trimmingCharacters(in: .whitespacesAndNewlines)
            return text?.isEmpty == false ? text : nil
        }
        let firstName = detail("firstName")
        let lastName = detail("lastName")
        let email = detail("email")
        let institute = detail("institute")
        guard firstName != nil || lastName != nil || email != nil || institute != nil else { return nil }

        logger.debug("Parsed user: firstName=\(firstName ?? "nil", privacy: .private) lastName=\(lastName ?? "nil", privacy: .private)")

        return UserInfo(
            username: username,
            email: email,
            firstName: firstName,
            lastName: lastName,
            institute: institute
        )
    }

    /// Clears auth state.
    public func logout() async {
        generation.withLock { generation in
            generation.signOuts += 1
            credentials.clear()
        }
        await network.setToken(nil)
    }
}

public struct AuthResult: Sendable {
    public var success: Bool
    public var token: String?
    public var username: String?
    public var userInfo: UserInfo?
    public var errorMessage: String?
    /// `true` only when the server rejected the credentials (HTTP 401).
    /// Transient network / 5xx failures leave this `false` so callers
    /// like `silentReauth` do not burn a stored password on a blip.
    public var isCredentialRejection: Bool

    public init(
        success: Bool,
        token: String? = nil,
        username: String? = nil,
        userInfo: UserInfo? = nil,
        errorMessage: String? = nil,
        isCredentialRejection: Bool = false
    ) {
        self.success = success
        self.token = token
        self.username = username
        self.userInfo = userInfo
        self.errorMessage = errorMessage
        self.isCredentialRejection = isCredentialRejection
    }
}

public enum TokenValidation: Sendable {
    case valid(String)
    case expired
    case networkError(String)
    /// CADC refused to confirm it while its account service says it is not
    /// available — "service is in read-only mode": not an expiry (plan 52 E4).
    case unavailable(String)
}
