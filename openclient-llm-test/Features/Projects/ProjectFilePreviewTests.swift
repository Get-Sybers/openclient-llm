//
//  ProjectFilePreviewTests.swift
//  openclient-llm-test
//
//  Created by Get-Sybers on 26/12/2026.
//  Copyright © 2026 Get-Sybers. AGPL-3.0, see LICENSE.
//

import XCTest
@testable import openclient_llm

@MainActor
final class ProjectFilePreviewTests: XCTestCase {
    private let project = Project.fixture()
    private let plan = ProjectFile.fixture("Plan.pdf")

    func test_open_file_isShownWithItsNameUntilClosed() async throws {
        let sut = ProjectFilePreview(catalog: try await makeCatalog())
        let opening = sut.open(plan.id, name: plan.name, in: project.id)
        XCTAssertEqual(sut.loading, plan.id)
        await opening.value
        let url = try XCTUnwrap(sut.url)
        XCTAssertNil(sut.loading)
        XCTAssertEqual(url.lastPathComponent, "Plan.pdf")
        XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), "The content of Plan.pdf")
        sut.close()
        XCTAssertNil(sut.url)
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.deletingLastPathComponent().path))
    }

    func test_open_nameThatIsAPath_staysInItsDirectory() async throws {
        let sut = ProjectFilePreview(catalog: try await makeCatalog())
        for (name, shown) in [("../../etc/passwd", "..-..-etc-passwd"), ("..", "file"), ("", "file")] {
            await sut.open(plan.id, name: name, in: project.id).value
            let url = try XCTUnwrap(sut.url)
            XCTAssertEqual(url.lastPathComponent, shown)
            XCTAssertEqual(url.pathComponents.suffix(3).first, "ProjectPreviews")
        }
        sut.close()
    }

    func test_open_fileThatIsGone_saysSo() async throws {
        let sut = ProjectFilePreview(catalog: try await makeCatalog())
        await sut.open(UUID(), name: "Old.pdf", in: project.id).value
        XCTAssertNil(sut.url)
        XCTAssertNil(sut.loading)
        XCTAssertEqual(sut.errorMessage, ProjectError.notFound.localizedDescription)
        sut.close()
        XCTAssertNil(sut.errorMessage)
    }

    func test_close_fileOnItsWay_neverShowsUp() async throws {
        let fixture = try await makeProjects([project], files: [project.id: [plan]])
        let gate = TestAsyncGate()
        await fixture.server.hold(at: gate)
        let sut = ProjectFilePreview(catalog: fixture.catalog)
        let opening = sut.open(plan.id, name: plan.name, in: project.id)
        await fixture.server.untilCalled(2)
        sut.close()
        await gate.open()
        await opening.value
        XCTAssertNil(sut.url)
        XCTAssertNil(sut.errorMessage)
    }

    private func makeCatalog() async throws -> ProjectCatalog {
        try await makeProjects([project], files: [project.id: [plan]]).catalog
    }
}
