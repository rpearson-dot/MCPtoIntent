import Foundation

enum AuthMode: String, Codable, Sendable {
    case token   // a static API token sent as Bearer (World Assistant)
    case oauth   // OAuth 2.0 + PKCE sign-in (e.g. Home Assistant)
}

/// One configured MCP server. Secrets (the static token, or the OAuth session) live in the Keychain, never here.
struct ServerConfig: Codable, Identifiable, Equatable, Sendable {
    var id = UUID()
    var name: String
    var mcpURL: String
    var authMode: AuthMode = .token

    /// The static Bearer token (token mode only).
    var token: String {
        get { Keychain.token(for: id) }
        nonmutating set { Keychain.setToken(newValue, for: id) }
    }

    enum CodingKeys: String, CodingKey { case id, name, mcpURL, authMode }

    init(id: UUID = UUID(), name: String, mcpURL: String, authMode: AuthMode = .token) {
        self.id = id
        self.name = name
        self.mcpURL = mcpURL
        self.authMode = authMode
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        mcpURL = try c.decode(String.self, forKey: .mcpURL)
        authMode = try c.decodeIfPresent(AuthMode.self, forKey: .authMode) ?? .token
    }
}

/// What the person has chosen for one tool on one server: whether to share it with Siri, the name they call it, and
/// any parameters they have pinned to a fixed value (e.g. list = "Shopping"). Keyed by "<serverID>/<toolName>".
struct ToolSetting: Codable, Equatable, Sendable {
    var enabled: Bool = false
    var friendlyName: String = ""
    var pinnedArgs: [String: String] = [:]
    /// Send where the phone is now as the tool's `lat` and `lon` (only for tools that take both).
    var useLocation: Bool = false

    init() {}

    // Settings saved by an earlier version have no `useLocation`; they must still load.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? false
        friendlyName = try c.decodeIfPresent(String.self, forKey: .friendlyName) ?? ""
        pinnedArgs = try c.decodeIfPresent([String: String].self, forKey: .pinnedArgs) ?? [:]
        useLocation = try c.decodeIfPresent(Bool.self, forKey: .useLocation) ?? false
    }
}

/// A tool ready to show and run: the MCP tool merged with any manifest enrichment and the person's settings. This is
/// what both the list UI and the App Intent work from.
struct ToolInfo: Identifiable, Equatable, Sendable {
    let serverID: UUID
    let serverName: String
    let name: String
    let title: String        // friendly name if set, else the manifest title, else the tool name
    let summary: String      // one line of what it does
    let phrases: [String]
    let siriSafe: Bool
    let parameters: [Capability.Parameter]
    var setting: ToolSetting

    var id: String { "\(serverID.uuidString)/\(name)" }

    /// Whether the tool takes a point (`lat` and `lon`), so "use my location" can be offered for it.
    var acceptsLocation: Bool {
        let names = Set(parameters.map(\.name))
        return names.contains("lat") && names.contains("lon")
    }

    /// The free-text parameter a single spoken phrase maps to: the first required string parameter that isn't pinned,
    /// else the first string parameter. nil when the tool takes no text.
    var primaryTextParameter: String? {
        let unpinned = parameters.filter { setting.pinnedArgs[$0.name] == nil }
        let strings = unpinned.filter { ($0.type ?? "string") == "string" || ($0.type ?? "") == "array" }
        return strings.first { $0.optional == false }?.name ?? strings.first?.name
    }
}
