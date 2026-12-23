import XCTest
import VerbinalKit
@testable import Verbinal

final class WorkflowFormatTests: XCTestCase {
    func testParsesWindowsChecklistDialect() {
        let document = WorkflowFormat.parse("# Plan\n> Desc\nTags: one, two\n- [x] **First** — Body\n  Tool: get_workflow\n  View: workflows\n")
        XCTAssertEqual(document.title, "Plan")
        XCTAssertEqual(document.tags, ["one", "two"])
        XCTAssertEqual(document.steps.first?.title, "First")
        XCTAssertTrue(document.steps.first!.done)
        XCTAssertTrue(document.warnings.isEmpty)
    }

    func testSkeletonHasTitleAndStepsWithoutWarnings() {
        let text = WorkflowFormat.skeleton("New workflow")
        let document = WorkflowFormat.parse(text)
        XCTAssertEqual(document.title, "New workflow")
        XCTAssertFalse(document.steps.isEmpty)
        XCTAssertTrue(document.warnings.isEmpty)
    }

    func testMissingTitleAndStepsProduceWarnings() {
        let document = WorkflowFormat.parse("Tags: alone\n")
        XCTAssertEqual(document.title, "Untitled workflow")
        XCTAssertTrue(document.steps.isEmpty)
        XCTAssertEqual(document.warnings.count, 2)
    }

    func testCheckboxFlipPreservesCRLFBytes() throws {
        let original = "# Plan\r\n- [ ] **One**\r\n- [x] **Two**\r\n"
        let changed = try WorkflowFormat.withStepDone(original, stepIndex: 0, done: true)
        XCTAssertEqual(changed, "# Plan\r\n- [x] **One**\r\n- [x] **Two**\r\n")
    }

    func testALaterStepOfACRLFFileIsTicked() throws {
        let original = "# Plan\r\n- [ ] **One**\r\n- [ ] **Two**\r\n"
        XCTAssertEqual(try WorkflowFormat.withStepDone(original, stepIndex: 1, done: true),
                       "# Plan\r\n- [ ] **One**\r\n- [x] **Two**\r\n")
    }

    func testOnlyAStepsOwnBoxIsAStep() throws {
        let original = "# Plan\n- Check [x] marks\n> Write - [ ] before each\n[tag] - [ ] no\n- [ ] **One**\n"
        XCTAssertEqual(WorkflowFormat.parse(original).steps.map(\.title), ["One"])
        XCTAssertEqual(try WorkflowFormat.withStepDone(original, stepIndex: 0, done: true),
                       original.replacingOccurrences(of: "- [ ] **One**", with: "- [x] **One**"))
    }

    func testANewTitleIsOneLineAndKeepsTheLineEndings() {
        XCTAssertEqual(WorkflowFormat.withTitle("# Old\r\n- [ ] a\r\n", "New\n- [ ] extra"),
                       "# New - [ ] extra\r\n- [ ] a\r\n")
        XCTAssertEqual(WorkflowFormat.withTitle("- [ ] a\r\n", "New"), "# New\r\n- [ ] a\r\n")
    }

    func testTheEditorsTitleWarningIsTheParsersOwn() {
        XCTAssertFalse(WorkflowFormat.parse("  # Indented\n- [ ] a\n").hasTitle)
        XCTAssertFalse(WorkflowFormat.parse("#   \n- [ ] a\n").hasTitle)
        XCTAssertTrue(WorkflowFormat.parse("# Plan\n- [ ] a\n").hasTitle)
    }

