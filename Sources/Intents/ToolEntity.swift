import AppIntents

/// One tool shared with Siri, as an App Intents entity. Its identifier is "<serverID>/<toolName>", and its display
/// name is the friendly name the person set — so Siri and the Shortcuts app show what they called it. The set is
/// dynamic: it comes from whatever is enabled in the app, across every server.
struct ToolEntity: AppEntity {
    let id: String
    let title: String
    let summary: String

    static var typeDisplayRepresentation: TypeDisplayRepresentation { "Tool" }
    static var defaultQuery = ToolEntityQuery()

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(title)", subtitle: summary.isEmpty ? nil : "\(summary)")
    }

    init(id: String, title: String, summary: String) {
        self.id = id
        self.title = title
        self.summary = summary
    }

    init(_ info: ToolInfo) {
        self.id = info.id
        self.title = info.title
        self.summary = info.summary
    }
}

struct ToolEntityQuery: EntityStringQuery {
    func entities(for identifiers: [String]) async throws -> [ToolEntity] {
        identifiers.compactMap { DataStore.shared.tool(id: $0).map(ToolEntity.init) }
    }

    /// When Siri asks "Which tool?" and the person answers aloud, match what was said against the enabled tools'
    /// friendly names and tool names, so a loosely spoken name still finds it.
    func entities(matching string: String) async throws -> [ToolEntity] {
        let q = string.lowercased().trimmingCharacters(in: .whitespaces)
        return DataStore.shared.enabledTools()
            .filter { q.isEmpty || $0.title.lowercased().contains(q) || $0.name.lowercased().contains(q)
                || q.contains($0.title.lowercased()) }
            .map(ToolEntity.init)
    }

    /// What Siri and the Shortcuts app offer: every enabled tool.
    func suggestedEntities() async throws -> [ToolEntity] {
        DataStore.shared.enabledTools().map(ToolEntity.init)
    }
}
