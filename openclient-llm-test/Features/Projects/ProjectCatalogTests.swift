//
//  ProjectCatalogTests.swift
//  openclient-llm-test
//
//  Created by Get-Sybers on 26/12/2026.
//  Copyright © 2026 Get-Sybers. AGPL-3.0, see LICENSE.
//

import XCTest
@testable import openclient_llm

@MainActor
final class ProjectCatalogTests: XCTestCase {
    private let garden = Project.fixture("Garden")
    private let boat = Project.fixture("boat 10")
    private let small = Project.fixture("Boat 9")

    // MARK: - Loading

    func test_refresh_projectsOfTheServer_areSortedAsPeopleDo() async throws {
        let sut = try await makeProjects([garden, boat, small])
        XCTAssertEqual(sut.catalog.projects.map(\.name), ["Boat 9", "boat 10", "Garden"])
        XCTAssertEqual(sut.catalog.limits, ProjectServerDouble.limits)
        XCTAssertTrue(sut.catalog.isAvailable)
        XCTAssertFalse(sut.catalog.isLoading)
        XCTAssertEqual(sut.catalog.project(boat.id), boat)
        XCTAssertNil(sut.catalog.project(nil))
    }

    func test_refresh_serverWithoutProjects_showsNoSignOfThem() async throws {
        let sut = try await makeProjects([garden])
        await sut.server.fail(with: ProjectError.unsupported)
        await sut.refresh()
        XCTAssertFalse(sut.catalog.isAvailable)
        XCTAssertTrue(sut.catalog.projects.isEmpty)
        XCTAssertNil(sut.catalog.errorMessage)
        XCTAssertNil(sut.store.load(scope: "first-server"))
    }

    func test_refresh_noConnection_keepsTheListAndSaysSo() async throws {
        let sut = try await makeProjects([garden])
        await sut.server.fail(with: URLError(.notConnectedToInternet))
        await sut.refresh()
        XCTAssertEqual(sut.catalog.projects, [garden])
        XCTAssertTrue(sut.catalog.isAvailable)
        XCTAssertNotNil(sut.catalog.errorMessage)

        await sut.server.fail(with: nil)
        await sut.refresh()
        XCTAssertNil(sut.catalog.errorMessage)
    }

    func test_loadIfNeeded_onceAnswered_asksNoMore() async throws {
        let sut = try await makeProjects([garden])
        sut.catalog.loadIfNeeded()
        await sut.settle()
        let calls = await sut.server.calls
        XCTAssertEqual(calls, [.list])
    }

    func test_init_theLastList_isThereBeforeTheServerAnswers() async throws {
        let sut = try await makeProjects([garden, small])
        let restarted = ProjectCatalog(settings: sut.settings, store: sut.store)
        XCTAssertEqual(restarted.projects, [small, garden])
        XCTAssertTrue(restarted.isAvailable)
    }

    func test_init_theListOfAnotherServer_isForgotten() async throws {
        let sut = try await makeProjects([garden])
        sut.keychain.mcpAuthorizationScope = "second-server"
        let restarted = ProjectCatalog(settings: sut.settings, store: sut.store)
        XCTAssertTrue(restarted.projects.isEmpty)
        XCTAssertFalse(restarted.isAvailable)
        XCTAssertNil(sut.store.load(scope: "first-server"))
    }

    // MARK: - Another server

