import Foundation
import Observation
import VerbinalKit

enum WorkflowSource: String, Codable, Sendable { case builtIn = "BuiltIn", local = "Local" }
struct WorkflowInfo: Sendable, Identifiable {
    let id: String
    let source: WorkflowSource
    let document: WorkflowDocument
    let rawText: String
    /// Non-nil when an MCP agent created this working copy (robot badge).
    /// Kept in a sidecar JSON, never in the .workflow.md itself, so the
    /// file stays byte-compatible with the Windows dialect.
    var agentAttribution: AgentAttribution? = nil

    /// A built-in template's title and summary as the person reads them — in
    /// French on a French Mac (QA 83; plan 84 D2). Its steps stay as agents
    /// read them, and the person's own workflows as they wrote them.
    var shownTitle: String { shown(document.title) }
    var shownDescription: String { shown(document.description) }

    private func shown(_ words: String) -> String {
        guard source == .builtIn, !words.isEmpty else { return words }
        return Bundle.main.localizedString(forKey: words, value: words, table: "Localizable")
    }
}

@Observable @MainActor
final class WorkflowStore {
    nonisolated static let builtInPrefix = "builtin:"
    nonisolated static let localPrefix = "local:"
    private let directory: URL
    private let builtins: () -> [(String, String)]
    /// The templates, parsed once: they are the app's own and do not change.
    @ObservationIgnored private var templates: [WorkflowInfo]?
    var changeID = UUID()

    /// Where each change to the workflows is recorded — the screen's and an
    /// assistant's alike (plan 23 C).
    private let changes: ChangeLog

    init(directory: URL? = nil, builtins: @escaping () -> [(String, String)] = WorkflowStore.loadTemplates,
         changes: ChangeLog = .shared) {
        self.directory = directory ?? AppSupport.directory.appendingPathComponent("Verbinal/Workflows", isDirectory: true)
        self.builtins = builtins
        self.changes = changes
    }

