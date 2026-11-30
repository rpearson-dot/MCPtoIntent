import AppIntents
import Foundation

/// Run one enabled tool and speak the result. The chosen tool carries its server and settings; `input` is whatever
/// the person said ("bread, milk and eggs"), mapped to the tool's main free-text parameter. Pinned parameters (e.g.
/// list = "Shopping") are filled in automatically. An action that isn't safe for Siri asks for confirmation first.
struct RunToolIntent: AppIntent {
    static var title: LocalizedStringResource = "Run a tool"
    static var description = IntentDescription("Ask one of your MCP servers' tools and hear the answer.")
    static var openAppWhenRun = false

    @Parameter(title: "Tool", requestValueDialog: "Which tool?")
    var tool: ToolEntity

    @Parameter(title: "Input", description: "What to pass — e.g. the place, or the items to add.",
               requestValueDialog: "What should I pass?")
    var input: String?

    static var parameterSummary: some ParameterSummary {
        Summary("Run \(\.$tool) with \(\.$input)")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard let info = DataStore.shared.tool(id: tool.id) else {
            throw AppError.message("That tool is no longer set up.")
        }
        guard let server = DataStore.shared.server(id: info.serverID) else {
            throw AppError.message("That tool's server is gone.")
        }
        if !info.siriSafe {
            try await requestConfirmation(result: .result(dialog: "\(info.title) will change something. Go ahead?"))
        }

        // A tool that needs some text ("add to the shopping list" needs the items) can't be given it in the trigger
        // phrase, so ask for it now: Siri speaks the question and listens, then runs this again with the answer.
        if Self.needsInput(info, input: input) {
            throw $input.needsValueError("What should I pass to \(info.title)?")
        }

        var args = Self.buildArguments(for: info, input: input)
        await Self.addLocation(to: &args, for: info)
        let token = try await AuthManager.shared.accessToken(for: server)
        let client = try MCPClient(serverURL: server.mcpURL, token: token)
        let result = try await client.callTool(info.name, arguments: args)
        let spoken = result.text.isEmpty ? "Done." : result.text
        return .result(dialog: IntentDialog(stringLiteral: spoken))
    }

    /// For a tool set to "use my location" that was not given a point (pinned or typed): the phone's position as `lat`
    /// and `lon`. Nothing is added when the position cannot be had; the tool then says it does not know where you are.
    @MainActor
    static func addLocation(to args: inout [String: JSONValue], for info: ToolInfo) async {
        guard info.setting.useLocation, info.acceptsLocation, args["lat"] == nil, args["lon"] == nil,
              args["postcode"] == nil, args["place"] == nil,
              let here = await OneShotLocation.current() else { return }
        args["lat"] = .number(here.latitude)
        args["lon"] = .number(here.longitude)
    }

    /// True when the tool has a required text parameter that nothing pinned and nothing spoken has filled.
    static func needsInput(_ info: ToolInfo, input: String?) -> Bool {
        guard let param = info.primaryTextParameter,
              info.parameters.first(where: { $0.name == param })?.optional == false else { return false }
        return (input ?? "").trimmingCharacters(in: .whitespaces).isEmpty
    }

    /// Pinned parameters as fixed values, plus the spoken `input` mapped to the tool's main text parameter (split into
    /// a list when that parameter takes an array, so "bread, milk and eggs" becomes three items).
    static func buildArguments(for info: ToolInfo, input: String?) -> [String: JSONValue] {
        var args: [String: JSONValue] = [:]
        for (name, value) in info.setting.pinnedArgs where !value.isEmpty {
            args[name] = .string(value)
        }
        if let input, !input.trimmingCharacters(in: .whitespaces).isEmpty, let param = info.primaryTextParameter {
            let type = info.parameters.first { $0.name == param }?.type
            if type == "array" {
                args[param] = .array(splitList(input).map(JSONValue.string))
            } else {
                args[param] = .string(input)
            }
        }
        return args
    }

    /// "bread, milk and eggs" → ["bread", "milk", "eggs"].
    static func splitList(_ text: String) -> [String] {
        text.replacingOccurrences(of: " and ", with: ", ")
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }
}

enum AppError: LocalizedError {
    case message(String)
    var errorDescription: String? { if case let .message(m) = self { return m } else { return nil } }
}