    func test_changeServer_projectsFilesAndUploads_areGoneAtOnce() async throws {
        let sut = try await makeProjects([garden], files: [garden.id: [.fixture()]])
        try await sut.catalog.loadFiles(of: garden.id)
        sut.catalog.rememberTakesNoTools("small-model")
        let gate = TestAsyncGate()
        await sut.server.hold(at: gate)
        let file = try await StagedProjectFile.copy(of: makeFile("Plan.txt"), maximum: 100)
        try sut.catalog.upload(file, to: garden.id)

        sut.changeServer()

        XCTAssertTrue(sut.catalog.projects.isEmpty)
        XCTAssertTrue(sut.catalog.files.isEmpty)
        XCTAssertTrue(sut.catalog.uploads.uploads.isEmpty)
        XCTAssertFalse(sut.catalog.isAvailable)
        XCTAssertFalse(sut.catalog.takesNoTools("small-model"))
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.url.path))
        await gate.open()
    }

    func test_changeServer_theAnswerOfTheFormerOne_isDropped() async throws {
        let sut = try await makeProjects()
        await sut.server.set([garden])
        let gate = TestAsyncGate()
        await sut.server.hold(at: gate)
        sut.catalog.refresh()
        let loading = sut.catalog.loading
        await sut.server.untilCalled(2)

        sut.changeServer()
        await gate.open()
        await loading?.value

        XCTAssertTrue(sut.catalog.projects.isEmpty)
        XCTAssertFalse(sut.catalog.isAvailable)
    }

    func test_repository_serverThatTheListIsNotFrom_isRefused() async throws {
        let sut = try await makeProjects([garden])
        sut.keychain.mcpAuthorizationScope = "second-server"
        XCTAssertThrowsError(try sut.catalog.repository()) {
            XCTAssertEqual($0 as? ProjectError, .unsupported)
        }
    }

    // MARK: - Folders of the chats

    func test_refresh_eachProject_hasAFolderWithItsIdAndName() async throws {
        let sut = try await makeProjects([garden, small])
        XCTAssertEqual(sut.folders.names, [garden.id: "Garden", small.id: "Boat 9"])

        var renamed = garden
        renamed.name = "Allotment"
        await sut.server.set([renamed])
        await sut.refresh()
        XCTAssertEqual(sut.folders.names[garden.id], "Allotment")
    }

    func test_plain_foldersOfProjects_areLeftOut() async throws {
        let sut = try await makeProjects([garden])
        let own = try await sut.folders.create(name: "Letters")
        XCTAssertEqual(sut.catalog.plain(sut.folders.snapshot.folders).map(\.id), [own.id])
    }

    // MARK: - Changing

    func test_create_newProject_isListedAndHasAFolder() async throws {
        let sut = try await makeProjects([garden])
        let project = try await sut.catalog.create(name: "Boat", instructions: "Be brief.")
        XCTAssertEqual(sut.catalog.projects.map(\.name), ["Boat", "Garden"])
        XCTAssertEqual(sut.catalog.project(project.id)?.instructions, "Be brief.")
        XCTAssertEqual(sut.folders.names[project.id], "Boat")
        XCTAssertEqual(sut.store.load(scope: "first-server")?.data.map(\.name), ["Boat", "Garden"])
    }

    func test_create_listThatHasItAlready_showsItOnce() async throws {
        // Given: the project is made, but the answer that says so is late.
        let sut = try await makeProjects()
        let gate = TestAsyncGate()
        await sut.server.hold(at: gate)
        let creation = Task { try await sut.catalog.create(name: "Boat", instructions: "") }
        await sut.server.untilCalled(2)

        // When
        await sut.refresh()
        await gate.open()
        _ = try await creation.value

        // Then
        XCTAssertEqual(sut.catalog.projects.map(\.name), ["Boat"])
    }

    func test_create_listFromBefore_isAskedForAgain() async throws {
        let sut = try await makeProjects()
        let gate = TestAsyncGate()
        await sut.server.hold(at: gate)
        sut.catalog.refresh()
        await sut.server.untilCalled(2)

        try await sut.catalog.create(name: "Boat", instructions: "")
        await gate.open()
        await sut.settle()

        XCTAssertEqual(sut.catalog.projects.map(\.name), ["Boat"])
        let calls = await sut.server.calls
        XCTAssertEqual(calls, [.list, .list, .create("Boat"), .list])
    }

    func test_update_nameAndInstructions_areThoseOfTheServer() async throws {
        let sut = try await makeProjects([garden, small])
        try await sut.catalog.update(garden.id, name: "Allotment", instructions: "Metric units.")
        XCTAssertEqual(sut.catalog.projects.map(\.name), ["Allotment", "Boat 9"])
        XCTAssertEqual(sut.catalog.project(garden.id)?.instructions, "Metric units.")
        XCTAssertEqual(sut.folders.names[garden.id], "Allotment")
    }

    func test_delete_project_leavesItsFolderWithTheChats() async throws {
        let sut = try await makeProjects([garden], files: [garden.id: [.fixture()]])
        try await sut.catalog.loadFiles(of: garden.id)
        try await sut.catalog.delete(garden.id)
        XCTAssertTrue(sut.catalog.projects.isEmpty)
        XCTAssertNil(sut.catalog.files[garden.id])
        XCTAssertEqual(sut.catalog.plain(sut.folders.snapshot.folders).map(\.name), ["Garden"])
    }

    func test_delete_projectThatIsGoneAlready_isNoFailure() async throws {
        let sut = try await makeProjects([garden])
        await sut.server.set([])
        try await sut.catalog.delete(garden.id)
        XCTAssertTrue(sut.catalog.projects.isEmpty)
    }

    func test_delete_failure_keepsTheProject() async throws {
        let sut = try await makeProjects([garden])
        await sut.server.fail(with: URLError(.timedOut))
        do {
            try await sut.catalog.delete(garden.id)
            XCTFail("Deleted without the server")
        } catch {
            XCTAssertEqual(sut.catalog.projects, [garden])
        }
    }

    // MARK: - Files

    func test_loadFiles_countsThem() async throws {
        let sut = try await makeProjects([garden], files: [garden.id: [.fixture("a"), .fixture("b")]])
        let changed = expectation(forNotification: .projectCatalogDidChange, object: sut.catalog)
        changed.assertForOverFulfill = false
        try await sut.catalog.loadFiles(of: garden.id)
        await fulfillment(of: [changed], timeout: 5)
        XCTAssertEqual(sut.catalog.files[garden.id]?.map(\.name), ["a", "b"])
        XCTAssertEqual(sut.catalog.project(garden.id)?.files, 2)
    }

    func test_loadFiles_projectDeletedElsewhere_takesItOffTheList() async throws {
        let sut = try await makeProjects([garden])
        await sut.server.set([])
        do {
            try await sut.catalog.loadFiles(of: garden.id)
            XCTFail("Listed the files of a project that is gone")
        } catch {
            XCTAssertEqual(error as? ProjectError, .notFound)
        }
        await sut.settle()
        XCTAssertTrue(sut.catalog.projects.isEmpty)
    }

    func test_upload_fileThatArrived_isTheFirstOfTheList() async throws {
        let sut = try await makeProjects([garden], files: [garden.id: [.fixture("Old.txt")]])
        try await sut.catalog.loadFiles(of: garden.id)
        let file = try await StagedProjectFile.copy(of: makeFile("New.txt"), maximum: 100)
        let upload = try sut.catalog.upload(file, to: garden.id)
        await until { sut.catalog.uploads[upload]?.isUnderway == false }
        XCTAssertEqual(sut.catalog.files[garden.id]?.map(\.name), ["New.txt", "Old.txt"])
        XCTAssertEqual(sut.catalog.project(garden.id)?.files, 2)
    }

    func test_upload_withoutTheList_countsTheFile() async throws {
        let sut = try await makeProjects([.fixture(id: garden.id, files: 4)])
        let file = try await StagedProjectFile.copy(of: makeFile("New.txt"), maximum: 100)
        let upload = try sut.catalog.upload(file, to: garden.id)
        await until { sut.catalog.uploads[upload]?.isUnderway == false }
        XCTAssertNil(sut.catalog.files[garden.id])
        XCTAssertEqual(sut.catalog.project(garden.id)?.files, 5)
    }

    func test_deleteFile_goneOrNot_isOffTheList() async throws {
        let (first, second) = (ProjectFile.fixture("a"), ProjectFile.fixture("b"))
        let sut = try await makeProjects([garden], files: [garden.id: [first, second]])
        try await sut.catalog.loadFiles(of: garden.id)
        try await sut.catalog.deleteFile(first.id, from: garden.id)
        XCTAssertEqual(sut.catalog.files[garden.id], [second])

        await sut.server.set([], in: garden.id)
        try await sut.catalog.deleteFile(second.id, from: garden.id)
        XCTAssertEqual(sut.catalog.files[garden.id], [])
        XCTAssertEqual(sut.catalog.project(garden.id)?.files, 0)
    }
}
