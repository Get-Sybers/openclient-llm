//
//  ChatViewModelProjectTests.swift
//  openclient-llm-test
//
//  Created by Get-Sybers on 26/12/2026.
//  Copyright © 2026 Get-Sybers. AGPL-3.0, see LICENSE.
//

import XCTest
@testable import openclient_llm

@MainActor
final class ChatViewModelProjectTests: XCTestCase {
    private let project = Project.fixture("Garden", instructions: "Metric units.")
    private let plan = ProjectFile.fixture("Plan.pdf")
    private let toolModel = LLMModel(id: "tool-model", capabilities: [.functionCalling])
    private let unknownModel = LLMModel(id: "unknown-model")
    private let stream = MockStreamMessageUseCase()
    private let agent = MockAgentStreamUseCase()
    private let save = MockSaveConversationUseCase()

    private var used: ProjectFileReference {
        ProjectFileReference(id: plan.id, projectID: project.id, name: plan.name, size: 0)
    }

    // MARK: - New chats

    func test_viewAppeared_newChatOfAProject_belongsToItUntilItIsMoved() async throws {
        // Given
        let projects = try await makeProjects([project], files: [project.id: [plan]])
        agent.events = [.token("In May."), .completed]
        let sut = try makeSUT(projects, model: toolModel, isLoaded: false)
        let chat = try XCTUnwrap(sut.pendingConversation?.id)

        // When
        sut.send(.viewAppeared)
        await until { (try? loaded(sut)) != nil }
        NotificationCenter.default.post(name: .conversationDidUpdate, object: nil)
        await sut.project.prepare()

        // Then: it is in no folder yet, because it is not saved yet.
        XCTAssertEqual(sut.project.current?.id, project.id)
        XCTAssertTrue(sut.addsFilesToProject)
        await ask("When do I sow?", in: sut)
        XCTAssertEqual(save.creationPlacements.first, .folder(project.id))
        await sut.project.prepare()
        XCTAssertEqual(sut.project.current?.id, project.id)

        // From then on it is where its folder is.
        try await projects.folders.move([chat], to: nil)
        NotificationCenter.default.post(name: .conversationDidUpdate, object: nil)
        await until { sut.project.current == nil }
        XCTAssertFalse(sut.addsFilesToProject)
    }

    // MARK: - Models with tools

