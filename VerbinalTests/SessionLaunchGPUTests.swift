// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
import VerbinalKit
@testable import Verbinal

/// Plan 41 step 3, plan 42 step 2: the Standard tab takes one GPU or none —
/// its Use a GPU, Settings' default; the Advanced tab, a relaunch and
/// launch_session take the counts the context offers; none at all when the
/// platform offers none.
@MainActor
final class SessionLaunchGPUTests: XCTestCase {

    override func tearDown() {
        MockURLProtocol.requestHandler = nil
        super.tearDown()
    }

    /// What the form posted, by its fields; and the context the network
    /// answers, which a test can change.
    private final class Network: @unchecked Sendable {
        private let lock = NSLock()
        private var forms: [[String: String]] = []
        private var contextBody = #"{"cores": {"default": 1, "options": [1, 2]}, "memoryGB": {"default": 4, "options": [4, 8]}}"#
        func add(_ form: [String: String]) { lock.withLock { forms.append(form) } }
        var last: [String: String]? { lock.withLock { forms.last } }
        var context: String {
            get { lock.withLock { contextBody } }
            set { lock.withLock { contextBody = newValue } }
        }
    }

    /// The real form and service, over a network that answers the catalogue,
    /// the context and a session id, and keeps what was posted; the form
    /// offering `offer`.
    private func form(offer: GPUOffer, loaded: Bool = true) -> (SessionLaunchModel, Network) {
        let network = Network()
        MockURLProtocol.requestHandler = { request in
            let url = request.url!.absoluteString
            let body: String
            if url.hasSuffix("/v1/context") { body = network.context }
            else if url.hasSuffix("/v1/image") || url.hasSuffix("/v1/repository") { body = "[]" }
            else { network.add(Self.fields(request)); body = #"["sess-1"]"# }
            return (HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, Data(body.utf8))
        }
        let client = NetworkClient(session: MockURLProtocol.mockSession())
        let model = SessionLaunchModel(sessionService: SessionService(network: client), imageService: ImageService(network: client),
                                       recentLaunchStore: RecentLaunchStore())
        model.selectedImage = ImageParser.parse(RawImage(id: "images.canfar.net/skaha/notebook:1.0", types: ["notebook"]))
        model.sessionName = "gpu-test"
        if loaded {
            model.coreOptions = [1, 2, 4]
            model.ramOptions = [4, 8, 16]
        }
        model.gpuOffer = offer
        return (model, network)
    }

    private nonisolated static func fields(_ request: URLRequest) -> [String: String] {
        var body = request.httpBody ?? Data()
        if body.isEmpty, let stream = request.httpBodyStream {
            stream.open()
            defer { stream.close() }
            var buffer = [UInt8](repeating: 0, count: 4096)
            while stream.hasBytesAvailable {
                let read = stream.read(&buffer, maxLength: buffer.count)
                guard read > 0 else { break }
                body.append(buffer, count: read)
            }
        }
        var fields: [String: String] = [:]
        for pair in String(decoding: body, as: UTF8.self).split(separator: "&") {
            let kv = pair.split(separator: "=", maxSplits: 1).map { String($0).removingPercentEncoding ?? String($0) }
            if kv.count == 2 { fields[kv[0]] = kv[1] }
        }
        return fields
    }

    private let staging = GPUOffer(counts: Array(1...7))

    // MARK: - The form

    /// Ticked in Flexible: the form becomes Fixed, and the launch asks for
    /// one GPU with resourceType=custom — the combination Skaha takes.
    func testTheCheckboxSendsOneGPU() async throws {
        let (model, posted) = form(offer: staging)
        XCTAssertEqual(model.resourceType, "flexible")
        model.usesAGPU = true
        XCTAssertEqual(model.resourceType, "fixed", "ticking it makes the resources Fixed")
        XCTAssertEqual(model.gpus, 1)
        await model.launch(from: .standard)
        let sent = try XCTUnwrap(posted.last)
        XCTAssertEqual(sent["gpus"], "1")
        XCTAssertEqual(sent["resourceType"], "custom")
    }

    func testNoTickSendsNoGPUs() async throws {
        let (model, posted) = form(offer: staging)
        model.resourceType = "fixed"
        await model.launch(from: .standard)
        XCTAssertNil(try XCTUnwrap(posted.last)["gpus"])
        model.usesAGPU = true
        model.usesAGPU = false
        XCTAssertEqual(model.resourceType, "fixed", "unticking leaves Fixed as it is")
        await model.launch(from: .standard)
        XCTAssertNil(try XCTUnwrap(posted.last)["gpus"])
    }

    func testNoOfferDisablesAndClearsTheTick() async throws {
        let (model, posted) = form(offer: staging)
        model.usesAGPU = true
        model.gpuOffer = .none
        XCTAssertFalse(model.usesAGPU, "a tick from before is cleared")
        model.usesAGPU = true
        XCTAssertFalse(model.usesAGPU, "it cannot be ticked")
        await model.launch(from: .standard)
        XCTAssertNil(try XCTUnwrap(posted.last)["gpus"])
    }

    /// The context refreshes: the offer arrives, and the checkbox works —
    /// through the form's own loading, as a refresh brings it.
    func testAnOfferArrivingEnablesTheCheckbox() async throws {
        let (model, network) = form(offer: .none, loaded: false)
        await model.loadImagesAndContext()
        XCTAssertEqual(model.gpuOffer, .none)
        model.usesAGPU = true
        XCTAssertFalse(model.usesAGPU)
        network.context = #"{"cores": {"default": 1, "options": [1, 2]}, "memoryGB": {"default": 4, "options": [4, 8]}, "gpus": {"options": [1, 2, 3, 4, 5, 6, 7]}}"#
        await model.loadImagesAndContext()
        XCTAssertEqual(model.gpuOffer, staging)
        model.usesAGPU = true
        XCTAssertTrue(model.usesAGPU)
    }

    /// A count of more than one — a saved default from a picker that had
    /// offered 7, or Advanced's — launched from Standard is one.
    func testASavedDefaultOfSeveralGPUsGivesOne() async throws {
        let (model, posted) = form(offer: staging)
        model.apply(LaunchResources(type: "fixed", cores: 2, ram: 8, gpus: nil))
        model.gpus = 7
        await model.launch(from: .standard)
        XCTAssertEqual(try XCTUnwrap(posted.last)["gpus"], "1", "an interactive session takes at most one")
    }

    // MARK: - Advanced

    private func advanced(_ model: SessionLaunchModel) {
        model.customImageUrl = "images.canfar.net/me/llm-server:1.0"
        model.resourceType = "fixed"
    }

    func testAdvancedSendsTheCountChosen() async throws {
        let (model, posted) = form(offer: staging)
        advanced(model)
        model.gpus = 4
        await model.launch(from: .advanced)
        let sent = try XCTUnwrap(posted.last)
        XCTAssertEqual(sent["gpus"], "4")
        XCTAssertEqual(sent["image"], "images.canfar.net/me/llm-server:1.0")
    }

    func testStandardSendsOneAfterAdvancedChoseFour() async throws {
        let (model, posted) = form(offer: staging)
        advanced(model)
        model.gpus = 4
        XCTAssertTrue(model.usesAGPU, "Standard's checkbox shows it ticked")
        await model.launch(from: .standard)
        XCTAssertEqual(try XCTUnwrap(posted.last)["gpus"], "1")
    }

    /// "Launch (Custom Image)" had left the model on the custom image: the
    /// Standard tab's Launch Session then launched it, not the image chosen.
    func testAStandardLaunchAfterAnAdvancedOneLaunchesTheCatalogueImage() async throws {
        let (model, posted) = form(offer: staging)
        advanced(model)
        await model.launch(from: .advanced)
        XCTAssertEqual(try XCTUnwrap(posted.last)["image"], "images.canfar.net/me/llm-server:1.0")
        await model.launch(from: .standard)
        XCTAssertEqual(try XCTUnwrap(posted.last)["image"], "images.canfar.net/skaha/notebook:1.0")
    }

    func testAdvancedStepsThroughTheOptions() async throws {
        let (model, posted) = form(offer: GPUOffer(options: [1, 2, 4]))
        advanced(model)
        model.gpus = model.gpuOffer.step(from: 2, up: true)
        XCTAssertEqual(model.gpus, 4)
        await model.launch(from: .advanced)
        XCTAssertEqual(try XCTUnwrap(posted.last)["gpus"], "4")
        model.gpuOffer = GPUOffer(options: [1, 2])
        XCTAssertEqual(model.gpus, 0, "a count no longer offered is cleared")
    }

    // MARK: - A relaunch

    private func recorded(gpus: Int) -> RecentLaunch {
        RecentLaunch(name: "old", type: "notebook", image: "images.canfar.net/skaha/notebook:1.0",
                     resourceType: "fixed", cores: 2, ram: 8, gpus: gpus)
    }

    func testARelaunchKeepsAnOfferedCount() async throws {
        let (model, posted) = form(offer: staging)
        let launched = await model.relaunch(recorded(gpus: 4))
        XCTAssertTrue(launched)
        XCTAssertEqual(try XCTUnwrap(posted.last)["gpus"], "4")
        XCTAssertEqual(model.launchStatus, "Session relaunched!")
    }

    func testARelaunchTakesTheLargestOfferedBelow() async throws {
        let (model, posted) = form(offer: GPUOffer(options: [1, 2, 4]))
        _ = await model.relaunch(recorded(gpus: 3))
        XCTAssertEqual(try XCTUnwrap(posted.last)["gpus"], "2")
        XCTAssertEqual(model.launchStatus, "Relaunched with 2 GPUs: this platform offers 1, 2, 4")
    }

    func testARecordedLaunchRelaunchesWithoutAGPUWhenNoneIsOffered() async throws {
        let (model, posted) = form(offer: .none)
        let launched = await model.relaunch(recorded(gpus: 1))
        XCTAssertTrue(launched)
        XCTAssertNil(try XCTUnwrap(posted.last)["gpus"])
        XCTAssertEqual(model.launchStatus, "Relaunched without a GPU: this platform offers none")
    }

    /// Before the context has loaded, a recorded GPU is not taken away.
    func testARecordedGPUIsKeptBeforeTheContextLoads() async throws {
        let (model, posted) = form(offer: .none, loaded: false)
        _ = await model.relaunch(recorded(gpus: 1))
        XCTAssertEqual(try XCTUnwrap(posted.last)["gpus"], "1")
    }

    // MARK: - show_launch_form's sizes

    func testShowLaunchFormChecksByTab() {
        let (model, _) = form(offer: staging)
        XCTAssertEqual(model.refusal(LaunchResources(gpus: 2), tab: .standard),
                       "the Standard tab takes one GPU or none (gpus 0 or 1); the Advanced tab takes 0, or one of 1–7")
        XCTAssertNil(model.refusal(LaunchResources(gpus: 1), tab: .standard))
        XCTAssertNil(model.refusal(LaunchResources(gpus: 2), tab: .advanced))
        XCTAssertNil(model.refusal(LaunchResources(gpus: 7), tab: .advanced))
        XCTAssertEqual(model.refusal(LaunchResources(gpus: 8), tab: .advanced), "gpus 8 is not offered: 0, or one of 1–7")
    }

    func testTheFormRefusesAGPUWhenNoneIsOffered() {
        let (model, _) = form(offer: .none)
        XCTAssertEqual(model.refusal(LaunchResources(gpus: 1), tab: .standard), "this platform offers no GPUs")
        XCTAssertEqual(model.refusal(LaunchResources(gpus: 2), tab: .advanced), "this platform offers no GPUs")
        let (unloaded, _) = form(offer: .none, loaded: false)
        XCTAssertNil(unloaded.refusal(LaunchResources(gpus: 1), tab: .standard), "not loaded yet: not judged")
    }

    // MARK: - launch_session

    private func plan(_ gpus: Int?, offer: GPUOffer?) async throws -> LaunchSessionTool.Payload {
        let tool = LaunchSessionTool(offer: { offer })
        let ctx = AIToolContext(origin: .external(clientID: "test"), proposals: InMemoryProposalStore(),
                                budget: ProposalBudget(limit: 9))
        let plan = try await tool.plan(.init(type: "notebook", name: "n", image: "images.canfar.net/skaha/notebook:1.0", gpus: gpus),
                                       context: ctx)
        return try JSONDecoder().decode(LaunchSessionTool.Payload.self, from: plan.payload)
    }

    func testLaunchSessionTakesTheOptions() async throws {
        let four = try await plan(4, offer: staging)
        XCTAssertEqual(four.gpus, 4)
        do {
            _ = try await plan(8, offer: staging)
            XCTFail("8 is not offered")
        } catch let failure as ToolFailureReason {
            guard case .invalidArgument(let why) = failure else { return XCTFail("\(failure)") }
            XCTAssertEqual(why, "gpus 8 is not offered: 0, or one of 1–7.")
        } catch { XCTFail("\(error)") }
    }

    func testLaunchSessionRefusesAGPUWhenNoneIsOffered() async {
        do {
            _ = try await plan(1, offer: GPUOffer.none)
            XCTFail("a GPU where none is offered")
        } catch let failure as ToolFailureReason {
            guard case .invalidArgument(let why) = failure else { return XCTFail("\(failure)") }
            XCTAssertEqual(why, "This platform offers no GPUs.")
        } catch { XCTFail("\(error)") }
    }

    func testLaunchSessionSendsOneGPU() async throws {
        let one = try await plan(1, offer: staging), unknown = try await plan(1, offer: nil), none = try await plan(nil, offer: staging)
        XCTAssertEqual(one.gpus, 1)
        XCTAssertEqual(unknown.gpus, 1, "the context not known: Skaha judges")
        XCTAssertEqual(none.gpus, 0)
    }

    /// Flexible asks for no size: it was sent the parameters' own 2 cores and 8 GB, as a fixed one.
    func testAFlexibleRelaunchAsksForNoSize() async throws {
        let (model, posted) = form(offer: staging)
        let launched = await model.relaunch(RecentLaunch(name: "old", type: "notebook",
                                                         image: "images.canfar.net/skaha/notebook:1.0",
                                                         resourceType: "flexible", cores: 0, ram: 0, gpus: 0))
        XCTAssertTrue(launched)
        let sent = try XCTUnwrap(posted.last)
        XCTAssertNil(sent["cores"])
        XCTAssertNil(sent["ram"])
        XCTAssertNotEqual(sent["resourceType"], "custom")
    }

    /// The Standard tab's image stays selected while Advanced launches its own.
    func testACustomImageIsRecordedAsItself() async throws {
        let (model, _) = form(offer: staging)
        advanced(model)
        await model.launch(from: .advanced)
        let recorded = try XCTUnwrap(model.pendingRecentLaunch)
        XCTAssertEqual(recorded.imageLabel, "images.canfar.net/me/llm-server:1.0")
        XCTAssertEqual(recorded.project, "me")
    }

    /// The day-old catalogue arriving under an open form keeps what was chosen.
    func testAFreshCatalogueKeepsTheChoices() async throws {
        let (model, _) = form(offer: .none, loaded: false)
        await model.loadImagesAndContext()
        model.sessionName = "my-survey"
        model.cores = 2
        model.ram = 4
        let fresh = #"{"cores": {"default": 1, "options": [1, 2]}, "memoryGB": {"default": 8, "options": [4, 8]}}"#
        let context = try JSONDecoder().decode(SessionContext.self, from: Data(fresh.utf8))
        model.takeFresh(PortalImageCache(username: "", images: [], context: context, repositories: [], fetchedAt: Date()))
        XCTAssertEqual(model.sessionName, "my-survey")
        XCTAssertEqual(model.cores, 2)
        XCTAssertEqual(model.ram, 4)
    }

    func testANameEndingInASignedNumberIsThePersonsOwn() {
        let (model, _) = form(offer: staging)
        model.sessionName = "notebook-1"
        XCTAssertFalse(model.isAutoGeneratedName)
        model.sessionName = "notebook12"
        XCTAssertTrue(model.isAutoGeneratedName)
    }

    /// Credentials typed for one registry are not sent along with another's image.
    func testChangingTheRegistryForgetsTheSecret() {
        let (model, _) = form(offer: staging)
        model.repositoryHost = "images.canfar.net"
        model.repositorySecret = "secret"
        model.repositoryHost = "images-rc.canfar.net"
        XCTAssertEqual(model.repositorySecret, "")
    }
}
