//
//  ProjectFileTools.swift
//  openclient-llm
//
//  Created by Get-Sybers on 26/12/2026.
//  Copyright © 2026 Get-Sybers. AGPL-3.0, see LICENSE.
//

import Foundation

/// The tools that let a model use the files of the project that a chat belongs to.
nonisolated enum ProjectFileTool: String, CaseIterable, Sendable {
    case search = "search_project_files"
    case read = "read_project_file"
}

struct SearchProjectFilesTool: ChatToolProtocol {
    let reader: ProjectFileReader
    let isAvailable: @MainActor @Sendable () -> Bool

    var isAvailableForAdvertisement: Bool { isAvailable() }

    var definition: ToolDefinition {
        ToolDefinition(
            type: "function",
            function: ToolFunctionDefinition(
                name: ProjectFileTool.search.rawValue,
                description: "Search the files of the user's project for passages about something, by words and by " +
                    "meaning. Use it when the answer may be in the project's files.",
                parameters: ToolParameters(
                    type: "object",
                    properties: [
                        "query": ToolParameterProperty(
                            type: "string", description: "What to look for, in a few words or as a question."
                        ),
                        "file": ToolParameterProperty(
                            type: "string", description: "The name of a file, to search only in that one."
                        )
                    ],
                    required: ["query"]
                )
            )
        )
    }

    func execute(arguments: String) async throws -> ToolExecutionResult {
        let arguments = ProjectToolArguments(arguments)
        guard let query = arguments["query"] else {
            return ToolExecutionResult(text: "query is missing. Say what to look for.")
        }
        return try await ProjectToolArguments.result(isAvailable) {
            try await reader.search(query, file: arguments["file"])
        }
    }
}

struct ReadProjectFileTool: ChatToolProtocol {
    let reader: ProjectFileReader
    let isAvailable: @MainActor @Sendable () -> Bool

    var isAvailableForAdvertisement: Bool { isAvailable() }

    var definition: ToolDefinition {
        ToolDefinition(
            type: "function",
            function: ToolFunctionDefinition(
                name: ProjectFileTool.read.rawValue,
                description: "Read the text of one file of the user's project, a part at a time. Use it to sum up a " +
                    "file, or to read on around a passage that search_project_files found.",
                parameters: ToolParameters(
                    type: "object",
                    properties: [
                        "file": ToolParameterProperty(type: "string", description: "The name of the file."),
                        "from": ToolParameterProperty(
                            type: "string",
                            description: "Where to start: the piece of a passage, or what an earlier answer gave to " +
                                "read on. Leave it out for the start of the file."
                        )
                    ],
                    required: ["file"]
                )
            )
        )
    }

    func execute(arguments: String) async throws -> ToolExecutionResult {
        let arguments = ProjectToolArguments(arguments)
        guard let file = arguments["file"] else {
            return ToolExecutionResult(text: "file is missing. Give the name of a file of the project.")
        }
        return try await ProjectToolArguments.result(isAvailable) {
            try await reader.read(file, from: arguments["from"])
        }
    }
}

// MARK: - Private

/// What a model gave a tool. Models write a number where a text is asked for, and an empty text for nothing.
private struct ProjectToolArguments {
    private let values: [String: Any]

    init(_ json: String) {
        values = (try? JSONSerialization.jsonObject(with: Data(json.utf8))) as? [String: Any] ?? [:]
    }

    subscript(name: String) -> String? {
        let text = switch values[name] {
        case let text as String: text.trimmingCharacters(in: .whitespacesAndNewlines)
        case let number as Int: String(number)
        default: ""
        }
        return text.isEmpty ? nil : text
    }

    static func result(
        _ isAvailable: () -> Bool, _ ask: () async throws -> ProjectFileReader.Answer
    ) async throws -> ToolExecutionResult {
        do {
            guard isAvailable() else { throw CancellationError() }
            let answer = try await ask()
            guard isAvailable() else { throw CancellationError() }
            return ToolExecutionResult(text: answer.text, projectFiles: answer.files)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            return ToolExecutionResult(text: """
            The project's files could not be used: \(error.localizedDescription) \
            Tell the user so if the question is about them.
            """)
        }
    }
}