    func test_send_modelWithTools_isToldOfTheFilesAndSearchesThemItself() async throws {
        // Given
        let projects = try await makeProjects([project], files: [project.id: [plan]])
        agent.events = [.projectFilesUsed([used]), .token("In May."), .projectFilesUsed([used]), .completed]
        let sut = try makeSUT(projects, model: toolModel)

        // When
        await ask("When do I sow?", in: sut)

        // Then
        let messages = try XCTUnwrap(agent.receivedMessages.last)
        XCTAssertEqual(messages.first?.role, .system)
        XCTAssertTrue(messages.first?.content.contains("Metric units.") == true)
        XCTAssertTrue(messages.first?.content.contains(#"{"project_files":["Plan.pdf"]}"#) == true)
        XCTAssertEqual(messages.last?.content, "When do I sow?")
        for tool in ProjectFileTool.allCases { XCTAssertTrue(agent.receivedToolNames.contains(tool.rawValue)) }
        XCTAssertEqual(agent.receivedToolContext?.additionalExecutionTime, .seconds(600))
        XCTAssertTrue(agent.receivedToolNames.contains("get_current_datetime"))
        XCTAssertEqual(try answer(in: sut).content, "In May.")
        XCTAssertEqual(try answer(in: sut).projectFiles, [used])
        XCTAssertEqual(save.savedConversations.last?.messages.last?.projectFiles, [used])
        XCTAssertEqual(save.creationPlacements.first, .folder(project.id))
        let calls = await projects.server.calls
        XCTAssertEqual(calls, [.list, .files])
    }

    func test_send_projectWithoutFiles_hasItsInstructionsOnly() async throws {
        let projects = try await makeProjects([project])
        stream.chunks = [.token("In May.")]
        let sut = try makeSUT(projects, model: unknownModel)
        await ask("When do I sow?", in: sut)
        let prompt = try XCTUnwrap(stream.receivedMessages.last?.first)
        XCTAssertTrue(prompt.content.contains("Metric units."))
        XCTAssertFalse(prompt.content.contains("project_files"))
        XCTAssertEqual(agent.executeCallCount, 0)
        XCTAssertEqual(sut.longestSilence(generatesImages: false), 60)
    }

    func test_longestSilence_projectWithFiles_leavesTheModelTimeToRead() async throws {
        let projects = try await makeProjects([.fixture("Garden", id: project.id, files: 1)])
        let chat = try makeSUT(projects, model: toolModel)
        XCTAssertEqual(chat.longestSilence(generatesImages: false), 300)
        XCTAssertEqual(chat.longestSilence(generatesImages: true), 600)
        let outside = try makeSUT(projects, model: toolModel, isInProject: false)
        XCTAssertEqual(outside.longestSilence(generatesImages: false), 60)
    }

    // MARK: - Models without tools

    func test_send_modelThatRefusesTools_getsPassagesFromThenOn() async throws {
        // Given
        let projects = try await makeProjects([project], files: [project.id: [plan]])
        await projects.server.answerSearches(with: [passages("Sow in May.")])
        agent.error = APIError.httpError(statusCode: 400)
        stream.chunks = [.token("In May.")]
        let sut = try makeSUT(projects, model: unknownModel)

        // When
        await ask("When do I sow the beans that my neighbour gave me last autumn?", in: sut)

        // Then: it was asked with the two tools only, and then without any.
        XCTAssertEqual(agent.receivedToolNames.sorted(), ProjectFileTool.allCases.map(\.rawValue).sorted())
        let question = try XCTUnwrap(stream.receivedMessages.last?.last?.content)
        XCTAssertTrue(question.hasPrefix("When do I sow the beans"))
        XCTAssertTrue(question.contains("Sow in May."))
        XCTAssertEqual(try answer(in: sut).content, "In May.")
        XCTAssertEqual(try answer(in: sut).projectFiles?.map(\.name), ["Plan.pdf"])
        XCTAssertNil(try loaded(sut).errorMessage)
        let kept = try loaded(sut).messages.first?.content
        XCTAssertEqual(kept, "When do I sow the beans that my neighbour gave me last autumn?")

        // A short question is searched together with the one before it, and no tools are tried again.
        await ask("And water?", in: sut)
        XCTAssertEqual(agent.executeCallCount, 1)
        let calls = await projects.server.calls
        XCTAssertEqual(calls.last, .search(
            "When do I sow the beans that my neighbour gave me last autumn?\nAnd water?", nil
        ))
    }

    func test_send_modelThatTheUserSaidTakesNoTools_isNotAsked() async throws {
        let projects = try await makeProjects([project], files: [project.id: [plan]])
        stream.chunks = [.token("In May.")]
        var model = unknownModel
        model.capabilityOverride = []
        let sut = try makeSUT(projects, model: model)
        await ask("When do I sow?", in: sut)
        XCTAssertEqual(agent.executeCallCount, 0)
        XCTAssertTrue(stream.receivedMessages.last?.last?.content.contains("Nothing was found") == true)
    }

    func test_send_otherFailures_areShownAndNotTriedAgain() async throws {
        let projects = try await makeProjects([project], files: [project.id: [plan]])
        agent.error = APIError.httpError(statusCode: 500)
        let sut = try makeSUT(projects, model: unknownModel)
        await ask("When do I sow?", in: sut)
        XCTAssertTrue(stream.receivedMessages.isEmpty)
        XCTAssertNotNil(try loaded(sut).errorMessage)
        XCTAssertFalse(projects.catalog.takesNoTools(unknownModel.id))
    }

    // MARK: - Files of a message

    func test_send_fileOnItsWay_isWaitedForAndGoesWithTheMessage() async throws {
        // Given
        let projects = try await makeProjects([project])
        let gate = TestAsyncGate()
        await projects.server.hold(at: gate)
        agent.events = [.token("A garden plan."), .completed]
        let sut = try makeSUT(projects, model: toolModel)
        XCTAssertTrue(sut.addsFilesToProject)
        await sut.project.add([try makeFile("Beds.txt")])?.value

        // When: nothing is sent while the file is on its way.
        XCTAssertTrue(ChatInputBarState(loadedState: try loaded(sut), project: sut.project).isAddingFiles)
        await ask("", in: sut)
        XCTAssertTrue(try loaded(sut).messages.isEmpty)
        await gate.open()
        await until { sut.project.hasNewFiles }
        XCTAssertTrue(ChatInputBarState(loadedState: try loaded(sut), project: sut.project).hasPendingAttachments)
        await ask("", in: sut)

        // Then
        let message = try XCTUnwrap(loaded(sut).messages.first)
        XCTAssertEqual(message.projectFiles?.map(\.name), ["Beds.txt"])
        XCTAssertTrue(message.attachments.isEmpty)
        XCTAssertTrue(sut.project.uploads.isEmpty)
        XCTAssertEqual(try loaded(sut).conversation?.title, "Beds.txt")
        let sent = try XCTUnwrap(agent.receivedMessages.last?.last)
        XCTAssertTrue(sent.content.contains(#"{"added_project_files":["Beds.txt"]}"#))
        XCTAssertEqual(save.savedConversations.last?.messages.first?.projectFiles, message.projectFiles)
    }

    // MARK: - Chats that keep to themselves

    func test_send_chatOutsideAProject_isAsBefore() async throws {
        let projects = try await makeProjects([project], files: [project.id: [plan]])
        stream.chunks = [.token("Hello")]
        let sut = try makeSUT(projects, model: unknownModel, isInProject: false)
        await ask("Hello?", in: sut)
        XCTAssertFalse(sut.addsFilesToProject)
        XCTAssertFalse(stream.receivedMessages.last?.contains { $0.content.contains("Garden") } == true)
        let calls = await projects.server.calls
        XCTAssertEqual(calls, [.list])
    }

    func test_send_privateChat_knowsNoProject() async throws {
        let projects = try await makeProjects([project], files: [project.id: [plan]])
        stream.chunks = [.token("Hello")]
        let sut = try makeSUT(projects, model: unknownModel, isPrivate: true)
        await ask("Hello?", in: sut)
        XCTAssertNil(sut.project.current)
        XCTAssertFalse(stream.receivedMessages.last?.contains { $0.content.contains("Garden") } == true)
    }

    func test_projectFileAccess_modelOnTheDevice_staysAwayFromTheServer() async throws {
        let projects = try await makeProjects([project], files: [project.id: [plan]])
        let sut = try makeSUT(projects, model: toolModel)
        try await projects.catalog.loadFiles(of: project.id)
        var current = try loaded(sut)
        XCTAssertEqual(sut.projectFileAccess(for: toolModel, in: current), .tools)
        current.unavailableDeviceID = LLMModel.appleDeviceID
        XCTAssertTrue(current.isDeviceChat)
        XCTAssertEqual(sut.projectFileAccess(for: toolModel, in: current), .none)
    }

    // MARK: - Private

    /// A new chat as the app begins it: with an id, but not saved yet.
    private func makeSUT(
        _ projects: ProjectFixture, model: LLMModel, isInProject: Bool = true, isPrivate: Bool = false,
        isLoaded: Bool = true
    ) throws -> ChatViewModel {
        let chat = isPrivate ? nil : Conversation(modelId: model.id)
        let models = MockFetchModelsUseCase()
        models.result = .success([model])
        // The real one, too, puts a new chat into its folder while it saves it.
        save.asyncExecuteHandler = { [unowned save, folders = projects.folders] chat, _, _ in
            if case .folder(let folder)?? = save.creationPlacements.last {
                try await folders.move([chat.id], to: folder)
            }
            return chat
        }
        return ChatViewModel(
            conversation: chat, initialFolderID: isInProject ? project.id : nil, isPrivateChat: isPrivate,
            projects: projects.catalog, draftStore: try makeTemporaryChatDraftStore(),
            state: isLoaded ? .loaded(.init(conversation: chat, selectedModel: model)) : .loading,
            fetchModelsUseCase: models, deviceModels: DeviceInventory(),
            streamMessageUseCase: stream, agentStreamUseCase: agent, saveConversationUseCase: save,
            getChatPreferencesUseCase: MockGetChatPreferencesUseCase(),
            fetchMCPToolsUseCase: MockFetchMCPToolsUseCase(), settingsManager: projects.settings,
            getUserProfileContextUseCase: MockGetUserProfileContextUseCase(),
            getMemoryContextUseCase: MockGetMemoryContextUseCase(),
            streamingBackgroundUseCase: MockStreamingBackgroundUseCase(),
            notifyStreamingCompletedUseCase: MockNotifyStreamingCompletedUseCase()
        )
    }

    private func ask(_ question: String, in sut: ChatViewModel) async {
        sut.send(.inputChanged(question))
        sut.send(.sendTapped)
        await sut.streamTask?.value
    }

    private func loaded(_ sut: ChatViewModel) throws -> ChatViewModel.LoadedState {
        guard case .loaded(let state) = sut.state else { throw CocoaError(.coderValueNotFound) }
        return state
    }

    private func answer(in sut: ChatViewModel) throws -> ChatMessage {
        let last = try XCTUnwrap(loaded(sut).messages.last)
        XCTAssertEqual(last.role, .assistant)
        return last
    }

    private func passages(_ text: String) -> ProjectSearchResults {
        .init(results: [.init(file: plan.id, name: plan.name, text: text, piece: 1)], beingRead: [])
    }
}
