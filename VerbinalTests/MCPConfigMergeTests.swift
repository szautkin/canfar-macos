// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

#if os(macOS)
import XCTest
@testable import Verbinal

extension XCTestCase {
    /// Claude Desktop settings granted a folder of the test's own, holding `config`.
    @MainActor
    func grantedClaudeSettings(_ config: String) throws -> (service: MCPIntegrationSettingsService, folder: URL) {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("mcp-config-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        try Data(config.utf8).write(to: folder.appendingPathComponent("claude_desktop_config.json"))
        let bookmark = try folder.bookmarkData(options: .withSecurityScope, includingResourceValuesForKeys: nil, relativeTo: nil)
        let defaults = try temporaryDefaults("test.mcpmerge")
        defaults.set(bookmark, forKey: "com.codebg.Verbinal.mcpIntegration.claudeConfigFolderBookmark")
        return (MCPIntegrationSettingsService(defaults: defaults), folder)
    }
}

/// Covers the pure JSON-merge that updates Claude Desktop's config. The merge
/// must set only our `verbinal-canfar` entry and leave every sibling server
/// and unknown top-level key untouched.
final class MCPConfigMergeTests: XCTestCase {
    private let helper = "/Applications/Verbinal.app/Contents/Resources/canfar-mcp"

    private func command(_ root: [String: Any], _ key: String) -> String? {
        ((root["mcpServers"] as? [String: Any])?[key] as? [String: Any])?["command"] as? String
    }

    @MainActor
    func testWithNoBackupTheConfigIsNotTouched() throws {
        let config = #"{"mcpServers":{"other":{"command":"/x"}}}"#
        let (service, folder) = try grantedClaudeSettings(config)
        // A folder where the backup goes: it cannot be written.
        try FileManager.default.createDirectory(at: folder.appendingPathComponent("claude_desktop_config.json.bak/held"),
                                                withIntermediateDirectories: true)

        XCTAssertThrowsError(try service.mergeVerbinalEntry())

        let after = try String(contentsOf: folder.appendingPathComponent("claude_desktop_config.json"), encoding: .utf8)
        XCTAssertEqual(after, config)
    }

    @MainActor
    func testServersThatAreNoObjectAreNotReplaced() throws {
        for config in [#"{"mcpServers":["other"]}"#, #"{"mcpServers":"other"}"#] {
            let (service, folder) = try grantedClaudeSettings(config)
            XCTAssertThrowsError(try service.mergeVerbinalEntry(), config)
            XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path), ["claude_desktop_config.json"])
            XCTAssertEqual(try String(contentsOf: folder.appendingPathComponent("claude_desktop_config.json"), encoding: .utf8), config)
        }
        // None yet, said as null.
        let (empty, _) = try grantedClaudeSettings(#"{"mcpServers":null}"#)
        try empty.mergeVerbinalEntry()
        guard case .entry = empty.probeConfig() else { return XCTFail("\(empty.probeConfig())") }
    }

    @MainActor
    func testTheWrittenConfigHasPlainPathsABackupAndNoLeftovers() throws {
        let (service, folder) = try grantedClaudeSettings(#"{"mcpServers":{"other":{"command":"/x"}}}"#)

        try service.mergeVerbinalEntry()

        let after = try String(contentsOf: folder.appendingPathComponent("claude_desktop_config.json"), encoding: .utf8)
        XCTAssertFalse(after.contains("\\/"), after)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted(),
                       ["claude_desktop_config.json", "claude_desktop_config.json.bak"])
    }

    @MainActor
    func testTheProbeSaysTheArgumentsAndTellsBadJSONFromNoAccess() throws {
        let (bare, _) = try grantedClaudeSettings(#"{"mcpServers":{"verbinal-canfar":{"command":"/x"}}}"#)
        XCTAssertEqual(bare.probeConfig(), .entry(command: "/x", args: nil))
        let (broken, _) = try grantedClaudeSettings("{ not json")
        XCTAssertEqual(broken.probeConfig(), .notJSON)
    }

    func testCreatesEntryFromEmptyDoc() {
        let root = MCPIntegrationSettingsService.mergedRoot(existing: nil, helperPath: helper)
        XCTAssertEqual(command(root, "verbinal-canfar"), helper)
    }

    func testCreatesEntryWhenNoMcpServersKey() {
        let existing: [String: Any] = ["globalShortcut": "Cmd+Space"]
        let root = MCPIntegrationSettingsService.mergedRoot(existing: existing, helperPath: helper)
        XCTAssertEqual(command(root, "verbinal-canfar"), helper)
        XCTAssertEqual(root["globalShortcut"] as? String, "Cmd+Space", "unknown top-level keys must survive")
    }

    func testPreservesSiblingServers() {
        let existing: [String: Any] = [
            "mcpServers": [
                "verbinal-thought": ["command": "/path/to/verbinal-thought-mcp"],
                "verbinal-canfar": ["command": "/old/stale/DerivedData/canfar-mcp"],
            ],
            "preferences": ["sidebarMode": "chat"],
        ]
        let root = MCPIntegrationSettingsService.mergedRoot(existing: existing, helperPath: helper)

        // Our entry is updated…
        XCTAssertEqual(command(root, "verbinal-canfar"), helper)
        // …the sibling server is untouched…
        XCTAssertEqual(command(root, "verbinal-thought"), "/path/to/verbinal-thought-mcp")
        // …and unrelated top-level keys survive.
        XCTAssertEqual((root["preferences"] as? [String: Any])?["sidebarMode"] as? String, "chat")
    }

    func testOnlyTouchesCommandFieldOfOurEntry() {
        let existing: [String: Any] = [
            "mcpServers": ["verbinal-canfar": ["command": "/old", "env": ["X": "1"]]],
        ]
        let root = MCPIntegrationSettingsService.mergedRoot(existing: existing, helperPath: helper)
        // The merge updates `command` but must preserve user-set non-command
        // fields on our own entry (here: `env`) rather than wiping them.
        let entry = (root["mcpServers"] as? [String: Any])?["verbinal-canfar"] as? [String: Any]
        XCTAssertEqual(entry?["command"] as? String, helper)
        XCTAssertEqual((entry?["env"] as? [String: Any])?["X"] as? String, "1",
                       "user-set env on our entry must survive the merge")
    }

    func testPreservesEnvFileOnOurEntry() {
        let existing: [String: Any] = [
            "mcpServers": ["verbinal-canfar": ["command": "/old", "env_file": "/home/user/.verbinal.env"]],
        ]
        let root = MCPIntegrationSettingsService.mergedRoot(existing: existing, helperPath: helper)
        let entry = (root["mcpServers"] as? [String: Any])?["verbinal-canfar"] as? [String: Any]
        // command is updated to this build's helper…
        XCTAssertEqual(entry?["command"] as? String, helper)
        // …while a user-set env_file is retained.
        XCTAssertEqual(entry?["env_file"] as? String, "/home/user/.verbinal.env",
                       "user-set env_file on our entry must survive the merge")
    }

    func testRoundTripsThroughJSONSerialization() throws {
        let existing: [String: Any] = ["mcpServers": ["other": ["command": "/x"]]]
        let root = MCPIntegrationSettingsService.mergedRoot(existing: existing, helperPath: helper)
        let data = try JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys])
        let reparsed = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(command(reparsed, "verbinal-canfar"), helper)
        XCTAssertEqual(command(reparsed, "other"), "/x")
    }

    func testServerKeyMatchesExistingUserConfig() {
        XCTAssertEqual(MCPIntegrationSettingsService.serverKey, "verbinal-canfar")
    }
}
#endif
