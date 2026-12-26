//
//  ChatViewModel+Project.swift
//  openclient-llm
//
//  Created by Get-Sybers on 26/12/2026.
//  Copyright © 2026 Get-Sybers. AGPL-3.0, see LICENSE.
//

import Foundation

extension ChatViewModel {
    func observeProject() {
        project.savedChat = { [weak self] in
            // A chat that was begun in a folder is put into it when it is saved for the first time.
            guard let self, initialFolderID == nil else { return nil }
            return persistenceBase?.id
        }
        project.onPicture = { [weak self] file in
            guard let self else { return file.remove() }
            prepareImages([ImageInput(fileName: file.name) {
                defer { file.remove() }
                return try Data(contentsOf: file.url)
            }])
        }
        project.onChange = { [weak self] in
            guard let self, case .loaded(var current) = state, !current.isStreaming else { return }
            refreshContextUsage(in: &current)
            state = .loaded(current)
        }
        project.look()
    }

    /// Another chat is shown, or a newer version of the same one. Only another one can be in another project.
    func follow(_ conversation: Conversation) {
        let isAnother = persistenceBase?.id != conversation.id
        persistenceBase = conversation
        if isAnother { project.follow() }
    }

    /// Whether a file that is attached goes into the project, where every chat of it finds it, or into the message.
    var addsFilesToProject: Bool {
        guard project.current != nil, case .loaded(let current) = state else { return false }
        return allowsServerTools(in: current)
    }

    // MARK: - What the model gets

    func projectFileAccess(for model: LLMModel?, in current: LoadedState) -> ProjectFileAccess {
        guard let model, model.mode != .imageGeneration, let files = project.current?.files, files > 0,
              allowsServerTools(in: current) else { return .none }
        if model.capabilities.contains(.functionCalling) { return .tools }
        // Many servers do not say which models take tools. One is asked, unless the user has said that it does not.
        let isKnownNotTo = model.capabilityOverride != nil || project.catalog.takesNoTools(model.id)
        return isKnownNotTo ? .passages : .tools
    }

    /// Whether requests to a model offer it tools at all.
    func offersTools(to model: LLMModel?, in current: LoadedState) -> Bool {
        model?.capabilities.contains(.functionCalling) == true || projectFileAccess(for: model, in: current) == .tools
    }

    func projectPrompt(for model: LLMModel?, in current: LoadedState? = nil) -> String {
        guard let project = project.current else { return "" }
        let access = resolved(current).map { projectFileAccess(for: model, in: $0) } ?? .none
        return ProjectContext.prompt(for: project, files: self.project.files?.map(\.name), access: access)
    }

    func makeProjectTools(for model: LLMModel?, in current: LoadedState, messages: [ChatMessage]?)
        -> [any ChatToolProtocol] {
        guard projectFileAccess(for: model, in: current) == .tools, let id = project.current?.id,
              let repository = try? project.catalog.repository() else { return [] }
        let reader = ProjectFileReader(
            project: id, repository: repository, awaited: Self.newFiles(in: messages ?? current.messages)
        )
        let isAvailable: @MainActor @Sendable () -> Bool = { [weak self] in
            guard let self, project.current?.id == id, case .loaded(let live) = state else { return false }
            return allowsServerTools(in: live)
        }
        return [
            SearchProjectFilesTool(reader: reader, isAvailable: isAvailable),
            ReadProjectFileTool(reader: reader, isAvailable: isAvailable)
        ]
    }

    // MARK: - Models without tools

    /// Asks again without tools when a model that nothing is known of refused them.
    func retryWithoutTools(after error: Error, _ context: SendMessageContext) async -> Bool {
        guard case APIError.httpError(let status)? = error as? APIError, [400, 422, 501].contains(status),
              !context.modelCapabilities.contains(.functionCalling), isActiveStream(context.assistantId),
              case .loaded(let current) = state, current.messages.last?.id == context.assistantId,
              current.messages.last?.content.isEmpty == true,
              current.messages.count == context.messages.count + 1 else { return false }
        LogManager.info("Model takes no tools, the project is searched for it")
        project.catalog.rememberTakesNoTools(context.modelId)
        await performStreaming(context)
        return true
    }

    /// Searches the project with the question, for a model that cannot do it.
    func projectPassages(for context: SendMessageContext) async throws -> String {
        guard case .loaded(let current) = state, context.messages.last?.role == .user,
              projectFileAccess(for: context.selectedModel, in: current) == .passages,
              let id = project.current?.id else { return "" }
        let query = Self.query(for: context.messages)
        guard !query.isEmpty else { return "" }
        showProjectSearch(true)
        defer { showProjectSearch(false) }
        do {
            let reader = ProjectFileReader(
                project: id, repository: try project.catalog.repository(), awaited: Self.newFiles(in: context.messages)
            )
            let answer = try await reader.search(query, file: nil)
            try Task.checkCancellation()
            guard case .loaded(var current) = state else { throw CancellationError() }
            addUsedFiles(answer.files, to: &current, assistantMessageId: context.assistantId)
            state = .loaded(current)
            return ProjectContext.note(answer.text)
        } catch {
            try Task.checkCancellation()
            LogManager.error("The files of a project could not be searched")
            return ProjectContext.note("The project's files could not be searched: \(error.localizedDescription)")
        }
    }

    func addUsedFiles(
        _ files: [ProjectFileReference], to current: inout LoadedState, assistantMessageId: UUID
    ) {
        guard let index = current.messages.firstIndex(where: { $0.id == assistantMessageId }) else { return }
        let known = current.messages[index].projectFiles ?? []
        let new = files.filter { file in !known.contains { $0.id == file.id } }
        if !new.isEmpty { current.messages[index].projectFiles = known + new }
    }
}

// MARK: - Private

private extension ChatViewModel {
    static let maximumQuery = 1_000

    func resolved(_ current: LoadedState?) -> LoadedState? {
        if let current { return current }
        guard case .loaded(let live) = state else { return nil }
        return live
    }

    /// The files that came with the latest message. The question is likely about them.
    static func newFiles(in messages: [ChatMessage]) -> [ProjectFileReference] {
        messages.last { $0.role == .user }?.projectFiles ?? []
    }

    /// The question, and the one before it when it is too short to stand by itself.
    static func query(for messages: [ChatMessage]) -> String {
        let questions = messages.filter { $0.role == .user }.suffix(2).map(\.content)
        guard let last = questions.last else { return "" }
        let text = last.count < 60 ? questions.joined(separator: "\n") : last
        return String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(maximumQuery))
    }

    func showProjectSearch(_ isSearching: Bool) {
        guard case .loaded(var current) = state else { return }
        current.activeToolNamesById[ProjectFileTool.search.rawValue] = isSearching
            ? ProjectFileTool.search.rawValue : nil
        state = .loaded(current)
    }
}
