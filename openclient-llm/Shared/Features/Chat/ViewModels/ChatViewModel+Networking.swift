//
//  ChatViewModel+Networking.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 04/11/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Foundation

extension ChatViewModel.LoadedState {
    var chatID: UUID { conversation?.id ?? pendingSessionId }
}

extension ChatViewModel {
    func makeChatAPIClient(chatID: UUID, streamTimeoutInterval: TimeInterval = 60) -> APIClient {
        APIClient(
            serverBaseURL: settingsManager.getServerBaseURL(),
            apiKey: settingsManager.getAPIKey(),
            customHeaders: settingsManager.getCustomHeaders(),
            chatIDHeaderName: settingsManager.getChatIDHeaderName(),
            chatID: chatID,
            streamTimeoutInterval: streamTimeoutInterval
        )
    }

    func makeChatRepository(chatID: UUID, generatesImages: Bool = false) -> ChatRepository {
        let silence = longestSilence(generatesImages: generatesImages)
        return ChatRepository(
            apiClient: makeChatAPIClient(chatID: chatID, streamTimeoutInterval: silence),
            attachmentRepository: attachmentRepository,
            responseModalities: generatesImages ? ["image", "text"] : nil,
            requestTimeoutInterval: silence
        )
    }

    /// How many seconds a model may take for its first word, or for the next one.
    func longestSilence(generatesImages: Bool) -> TimeInterval {
        if generatesImages { return 600 }
        // Before its first word it reads what it was given of the project's files. On a private server that is slow.
        return drawsOnProjectFiles ? 300 : 60
    }

    /// What an answer that takes several rounds with tools may need beyond the usual five minutes.
    func additionalTime(generatesImages: Bool) -> Duration {
        generatesImages || drawsOnProjectFiles ? .seconds(600) : .zero
    }

    private var drawsOnProjectFiles: Bool { (project.current?.files ?? 0) > 0 }

    func makeImageGenerationUseCase(chatID: UUID) -> any GenerateImageUseCaseProtocol {
        generateImageUseCase ?? GenerateImageUseCase(
            repository: ImageGenerationRepository(apiClient: makeChatAPIClient(chatID: chatID)),
            attachmentRepository: attachmentRepository
        )
    }

    func makeChatRepository(
        for context: SendMessageContext, summary: Bool = false
    ) throws -> any ChatRepositoryProtocol {
        let model = context.selectedModel
        guard model.id == context.modelId else { throw CancellationError() }
        guard model.isOnDevice else {
            guard !LLMModel.isDeviceID(model.id) else { throw CancellationError() }
            return makeChatRepository(
                chatID: context.chatID, generatesImages: !summary && model.supportsNativeImageGeneration
            )
        }
        guard let limit = model.maxInputTokens else { throw CancellationError() }
        let window = min(context.contextWindowTokens ?? limit, limit)
        if model.id == LLMModel.appleDeviceID {
            return AppleChatRepository(contextWindow: window)
        }
        guard let directory = deviceModels.directory(for: model.id) else {
            throw DeviceChatError.unavailable
        }
        return MLXChatRepository(directory: directory, contextWindow: window)
    }

    func makeCompactionUseCase(for context: SendMessageContext) throws -> any CompactConversationUseCaseProtocol {
        try compactConversationUseCase ?? CompactConversationUseCase(
            repository: makeChatRepository(for: context, summary: true), attachmentRepository: attachmentRepository
        )
    }
}

private enum DeviceChatError: LocalizedError {
    case unavailable

    var errorDescription: String? {
        String(localized: "The on-device model is unavailable. Check its installation in Models.")
    }
}
