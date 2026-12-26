//
//  ChatProjectTests.swift
//  openclient-llm-test
//
//  Created by Get-Sybers on 26/12/2026.
//  Copyright © 2026 Get-Sybers. AGPL-3.0, see LICENSE.
//

import XCTest
@testable import openclient_llm

@MainActor
final class ChatProjectTests: XCTestCase {
    private let garden = Project.fixture("Garden")
    private let boat = Project.fixture("Boat")

    // MARK: - Which project

    func test_current_newChat_belongsWhereItWasBegun() async throws {
        let projects = try await makeProjects([garden])
        XCTAssertEqual(ChatProject(catalog: projects.catalog, folder: garden.id).current, garden)
        XCTAssertNil(ChatProject(catalog: projects.catalog).current)
        XCTAssertNil(ChatProject(catalog: projects.catalog, folder: UUID()).current)
    }

    func test_look_savedChat_belongsWhereItsFolderIs() async throws {
        // Given
        let projects = try await makeProjects([garden, boat])
        let chat = UUID()
        try await projects.folders.move([chat], to: garden.id)
        let sut = ChatProject(catalog: projects.catalog)
        var changes = 0
        sut.onChange = { changes += 1 }
        sut.savedChat = { chat }

        // When, then
        sut.look()
        await until { sut.current == garden }
        XCTAssertEqual(changes, 1)

        // The user moves the chat to another project, and then out of it.
        try await projects.folders.move([chat], to: boat.id)
        NotificationCenter.default.post(name: .conversationDidUpdate, object: nil)
        await until { sut.current == boat }
        try await projects.folders.move([chat], to: nil)
        sut.look()
        await until { sut.current == nil }
    }

    func test_follow_anotherChat_leavesTheProjectAndTheComposer() async throws {
        let projects = try await makeProjects([garden])
        let sut = ChatProject(catalog: projects.catalog, folder: garden.id)
        await sut.add([try makeFile("Plan.txt")])?.value
        await until { !sut.isAdding }
        sut.follow()
        XCTAssertNil(sut.current)
        XCTAssertTrue(sut.uploads.isEmpty)
        XCTAssertNil(sut.takeNewFiles())
    }

    func test_prepare_question_waitsForTheProjectAndItsFiles() async throws {
        let projects = try await makeProjects([garden], files: [garden.id: [.fixture("Plan.pdf")]])
        let chat = UUID()
        try await projects.folders.move([chat], to: garden.id)
        let sut = ChatProject(catalog: projects.catalog)
        sut.savedChat = { chat }
        sut.look()
        await sut.prepare()
        XCTAssertEqual(sut.current?.id, garden.id)
        XCTAssertEqual(sut.files?.map(\.name), ["Plan.pdf"])
    }

    func test_prepare_serverAway_goesOnWithoutTheFiles() async throws {
        let projects = try await makeProjects([garden])
        await projects.server.fail(with: URLError(.timedOut))
        let sut = ChatProject(catalog: projects.catalog, folder: garden.id)
        await sut.prepare()
        XCTAssertEqual(sut.current, garden)
        XCTAssertNil(sut.files)
    }

    // MARK: - Adding files

    func test_add_file_isAFileOfTheProjectAndOfTheMessage() async throws {
        // Given
        let projects = try await makeProjects([garden])
        let sut = ChatProject(catalog: projects.catalog, folder: garden.id)
        let gate = TestAsyncGate()
        await projects.server.hold(at: gate)

        // When
        let copying = sut.add([try makeFile("Plan.txt")])
        XCTAssertTrue(sut.isAdding)
        await copying?.value

        // Then
        XCTAssertEqual(sut.uploads.map(\.name), ["Plan.txt"])
        XCTAssertTrue(sut.isAdding)
        XCTAssertFalse(sut.hasNewFiles)
        await gate.open()
        await until { !sut.isAdding }
        XCTAssertTrue(sut.hasNewFiles)

        let files = try XCTUnwrap(sut.takeNewFiles())
        XCTAssertEqual(files.map(\.name), ["Plan.txt"])
        XCTAssertEqual(files.map(\.projectID), [garden.id])
        XCTAssertTrue(sut.uploads.isEmpty)
        XCTAssertNil(sut.takeNewFiles())
        XCTAssertEqual(projects.catalog.project(garden.id)?.files, 1)
    }

    func test_add_picture_goesIntoTheMessage() async throws {
        let projects = try await makeProjects([garden])
        let sut = ChatProject(catalog: projects.catalog, folder: garden.id)
        var pictures: [String] = []
        sut.onPicture = {
            pictures.append($0.name)
            $0.remove()
        }
        await sut.add([try makeFile("Bed.png"), try makeFile("Plan.txt")])?.value
        XCTAssertEqual(pictures, ["Bed.png"])
        XCTAssertEqual(sut.uploads.map(\.name), ["Plan.txt"])
    }

    func test_add_fileThatIsTooLarge_saysSoAndTakesTheOthers() async throws {
        let projects = try await makeProjects([garden])
        let sut = ChatProject(catalog: projects.catalog, folder: garden.id)
        let large = try makeFile("Large.txt", String(repeating: "x", count: 1_001))
        await sut.add([large, try makeFile("Plan.txt")])?.value
        XCTAssertEqual(sut.errorMessage, ProjectError.tooLarge(maximum: 1_000).localizedDescription)
        XCTAssertEqual(sut.uploads.map(\.name), ["Plan.txt"])
        sut.dismissError()
        XCTAssertNil(sut.errorMessage)
    }

    func test_add_chatOutsideAProject_takesNothing() async throws {
        let projects = try await makeProjects([garden])
        let sut = ChatProject(catalog: projects.catalog)
        XCTAssertNil(sut.add([try makeFile("Plan.txt")]))
        XCTAssertFalse(sut.isAdding)
    }

    func test_takeNewFiles_failedUpload_staysInTheComposer() async throws {
        let projects = try await makeProjects([garden])
        await projects.server.fail(with: URLError(.timedOut))
        let sut = ChatProject(catalog: projects.catalog, folder: garden.id)
        await sut.add([try makeFile("Plan.txt")])?.value
        await until { !sut.isAdding }
        XCTAssertNil(sut.takeNewFiles())
        let failed = try XCTUnwrap(sut.uploads.first)
        XCTAssertNil(failed.reference)
        sut.remove(failed.id)
        XCTAssertTrue(sut.uploads.isEmpty)
    }

    func test_addDropped_filesAndText_takesTheFilesOnly() async throws {
        let projects = try await makeProjects([garden])
        let sut = ChatProject(catalog: projects.catalog, folder: garden.id)
        let file = try XCTUnwrap(NSItemProvider(contentsOf: makeFile("Plan.txt")))
        let text = NSItemProvider()
        text.registerDataRepresentation(forTypeIdentifier: "public.utf8-plain-text", visibility: .all) { deliver in
            deliver(Data("Beds".utf8), nil)
            return nil
        }
        XCTAssertEqual(sut.add(dropped: [file, text]), [text])
        await until { sut.hasNewFiles }
        XCTAssertEqual(sut.uploads.map(\.name), ["Plan.txt"])
    }
}
