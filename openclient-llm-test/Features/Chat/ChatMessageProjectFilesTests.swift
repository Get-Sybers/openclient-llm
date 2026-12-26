//
//  ChatMessageProjectFilesTests.swift
//  openclient-llm-test
//
//  Created by Get-Sybers on 26/12/2026.
//  Copyright © 2026 Get-Sybers. AGPL-3.0, see LICENSE.
//

import XCTest
@testable import openclient_llm

@MainActor
final class ChatMessageProjectFilesTests: XCTestCase {
    private let file = ProjectFileReference(id: UUID(), projectID: UUID(), name: "Plan.pdf", size: 5)

    func test_codable_filesOfAProject_areKept() throws {
        let message = ChatMessage(role: .user, content: "When do I sow?", projectFiles: [file])
        let restored = try JSONDecoder().decode(ChatMessage.self, from: JSONEncoder().encode(message))
        XCTAssertEqual(restored, message)
        XCTAssertEqual(restored.projectFiles, [file])
    }

    func test_codable_messageWithoutFiles_isWrittenAsBefore() throws {
        let data = try JSONEncoder().encode(ChatMessage(role: .user, content: "Hello"))
        XCTAssertFalse(try XCTUnwrap(String(data: data, encoding: .utf8)).contains("projectFiles"))
        XCTAssertNil(try JSONDecoder().decode(ChatMessage.self, from: data).projectFiles)
    }

    func test_hasSameRequestContent_filesOfTheQuestion_countAndThoseOfTheAnswerDoNot() {
        for (role, isSame) in [(ChatMessage.Role.user, false), (.assistant, true)] {
            let plain = ChatMessage(role: role, content: "Text")
            var withFiles = plain
            withFiles.projectFiles = [file]
            XCTAssertEqual(withFiles.hasSameRequestContent(as: plain), isSame)
        }
    }
}
