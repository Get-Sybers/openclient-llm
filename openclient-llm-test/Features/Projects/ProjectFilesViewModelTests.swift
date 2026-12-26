//
//  ProjectFilesViewModelTests.swift
//  openclient-llm-test
//
//  Created by Get-Sybers on 26/12/2026.
//  Copyright © 2026 Get-Sybers. AGPL-3.0, see LICENSE.
//

import XCTest
@testable import openclient_llm

@MainActor
final class ProjectFilesViewModelTests: XCTestCase {
    private let project = Project.fixture()

    func test_watch_fileThatIsBeingRead_isFollowedUntilItIsReady() async throws {
        // Given
        let id = UUID()
        let projects = try await makeProjects([project], files: [
            project.id: [.fixture("Plan.pdf", id: id, state: .reading)]
        ])
        let sut = ProjectFilesViewModel(project: project.id, catalog: projects.catalog, pause: .zero)
        XCTAssertEqual(sut.phase, .loading)

        // When
        let watching = Task { await sut.watch() }
        await until { sut.phase == .loaded }
        XCTAssertTrue(sut.isSettling)
        await projects.server.set([.fixture("Plan.pdf", id: id, vectorsDue: 2)], in: project.id)
        await until { sut.files.first?.state == .ready }
        XCTAssertTrue(sut.isSettling)
        await projects.server.set([.fixture("Plan.pdf", id: id)], in: project.id)
        await watching.value

        // Then
        XCTAssertFalse(sut.isSettling)
        XCTAssertEqual(sut.files.map(\.name), ["Plan.pdf"])
    }

    func test_watch_noConnection_saysSoOnce() async throws {
        let projects = try await makeProjects([project])
        await projects.server.fail(with: ProjectError.notFound)
        let sut = ProjectFilesViewModel(project: project.id, catalog: projects.catalog)
        await sut.watch()
        XCTAssertEqual(sut.phase, .failed(ProjectError.notFound.localizedDescription))

        await projects.server.fail(with: nil)
        await sut.refresh()
        XCTAssertEqual(sut.phase, .loaded)
        XCTAssertFalse(sut.isRefreshing)
    }

    func test_refresh_failureAfterTheFirstList_keepsTheFiles() async throws {
        let projects = try await makeProjects([project], files: [project.id: [.fixture()]])
        let sut = ProjectFilesViewModel(project: project.id, catalog: projects.catalog)
        await sut.watch()
        await projects.server.fail(with: URLError(.timedOut))
        await sut.refresh()
        XCTAssertEqual(sut.phase, .loaded)
        XCTAssertEqual(sut.files.count, 1)
        XCTAssertNotNil(sut.errorMessage)
        sut.dismissError()
        XCTAssertNil(sut.errorMessage)
    }

    func test_add_files_areUploadsUntilTheyArrive() async throws {
        let projects = try await makeProjects([project])
        let sut = ProjectFilesViewModel(project: project.id, catalog: projects.catalog)
        await sut.watch()
        let gate = TestAsyncGate()
        await projects.server.hold(at: gate)
        await sut.add([try makeFile("Plan.txt"), try makeFile("Empty.txt", "")])
        XCTAssertEqual(sut.uploads.map(\.name), ["Plan.txt"])
        XCTAssertEqual(sut.errorMessage, ProjectError.emptyFile.localizedDescription)
        await gate.open()
        await until { sut.uploads.isEmpty }
        XCTAssertEqual(sut.files.map(\.name), ["Plan.txt"])
    }

    func test_addDropped_nothingToKeep_isRefused() async throws {
        let projects = try await makeProjects([project])
        let sut = ProjectFilesViewModel(project: project.id, catalog: projects.catalog)
        XCTAssertFalse(sut.add(dropped: []))
        let file = try XCTUnwrap(NSItemProvider(contentsOf: makeFile("Plan.txt")))
        XCTAssertTrue(sut.add(dropped: [file]))
        await until { projects.catalog.project(project.id)?.files == 1 }
    }

    func test_delete_file_isOffTheListOrSaysWhyNot() async throws {
        let (first, second) = (ProjectFile.fixture("a"), ProjectFile.fixture("b"))
        let projects = try await makeProjects([project], files: [project.id: [first, second]])
        let sut = ProjectFilesViewModel(project: project.id, catalog: projects.catalog)
        await sut.watch()
        await sut.delete(first)
        XCTAssertEqual(sut.files, [second])
        XCTAssertNil(sut.errorMessage)

        await projects.server.fail(with: URLError(.timedOut))
        await sut.delete(second)
        XCTAssertEqual(sut.files, [second])
        XCTAssertNotNil(sut.errorMessage)
    }
}
