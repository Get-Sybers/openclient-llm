//
//  ProjectFileToolsTests.swift
//  openclient-llm-test
//
//  Created by Get-Sybers on 26/12/2026.
//  Copyright © 2026 Get-Sybers. AGPL-3.0, see LICENSE.
//

import XCTest
@testable import openclient_llm

@MainActor
final class ProjectFileToolsTests: XCTestCase {
    private let project = Project.fixture()
    private let plan = ProjectFile.fixture("Plan.pdf")
    private lazy var server = ProjectServerDouble([project], files: [project.id: [plan]])
    private var isAvailable = true

    func test_definition_bothTools_nameWhatTheyNeed() {
        XCTAssertEqual(search.definition.function.name, "search_project_files")
        XCTAssertEqual(search.definition.function.parameters.required, ["query"])
        XCTAssertEqual(read.definition.function.name, "read_project_file")
        XCTAssertEqual(read.definition.function.parameters.required, ["file"])
        XCTAssertTrue(search.isAvailableForAdvertisement)
        isAvailable = false
        XCTAssertFalse(search.isAvailableForAdvertisement)
        XCTAssertFalse(read.isAvailableForAdvertisement)
    }

    func test_search_answer_hasTheFilesItIsFrom() async throws {
        await server.answerSearches(with: [.init(results: [
            .init(file: plan.id, name: plan.name, text: "Sow in May.", piece: 1)
        ], beingRead: [])])
        let result = try await search.execute(arguments: #"{"query":" when to sow ","file":""}"#)
        XCTAssertTrue(result.text.hasSuffix("Sow in May."))
        XCTAssertEqual(result.projectFiles.map(\.name), ["Plan.pdf"])
        let calls = await server.calls
        XCTAssertEqual(calls, [.search("when to sow", nil)])
    }

    func test_read_numberInsteadOfText_isUnderstood() async throws {
        await server.answerTexts(with: [.init(name: plan.name, pieces: 9, from: 4, next: nil, text: "Beds.")])
        let result = try await read.execute(arguments: #"{"file":"Plan.pdf","from":4}"#)
        XCTAssertTrue(result.text.hasSuffix("Beds."))
        let calls = await server.calls
        XCTAssertEqual(calls, [.files, .text(4)])
    }

    func test_execute_missingArgument_tellsTheModel() async throws {
        for arguments in ["{}", "not json", #"{"query":" "}"#] {
            let result = try await search.execute(arguments: arguments)
            XCTAssertEqual(result.text, "query is missing. Say what to look for.", arguments)
        }
        let result = try await read.execute(arguments: "{}")
        XCTAssertEqual(result.text, "file is missing. Give the name of a file of the project.")
        let calls = await server.calls
        XCTAssertTrue(calls.isEmpty)
    }

    func test_execute_failureOfTheServer_isAnAnswerAndNotTheEndOfTheChat() async throws {
        await server.fail(with: ProjectError.refused("the search is too long"))
        let result = try await search.execute(arguments: #"{"query":"plan"}"#)
        XCTAssertTrue(result.text.hasPrefix("The project's files could not be used: The search is too long."))
        XCTAssertTrue(result.projectFiles.isEmpty)
    }

    func test_execute_chatThatLeftTheProject_endsWithoutAsking() async {
        isAvailable = false
        do {
            _ = try await search.execute(arguments: #"{"query":"plan"}"#)
            XCTFail("Searched a project that the chat is not in")
        } catch {
            XCTAssertTrue(error is CancellationError)
        }
        let calls = await server.calls
        XCTAssertTrue(calls.isEmpty)
    }

    // MARK: - Private

    private var reader: ProjectFileReader { ProjectFileReader(project: project.id, repository: server) }

    private var search: SearchProjectFilesTool {
        SearchProjectFilesTool(reader: reader) { [weak self] in self?.isAvailable == true }
    }

    private var read: ReadProjectFileTool {
        ReadProjectFileTool(reader: reader) { [weak self] in self?.isAvailable == true }
    }
}
