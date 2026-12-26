//
//  ProjectEditorViewModelTests.swift
//  openclient-llm-test
//
//  Created by Get-Sybers on 26/12/2026.
//  Copyright © 2026 Get-Sybers. AGPL-3.0, see LICENSE.
//

import XCTest
@testable import openclient_llm

@MainActor
final class ProjectEditorViewModelTests: XCTestCase {
    func test_save_newProject_isMadeWithTrimmedText() async throws {
        let projects = try await makeProjects()
        let sut = ProjectEditorViewModel(catalog: projects.catalog)
        XCTAssertFalse(sut.canSave)
        sut.name = "  Garden "
        sut.instructions = "\nBe brief. "
        XCTAssertTrue(sut.canSave)
        let project = await sut.save()
        XCTAssertEqual(project?.name, "Garden")
        XCTAssertEqual(project?.instructions, "Be brief.")
        XCTAssertEqual(projects.catalog.projects.map(\.id), [project?.id])
        XCTAssertFalse(sut.isSaving)
    }

    func test_canSave_knownProject_onlyWithAChange() async throws {
        let project = Project.fixture("Garden", instructions: "Be brief.")
        let projects = try await makeProjects([project])
        let sut = ProjectEditorViewModel(project: project, catalog: projects.catalog)
        XCTAssertFalse(sut.canSave)
        sut.name = "Garden "
        XCTAssertFalse(sut.canSave)
        sut.instructions = ""
        XCTAssertTrue(sut.canSave)
        let saved = await sut.save()
        XCTAssertEqual(saved?.instructions, "")
        XCTAssertEqual(projects.catalog.project(project.id)?.instructions, "")
    }

    func test_canSave_instructions_areCountedAsTheServerDoes() async throws {
        let projects = try await makeProjects()
        let sut = ProjectEditorViewModel(catalog: projects.catalog)
        sut.name = "Garden"
        // One sign to the reader, seven code points to the server, which takes 40.
        sut.instructions = String(repeating: "👨‍👩‍👧‍👦", count: 5)
        XCTAssertEqual(sut.instructionsLength, 35)
        XCTAssertTrue(sut.canSave)
        sut.instructions += "👨‍👩‍👧‍👦"
        XCTAssertFalse(sut.canSave)
        let saved = await sut.save()
        XCTAssertNil(saved)
    }

    func test_save_refusal_keepsTheDraftAndSaysWhy() async throws {
        let projects = try await makeProjects()
        await projects.server.fail(with: ProjectError.refused("there are 200 projects already"))
        let sut = ProjectEditorViewModel(catalog: projects.catalog)
        sut.name = "Garden"
        let saved = await sut.save()
        XCTAssertNil(saved)
        XCTAssertEqual(sut.name, "Garden")
        XCTAssertEqual(sut.errorMessage, "There are 200 projects already.")
        XCTAssertTrue(sut.canSave)
    }
}