    /// Records `change` of `kind` to `what`, done or failed with its reason.
    private func recorded<T>(_ kind: String, _ what: String, _ change: () throws -> T) throws -> T {
        do {
            let result = try change()
            changes.done(kind, what)
            return result
        } catch {
            changes.failed(kind, what, because: error.localizedDescription)
            throw error
        }
    }
    func listBuiltIn() -> [WorkflowInfo] {
        if let templates { return templates }
        let parsed = builtins().map { WorkflowInfo(id: Self.builtInPrefix + $0.0, source: .builtIn, document: WorkflowFormat.parse($0.1), rawText: $0.1) }.sorted { $0.document.title.localizedCaseInsensitiveCompare($1.document.title) == .orderedAscending }
        templates = parsed
        return parsed
    }
    func listLocal() -> [WorkflowInfo] {
        guard let urls = try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) else { return [] }
        let attributions = loadAttributions()
        return urls.filter { $0.lastPathComponent.hasSuffix(WorkflowFormat.fileExtension) }.compactMap { url in
            guard let text = try? String(contentsOf: url, encoding: .utf8) else { return nil }
            return WorkflowInfo(id: Self.localPrefix + slug(of: url), source: .local, document: WorkflowFormat.parse(text), rawText: text, agentAttribution: attributions[slug(of: url)])
        }.sorted { $0.document.title.localizedCaseInsensitiveCompare($1.document.title) == .orderedAscending }
    }
    func get(_ id: String) -> WorkflowInfo? {
        if id.hasPrefix(Self.builtInPrefix) { return listBuiltIn().first { $0.id.caseInsensitiveCompare(id) == .orderedSame } }
        guard id.hasPrefix(Self.localPrefix), let url = path(for: id), let text = try? String(contentsOf: url, encoding: .utf8) else { return nil }
        return WorkflowInfo(id: id, source: .local, document: WorkflowFormat.parse(text), rawText: text, agentAttribution: loadAttributions()[String(id.dropFirst(Self.localPrefix.count))])
    }
    @discardableResult func saveNew(name: String, text: String, attribution: AgentAttribution? = nil) throws -> String {
        try recorded("save_workflow", "the workflow \"\(name)\"") { try write(name: name, text: text, attribution: attribution) }
    }
    private func write(name: String, text: String, attribution: AgentAttribution?) throws -> String {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let base = Self.slugify(name); var candidate = base; var count = 2
        while FileManager.default.fileExists(atPath: directory.appendingPathComponent(candidate + WorkflowFormat.fileExtension).path) { candidate = "\(base)-\(count)"; count += 1 }
        try Data(text.utf8).write(to: directory.appendingPathComponent(candidate + WorkflowFormat.fileExtension), options: .atomic)
        if let attribution { var map = loadAttributions(); map[candidate] = attribution; saveAttributions(map) }
        changeID = UUID(); return Self.localPrefix + candidate
    }
    func updateText(_ id: String, text: String) throws {
        try recorded("update_workflow", "the workflow \(title(of: id))") {
            let path = try localPath(id); try Data(text.utf8).write(to: path, options: .atomic); changeID = UUID()
        }
    }
    func setStepDone(_ id: String, index: Int, done: Bool) throws {
        try recorded("set_workflow_step", "step \(index + 1) of the workflow \(title(of: id)) \(done ? "done" : "not done")") {
            let path = try localPath(id); let text = try String(contentsOf: path, encoding: .utf8); try Data(WorkflowFormat.withStepDone(text, stepIndex: index, done: done).utf8).write(to: path, options: .atomic); changeID = UUID()
        }
    }
    func delete(_ id: String) throws {
        try recorded("delete_workflow", "the workflow \(title(of: id))") {
            try FileManager.default.removeItem(at: try localPath(id))
            var map = loadAttributions()
            if map.removeValue(forKey: String(id.dropFirst(Self.localPrefix.count))) != nil { saveAttributions(map) }
            changeID = UUID()
        }
    }
    /// "\"CFHT MegaCam (2)\"", or the id when it has none.
    private func title(of id: String) -> String {
        get(id).map { "\"\($0.document.title)\"" } ?? id
    }
    /// A new working copy of `id`, every time, with a title no other copy
    /// has ("… (2)"): three copies of the CFHT template once shared one
    /// title (QA L4), and reusing an unstarted copy made a second use a
    /// success that made nothing (plan 19 S2, QA N17). Returns its id.
    @discardableResult func useWorkflow(_ id: String, name: String? = nil, attribution: AgentAttribution? = nil) throws -> String {
        guard let item = get(id) else { throw WorkflowError.missing(id) }
        let copies = listLocal()
        let title = Self.untakenTitle(name.map(WorkflowFormat.oneLine) ?? item.document.title, taken: copies.map(\.document.title))
        let text = title == item.document.title ? item.rawText : WorkflowFormat.withTitle(item.rawText, title)
        return try recorded("use_workflow", "a copy of the workflow \"\(item.document.title)\" as \"\(title)\"") {
            try write(name: title, text: text, attribution: attribution)
        }
    }

    /// `title`, or `title (2)`, `(3)`, … — whichever no copy has.
    static func untakenTitle(_ title: String, taken: [String]) -> String {
        let used = Set(taken.map { $0.lowercased() })
        guard used.contains(title.lowercased()) else { return title }
        var n = 2
        while used.contains("\(title) (\(n))".lowercased()) { n += 1 }
        return "\(title) (\(n))"
    }

    // MARK: - From another device (plan 36 3.3)

    /// The working copies as files: each one's slug, text and date.
    func files() -> [WorkflowFile] {
        guard let urls = try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.contentModificationDateKey]) else { return [] }
        return urls.filter { $0.lastPathComponent.hasSuffix(WorkflowFormat.fileExtension) }.compactMap { url in
            guard let text = try? String(contentsOf: url, encoding: .utf8) else { return nil }
            let modified = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
            return WorkflowFile(slug: slug(of: url), text: text, modified: modified ?? .distantPast)
        }
    }

    /// Writes `file` as another device has it: the same workflow, by its slug.
    func keep(_ file: WorkflowFile) {
        guard let url = url(slug: file.slug) else {
            changes.failed("save_workflow", "a workflow from another device", because: "\"\(file.slug)\" is no file name")
            return
        }
        let existed = FileManager.default.fileExists(atPath: url.path)
        _ = try? recorded(existed ? "update_workflow" : "save_workflow", "the workflow \"\(WorkflowFormat.parse(file.text).title)\"") {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try Data(file.text.utf8).write(to: url, options: .atomic)
            changeID = UUID()
        }
    }

    func removeFile(slug: String) {
        guard let url = url(slug: slug), FileManager.default.fileExists(atPath: url.path) else { return }
        try? delete(Self.localPrefix + slug)
    }

    // MARK: - Agent attribution sidecar

    /// Slug → attribution for agent-created working copies. Lives beside
    /// the workflow files (not inside them) so the .workflow.md bytes
    /// stay Windows-compatible. Tiny file; read/written on demand.
    private var attributionsURL: URL { directory.appendingPathComponent(".attributions.json") }
    private func loadAttributions() -> [String: AgentAttribution] {
        guard let data = try? Data(contentsOf: attributionsURL) else { return [:] }
        return (try? JSONDecoder().decode([String: AgentAttribution].self, from: data)) ?? [:]
    }
    private func saveAttributions(_ map: [String: AgentAttribution]) {
        if map.isEmpty { try? FileManager.default.removeItem(at: attributionsURL); return }
        try? JSONEncoder().encode(map).write(to: attributionsURL, options: .atomic)
    }

    static func slugify(_ name: String) -> String {
        let slug = name.lowercased().map { $0.isLetter || $0.isNumber ? String($0) : "-" }.joined().split(separator: "-").joined(separator: "-")
        let result = String(slug.prefix(60))
        return result.isEmpty ? "workflow" : result
    }
    /// The file of `slug`, always in the workflows folder: nil for one that
    /// names another place. An id and a slug both come from outside.
    private func url(slug: String) -> URL? {
        guard !slug.isEmpty, !slug.contains("/"), !slug.contains("\0") else { return nil }
        return directory.appendingPathComponent(slug + WorkflowFormat.fileExtension)
    }
    private func path(for id: String) -> URL? { url(slug: String(id.dropFirst(Self.localPrefix.count))) }
    private func localPath(_ id: String) throws -> URL { guard id.hasPrefix(Self.localPrefix), let url = path(for: id), FileManager.default.fileExists(atPath: url.path) else { throw id.hasPrefix(Self.builtInPrefix) ? WorkflowError.notLocal : WorkflowError.missing(id) }; return url }
    private func slug(of url: URL) -> String { String(url.lastPathComponent.dropLast(WorkflowFormat.fileExtension.count)) }
    private nonisolated static func loadTemplates() -> [(String, String)] {
        // Prefer the Workflows/ folder resource; fall back to the bundle root
        // for older builds that flattened the templates.
        let urls = Bundle.main.urls(forResourcesWithExtension: "workflow.md", subdirectory: "Workflows")
            ?? Bundle.main.urls(forResourcesWithExtension: "workflow.md", subdirectory: nil)
            ?? []
        return urls.compactMap { url in
            (try? String(contentsOf: url, encoding: .utf8)).map {
                (String(url.lastPathComponent.dropLast(WorkflowFormat.fileExtension.count)), $0)
            }
        }
    }
}