    /// An id or a slug from outside never reaches past the workflows folder.
    @MainActor func testAnIdCannotLeaveTheWorkflowsFolder() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let directory = root.appendingPathComponent("Workflows")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let outside = root.appendingPathComponent("outside" + WorkflowFormat.fileExtension)
        let text = "# Outside\n- [ ] a\n"
        try Data(text.utf8).write(to: outside)
        let store = WorkflowStore(directory: directory, builtins: { [] })
        XCTAssertNil(store.get("local:../outside"))
        XCTAssertThrowsError(try store.updateText("local:../outside", text: "# Changed\n- [ ] a\n"))
        XCTAssertThrowsError(try store.setStepDone("local:../outside", index: 0, done: true))
        XCTAssertThrowsError(try store.delete("local:../outside"))
        store.removeFile(slug: "../outside")
        store.keep(WorkflowFile(slug: "../written", text: text))
        XCTAssertEqual(try String(contentsOf: outside, encoding: .utf8), text)
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.appendingPathComponent("written" + WorkflowFormat.fileExtension).path))
    }

    func testAChangeThatCannotApplyIsRefusedBeforeItIsProposed() async {
        let ctx = AIToolContext(origin: .external(clientID: "test"), proposals: InMemoryProposalStore(),
                                budget: ProposalBudget(limit: 8))
        let calls: [(any AITool, String)] = [
            (SetWorkflowStepTool(), #"{"id":"builtin:cfht","index":0}"#),
            (UpdateWorkflowTool(), #"{"id":"local:mine","text":"no steps"}"#),
            (UseWorkflowTool(), #"{"id":"builtin:cfht","name":"  "}"#),
        ]
        for (tool, arguments) in calls {
            let result = await tool.invoke(arguments: Data(arguments.utf8), context: ctx)
            guard case .failed(.invalidArgument) = result else {
                XCTFail("\(arguments): \(result)")
                continue
            }
        }
    }

    @MainActor func testStoreCopiesTemplateAndTracksStep() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = WorkflowStore(directory: directory, builtins: { [("sample", "# Sample\n- [ ] **Step**\n")] })
        let id = try store.useWorkflow("builtin:sample")
        try store.setStepDone(id, index: 0, done: true)
        XCTAssertEqual(store.get(id)?.document.doneCount, 1)
    }

    /// Plan 19 S2 (QA N17, L4): every use of a template is a new copy,
    /// numbered so none reads as another, and the answer names it.
    @MainActor func testEveryUseOfATemplateIsANewNumberedCopy() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = WorkflowStore(directory: directory, builtins: { [("cfht", "# CFHT imaging recon\n- [ ] **Step**\n")] })
        let first = try store.useWorkflow("builtin:cfht")
        let second = try store.useWorkflow("builtin:cfht")
        XCTAssertNotEqual(second, first, "an unstarted copy is not reused")
        XCTAssertEqual(Set(store.listLocal().map(\.document.title)), ["CFHT imaging recon", "CFHT imaging recon (2)"])
        XCTAssertEqual(WorkflowFormat.withTitle("> no title\n", "T"), "# T\n> no title\n")

        let applier = WorkflowApplier(kind: "use_workflow", store: store,
                                      activity: AgentActivityStore(fileName: "test-activity-\(UUID().uuidString).json"))
        let proposal = PendingProposal(toolName: "use_workflow", kind: "use_workflow", summary: "Use",
                                       payload: try JSONEncoder().encode(UseWorkflowTool.Payload(id: "builtin:cfht", name: nil)),
                                       origin: .external(clientID: "t"))
        let extra = try JSONDecoder().decode(AutoAppliedAck.Extra.self, from: try await applier.applyReturningResult(proposal))
        let third = try XCTUnwrap(extra.id)
        XCTAssertEqual(store.get(third)?.document.title, "CFHT imaging recon (3)")

        // Plan 30 T6: a copy titled as asked, numbered when that title is taken too.
        func named(_ name: String) async throws -> String? {
            let proposal = PendingProposal(toolName: "use_workflow", kind: "use_workflow", summary: "Use",
                                           payload: try JSONEncoder().encode(UseWorkflowTool.Payload(id: "builtin:cfht", name: name)),
                                           origin: .external(clientID: "t"))
            let id = try JSONDecoder().decode(AutoAppliedAck.Extra.self, from: try await applier.applyReturningResult(proposal)).id
            return id.flatMap { store.get($0)?.document.title }
        }
        let firstNamed = try await named("M31 night")
        let secondNamed = try await named("M31 night")
        XCTAssertEqual(firstNamed, "M31 night")
        XCTAssertEqual(secondNamed, "M31 night (2)")
    }

    @MainActor func testStoreUpdateTextAndDeleteLocal() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = WorkflowStore(directory: directory, builtins: { [] })
        let id = try store.saveNew(name: "Draft", text: "# Draft\n- [ ] **One**\n")
        try store.updateText(id, text: "# Revised\n- [x] **One**\n- [ ] **Two**\n")
        let updated = try XCTUnwrap(store.get(id))
        XCTAssertEqual(updated.document.title, "Revised")
        XCTAssertEqual(updated.document.steps.count, 2)
        XCTAssertEqual(updated.document.doneCount, 1)
        try store.delete(id)
        XCTAssertNil(store.get(id))
        XCTAssertTrue(store.listLocal().isEmpty)
    }

    @MainActor func testAgentAttributionSidecarRoundTrip() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = WorkflowStore(directory: directory, builtins: { [] })
        let attribution = AgentAttribution(
            proposalID: UUID(), originFingerprint: "abc123",
            originLabel: "claude-ai/0.1.0", appliedAt: Date(), summary: "Save workflow: Robot")

        let id = try store.saveNew(name: "Robot", text: "# Robot\n- [ ] **Step**\n", attribution: attribution)
        XCTAssertEqual(store.get(id)?.agentAttribution?.originLabel, "claude-ai/0.1.0")
        XCTAssertEqual(store.listLocal().first?.agentAttribution?.originFingerprint, "abc123")
        // The .workflow.md bytes stay clean — attribution lives in the sidecar only.
        let raw = store.get(id)!.rawText
        XCTAssertFalse(raw.contains("claude-ai"))

        // User-authored copies carry no badge.
        let plain = try store.saveNew(name: "Mine", text: "# Mine\n- [ ] **Step**\n")
        XCTAssertNil(store.get(plain)?.agentAttribution)

        // Deleting the workflow scrubs its sidecar entry.
        try store.delete(id)
        XCTAssertFalse(store.listLocal().contains { $0.agentAttribution != nil })
    }

    func testWorkflowToolsUseWindowsWireNames() {
        XCTAssertEqual(
            [
                ListWorkflowsTool(list: { [] }).definition.name,
                GetWorkflowTool(get: { _ in nil }).definition.name,
                SaveWorkflowTool().definition.name,
                UpdateWorkflowTool().definition.name,
                SetWorkflowStepTool().definition.name,
                UseWorkflowTool().definition.name,
                DeleteWorkflowTool().definition.name,
            ],
            ["list_workflows", "get_workflow", "save_workflow", "update_workflow",
             "set_workflow_step", "use_workflow", "delete_workflow"]
        )
    }

    func testSaveWorkflowPlanRequiresChecklistStep() async {
        let ctx = AIToolContext(
            origin: .external(clientID: "test"),
            proposals: InMemoryProposalStore(),
            budget: ProposalBudget(limit: 8)
        )
        do {
            _ = try await SaveWorkflowTool().plan(
                .init(name: "Notes", text: "# Notes\nJust a document.", location: nil),
                context: ctx)
            XCTFail("expected invalidArgument")
        } catch let f as ToolFailureReason {
            guard case .invalidArgument(let msg) = f else {
                return XCTFail("wrong case: \(f)")
            }
            XCTAssertTrue(msg.contains("- [ ]"), "must name the checklist syntax; got \(msg)")
        } catch {
            XCTFail("unexpected: \(error)")
        }
    }

    func testSaveWorkflowPlanAcceptsChecklist() async throws {
        let ctx = AIToolContext(
            origin: .external(clientID: "test"),
            proposals: InMemoryProposalStore(),
            budget: ProposalBudget(limit: 8)
        )
        let plan = try await SaveWorkflowTool().plan(
            .init(name: "Plan", text: "# Plan\n- [ ] **Step**\n", location: nil),
            context: ctx)
        XCTAssertEqual(plan.kind, "save_workflow")
    }

    /// Plan 30 G: a step's add-on tools apply where the add-on is installed;
    /// elsewhere its own tools — run_code — do, and get_workflow says which.
    func testAnAddOnsToolsApplyOnlyWhereItIsInstalled() throws {
        let document = WorkflowFormat.parse("# T\n- [ ] **Measure** — Photometry.\n      Tool: run_code\n      Add-on: create_analysis_notebook, run_all_cells\n      View: remoteCompute\n")
        let step = try XCTUnwrap(document.steps.first)
        XCTAssertEqual(step.tools, ["run_code"])
        XCTAssertEqual(step.addonTools, ["create_analysis_notebook", "run_all_cells"])
        XCTAssertEqual(step.body, "Photometry.", "the add-on line is not the step's text")
        XCTAssertEqual(step.toolsHere(installed: []), ["run_code"])
        XCTAssertEqual(step.toolsHere(installed: [AddonTools.notebook]), ["create_analysis_notebook", "run_all_cells"])

        let item = WorkflowInfo(id: "builtin:t", source: .builtIn, document: document, rawText: "")
        let wire = try JSONSerialization.jsonObject(with: JSONEncoder().encode(WorkflowWire(item, installedAddons: []))) as? [String: Any]
        let steps = try XCTUnwrap(wire?["steps"] as? [[String: Any]])
        XCTAssertEqual(steps.first?["use"] as? [String], ["run_code"])
        XCTAssertEqual(steps.first?["title"] as? String, "Measure", "the step's own fields, with `use`")
    }

    /// The guardrail: every tool a template names is Verbinal's own, or —
    /// on an `Add-on:` line — one an add-on declares it brings.
    @MainActor func testEveryTemplateNamesToolsThatExist() throws {
        let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Verbinal/Workflows/Resources/Workflows")
        let templates = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
            .filter { $0.lastPathComponent.hasSuffix(WorkflowFormat.fileExtension) }
        XCTAssertGreaterThan(templates.count, 5)
        let known = AppState().aiGuideService.knownToolNames
        XCTAssertGreaterThan(known.count, 150, "the tool table is there")
        var unknown: [String] = []
        for template in templates {
            for step in WorkflowFormat.parse(try String(contentsOf: template, encoding: .utf8)).steps {
                let name = "\(template.lastPathComponent) — \(step.title)"
                unknown += step.tools.filter { !known.contains($0) }.map { "\(name): \($0)" }
                unknown += step.addonTools.filter { !AddonTools.all.contains($0) }.map { "\(name): add-on \($0)" }
            }
        }
        XCTAssertEqual(unknown, [])
    }

    /// QA 83: the built-in templates' titles were English on a French Mac.
    /// Each one's title and summary have their French on screen; the person's
    /// own workflows read as they wrote them (plan 84 D2).
    @MainActor
    func testEveryTemplatesTitleAndSummaryHaveTheirFrench() throws {
        let store = WorkflowStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent("wf-\(UUID().uuidString)"))
        let templates = store.listBuiltIn()
        XCTAssertGreaterThanOrEqual(templates.count, 9)
        let path = try XCTUnwrap(Bundle.main.path(forResource: "fr", ofType: "lproj"))
        let french = try XCTUnwrap(Bundle(path: path))
        for template in templates {
            for words in [template.document.title, template.document.description] {
                let said = french.localizedString(forKey: words, value: "\u{27C2}", table: "Localizable")
                XCTAssertNotEqual(said, "\u{27C2}", "no French for “\(words)”")
            }
            XCTAssertEqual(template.shownTitle, template.document.title, "English in the test host")
        }
        let mine = WorkflowInfo(id: "local:x", source: .local, document: WorkflowFormat.parse("# Set up the assistant for discovery work\n"),
                                rawText: "")
        XCTAssertEqual(mine.shownTitle, "Set up the assistant for discovery work", "the person's own, as written")
    }
}
