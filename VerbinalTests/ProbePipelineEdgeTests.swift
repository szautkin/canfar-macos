// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import CryptoKit
import XCTest
@testable import Verbinal

/// What a probe that goes wrong leaves behind, and the pieces around it.
final class ProbePipelineEdgeTests: XCTestCase {

    private var tempDir: URL!

    override func setUpWithError() throws {
        tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("probe-edge-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: tempDir)
        super.tearDown()
    }

    private typealias Headless = ImageDiscoveryCoordinatorTests.MockHeadless
    private typealias VOSpace = ImageDiscoveryCoordinatorTests.MockVOSpace

    private func coordinator(_ headless: Headless, _ vospace: VOSpace) -> ImageDiscoveryCoordinator {
        ImageDiscoveryCoordinator(store: JSONManifestStore(directory: tempDir), headless: headless, vospace: vospace,
                                  username: "u", probeJobTimeout: 5, pollInterval: 0.01,
                                  imageTypesLookup: { _ in ["headless"] }, tasks: TaskRegistry())
    }

    private func path(_ imageID: String) -> String {
        "\(ProbeScript.homeSubdirectory)/manifests/\(ImageManifest.sanitize(imageID: imageID)).json"
    }

    private static func manifestJSON(_ imageID: String, packages: [String], notes: String? = nil, schema: Int = ProbeScript.schemaVersion) -> Data {
        var body: [String: Any] = ["schemaVersion": schema, "imageID": imageID, "capturedAt": "2026-04-30T18:00:00Z",
                                   "pythonPackages": packages.map { ["name": $0, "version": "1", "source": "pip", "env": ""] }]
        body["probeNotes"] = notes
        return (try? JSONSerialization.data(withJSONObject: body)) ?? Data()
    }

    // MARK: - Coordinator

    func testAScriptsOwnFailureIsNotKeptAsTheImagesList() async throws {
        let headless = Headless(), vospace = VOSpace()
        headless.onLaunchSimulate = { [weak vospace, path = path("h/p/a:1")] _ in
            vospace?.fileContents[path] = Self.manifestJSON("h/p/a:1", packages: [], notes: "syft installation failed")
        }
        let coord = coordinator(headless, vospace)

        do {
            _ = try await coord.discover("h/p/a:1")
            XCTFail("a stub is not a list")
        } catch let error as ImageDiscoveryError {
            XCTAssertTrue(error.displayMessage.contains("syft installation failed"), error.displayMessage)
        }
        guard case .failure? = await coord.outcome(for: "h/p/a:1") else { return XCTFail("kept as a failure") }
    }

    func testAFailedForcedProbeDoesNotHandTheOldListBack() async throws {
        let headless = Headless(), vospace = VOSpace()
        headless.failJobs = true
        vospace.fileContents[path("h/p/a:1")] = Self.manifestJSON("h/p/a:1", packages: ["old"])
        let coord = coordinator(headless, vospace)

        do {
            _ = try await coord.rediscover("h/p/a:1")
            XCTFail("the job failed")
        } catch let error as ImageDiscoveryError {
            guard case .jobFailed = error else { return XCTFail("\(error)") }
        }
        XCTAssertEqual(headless.launchCalls.count, 1)
    }

    func testAListenerThatLeavesAtOnceIsNotKept() async {
        let broadcast = DiscoveryBroadcast<Int>(current: 0)
        let listening = Task {
            for await _ in broadcast.stream() {}
        }
        listening.cancel()
        await listening.value
        XCTAssertEqual(broadcast.listenerCount, 0)
    }

    // MARK: - Small rules

    func testOomIsAWordNotALetterRun() {
        XCTAssertNil(ProbeFailureReason.errorLine("there is room to zoom"))
        XCTAssertEqual(ProbeFailureReason.errorLine("reason: OOM\nbye"), "reason: OOM")
    }

    func testALaterSchemaIsSaidToBeUnknownEvenWhenItDoesNotDecode() {
        XCTAssertThrowsError(try ManifestParser.parse(#"{"schemaVersion":99,"imageID":3}"#)) {
            XCTAssertEqual($0 as? ManifestParser.ParseError, .unknownSchema(99))
        }
    }

    func testAJobNameIsASCII() {
        let name = ImageDiscoveryCoordinator.makeJobName(prefix: "vp", imageID: "h/p/é²α:1")
        XCTAssertTrue(name.allSatisfy { $0.isASCII }, name)
    }

    func testMissingConstraintsAreInNameOrder() {
        var query = PackageQuery()
        query.python = ["d", "a", "c", "b"]
        let manifest = ImageManifest.empty(imageID: "x", notes: "n")
        XCTAssertEqual(query.score(manifest).missing, ["python:a", "python:b", "python:c", "python:d"])
    }

    func testAnEmptyInspectorOverrideIsTheBuiltIn() throws {
        let suite = "inspector-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set("  ", forKey: InspectorScript.inspectorImageDefaultsKey)
        XCTAssertEqual(InspectorScript.resolvedInspectorImageID(defaults: defaults), InspectorScript.builtinInspectorImageID)
    }

    // MARK: - The scripts, run here

    /// Runs `script` with `tools` (name → shell body) first on PATH, and
    /// gives the manifest it wrote for `image`.
    private func run(_ script: String, tools: [String: String], environment: [String: String], image: String) throws -> ImageManifest {
        guard FileManager.default.isExecutableFile(atPath: "/usr/bin/python3") else { throw XCTSkip("no /usr/bin/python3") }
        let bin = tempDir.appendingPathComponent("bin"), home = tempDir.appendingPathComponent("home")
        for folder in [bin, home] { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }
        for (name, body) in tools {
            let tool = bin.appendingPathComponent(name)
            try "#!/bin/sh\n\(body)\n".write(to: tool, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: tool.path)
        }
        let file = tempDir.appendingPathComponent("script.sh")
        try script.write(to: file, atomically: true, encoding: .utf8)
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/bash")
        process.arguments = [file.path]
        process.environment = environment.merging(["PATH": "\(bin.path):/usr/bin:/bin", "HOME": home.path,
                                                   "TMPDIR": tempDir.path]) { own, _ in own }
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        XCTAssertEqual(process.terminationStatus, 0)
        let out = home.appendingPathComponent(".verbinal/manifests/\(ImageManifest.sanitize(imageID: image)).json")
        return try ManifestParser.parse(try Data(contentsOf: out))
    }

    func testTheInspectorReadsEveryEnvironmentFromSyftsList() throws {
        let sbom = #"{"distro":{"name":"ubuntu","version":"22.04"},"artifacts":["# +
            #"{"name":"photutils","version":"1.5","type":"python","locations":[{"path":"/usr/lib/python3/x"}]},"# +
            #"{"name":"photutils","version":"1.13rc1","type":"python","locations":[{"path":"/opt/miniforge3/envs/astro/lib/x"}]}]}"#
        let manifest = try run(InspectorScript.body, tools: ["syft": "printf '%s' '\(sbom)'"],
                               environment: ["TARGET_IMAGE": "h/p/t:1"], image: "h/p/t:1")
        XCTAssertEqual(manifest.pythonPackages.map(\.env), ["", "astro"])
        XCTAssertEqual(manifest.condaEnvs.map(\.prefix), ["/opt/miniforge3/envs/astro"])
        XCTAssertTrue(manifest.capabilities.contains("photutils-iterative-psf"))
    }

    func testTheInspectorsFailureNoteIsValidJSONWhateverSyftPrinted() throws {
        let manifest = try run(InspectorScript.body,
                               tools: ["syft": #"printf '\033[31m\tbad "path" \\ é\n' >&2; exit 1"#],
                               environment: ["TARGET_IMAGE": "h/p/t:1"], image: "h/p/t:1")
        XCTAssertTrue(manifest.probeNotes?.contains(#"bad "path" \"#) == true, manifest.probeNotes ?? "nil")
    }

    /// syft runs with the person's home before it: only the release whose
    /// checksum the script holds is unpacked, and no script is fetched to run.
    func testTheInspectorInstallsOnlyTheSyftItsChecksumNames() throws {
        XCTAssertNil(InspectorScript.body.range(of: #"install\.sh|\|\s*(ba)?sh\b"#, options: .regularExpression))
        let archive = tempDir.appendingPathComponent("release.tar.gz"), release = tempDir.appendingPathComponent("release")
        try FileManager.default.createDirectory(at: release, withIntermediateDirectories: true)
        try "#!/bin/sh\nprintf '%s' '{\"distro\":{\"name\":\"debian\",\"version\":\"13\"},\"artifacts\":[]}'\n"
            .write(to: release.appendingPathComponent("syft"), atomically: true, encoding: .utf8)
        let pack = Process()
        pack.executableURL = URL(fileURLWithPath: "/bin/sh")
        pack.arguments = ["-c", "chmod 755 syft && tar -czf '\(archive.path)' syft"]
        pack.currentDirectoryURL = release
        try pack.run()
        pack.waitUntilExit()
        XCTAssertEqual(pack.terminationStatus, 0)

        let tools = [
            "curl": #"while [ $# -gt 0 ]; do [ "$1" = -o ] && out="$2"; shift; done; cp '\#(archive.path)' "$out""#,
            "sha256sum": #"exec /usr/bin/shasum -a 256 "$@""#,
        ]
        let kept = tempDir.appendingPathComponent("home/.local/bin/syft")
        let refused = try run(InspectorScript.body, tools: tools, environment: ["TARGET_IMAGE": "h/p/t:1"], image: "h/p/t:1")
        XCTAssertTrue(refused.probeNotes?.contains("checksum") == true, refused.probeNotes ?? "nil")
        XCTAssertFalse(FileManager.default.fileExists(atPath: kept.path))

        let known = SHA256.hash(data: try Data(contentsOf: archive)).map { String(format: "%02x", $0) }.joined()
        let body = InspectorScript.body.replacingOccurrences(of: #"SYFT_SHA256="[0-9a-f]{64}""#, with: "SYFT_SHA256=\"\(known)\"",
                                                             options: .regularExpression)
        XCTAssertNotEqual(body, InspectorScript.body)
        let read = try run(body, tools: tools, environment: ["TARGET_IMAGE": "h/p/t:1"], image: "h/p/t:1")
        XCTAssertEqual(read.osFamily, "debian")
        XCTAssertTrue(FileManager.default.isExecutableFile(atPath: kept.path))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: kept.deletingLastPathComponent().path), ["syft"])
    }

    func testTheProbeListsCondaEnvironments() throws {
        for conda in ["/opt/conda/bin/conda", "/usr/local/bin/conda", "/usr/bin/conda"]
        where FileManager.default.isExecutableFile(atPath: conda) { throw XCTSkip("a real conda is here") }
        let env = tempDir.appendingPathComponent("miniforge3")
        try FileManager.default.createDirectory(at: env.appendingPathComponent("condabin"), withIntermediateDirectories: true)
        let conda = """
        if [ "$1" = env ]; then echo '{"envs": ["\(env.path)"]}'; else echo 'astropy=6.0=py_0'; fi
        """
        let manifest = try run(ProbeScript.body, tools: ["conda": conda], environment: ["IMAGE_ID": "h/p/c:1"], image: "h/p/c:1")
        XCTAssertEqual(manifest.condaEnvs.map(\.name), ["base"])
        XCTAssertTrue(manifest.pythonPackages.contains { $0.name == "astropy" && $0.env == "base" })
    }
}
