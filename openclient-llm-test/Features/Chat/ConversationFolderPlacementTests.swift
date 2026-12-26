//
//  ConversationFolderPlacementTests.swift
//  openclient-llm-test
//
//  Created by Get-Sybers on 26/12/2026.
//  Copyright © 2026 Get-Sybers. AGPL-3.0, see LICENSE.
//

import XCTest
@testable import openclient_llm

@MainActor
final class ConversationFolderPlacementTests: XCTestCase {
    func test_place_sameProjectOnTwoDevices_isOneFolderWithTheLastName() async throws {
        // Given
        let harness = try TwoDeviceCloudHarness()
        let first = ConversationFolderRepository(repository: harness.deviceA.conversations)
        let second = ConversationFolderRepository(repository: harness.deviceB.conversations)
        let project = UUID()

        // When
        harness.cloudProvider.setAvailable(false)
        try await first.place(project, name: "Garden")
        try await second.place(project, name: "Garden")
        harness.cloudProvider.setAvailable(true)
        await harness.deviceA.conversations.synchronize()
        await harness.deviceB.conversations.synchronize()
        try await second.place(project, name: "Allotment")
        await harness.deviceA.conversations.synchronize()

        // Then
        for repository in [first, second] {
            let folders = try await repository.load().folders
            XCTAssertEqual(folders.map(\.id), [project])
            XCTAssertEqual(folders.map(\.name), ["Allotment"])
        }
    }

    func test_place_folderThatIsThere_keepsItsChats() async throws {
        let harness = try TwoDeviceCloudHarness()
        let sut = ConversationFolderRepository(repository: harness.deviceA.conversations)
        let project = UUID()
        try await sut.place(project, name: "Garden")
        let chat = try await harness.deviceA.conversations.save(
            Conversation(modelId: "model"), expectedBase: nil, creationPlacement: .folder(project)
        )
        let before = try await sut.load()
        try await sut.place(project, name: "Garden")
        let after = try await sut.load()
        XCTAssertEqual(after, before)
        XCTAssertEqual(after.folderID(for: chat.id), project)
    }
}
