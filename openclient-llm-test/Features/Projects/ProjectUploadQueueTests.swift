//
//  ProjectUploadQueueTests.swift
//  openclient-llm-test
//
//  Created by Get-Sybers on 26/12/2026.
//  Copyright © 2026 Get-Sybers. AGPL-3.0, see LICENSE.
//

import XCTest
@testable import openclient_llm

@MainActor
final class ProjectUploadQueueTests: XCTestCase {
    private let project = Project.fixture()
    private let gate = TestAsyncGate()
    private let sut = ProjectUploadQueue()
    private lazy var server = ProjectServerDouble([project])

    func test_add_severalFiles_areSentTwoAtOnceInTheirOrder() async throws {
        // Given
        await server.hold(2, at: gate)

        // When
        for name in ["a", "b", "c"] { try await add(name) }
        await server.untilCalled(2)

        // Then
        XCTAssertEqual(sut.uploads.map(\.isUnderway), [true, true, true])
        XCTAssertEqual(sut.uploads.last?.state, .waiting)
        let calls = await server.calls
        XCTAssertEqual(calls, [.upload("a"), .upload("b")])

        await gate.open()
        await until { sut.uploads.allSatisfy { $0.reference != nil } }
        let all = await server.calls
        XCTAssertEqual(all.count, 3)
    }

    func test_add_fileThatArrived_isReportedAndItsCopyRemoved() async throws {
        var arrived: [String] = []
        sut.onArrival = { file, project in
            arrived.append(file.name)
            XCTAssertEqual(project, self.project.id)
        }
        let id = try await add("Plan.txt")
        await until { sut[id]?.isUnderway == false }
        let upload = try XCTUnwrap(sut[id])
        XCTAssertEqual(arrived, ["Plan.txt"])
        XCTAssertEqual(upload.reference?.name, "Plan.txt")
        XCTAssertEqual(upload.reference?.size, 4)
        XCTAssertEqual(upload.reference?.projectID, project.id)
        XCTAssertFalse(exists(upload))
    }

    func test_retry_failedUpload_sendsTheKeptCopyAgain() async throws {
        // Given
        await server.fail(with: ProjectError.refused("the project is full"))
        let id = try await add("Plan.txt")
        await until { sut[id]?.isUnderway == false }
        XCTAssertEqual(sut[id]?.state, .failed("The project is full."))
        XCTAssertNil(sut[id]?.reference)
        XCTAssertTrue(exists(try XCTUnwrap(sut[id])))

        // When
        await server.fail(with: nil)
        sut.retry(id)
        await until { sut[id]?.isUnderway == false }

        // Then
        XCTAssertNotNil(sut[id]?.reference)
    }

    func test_retry_uploadThatDidNotFail_changesNothing() async throws {
        let id = try await add("Plan.txt")
        await until { sut[id]?.isUnderway == false }
        sut.retry(id)
        XCTAssertNotNil(sut[id]?.reference)
    }

    func test_remove_uploadUnderway_isCalledOffAndTheNextOneBegins() async throws {
        // Given
        await server.hold(2, at: gate)
        let first = try await add("a")
        try await add("b")
        let last = try await add("c")
        await server.untilCalled(2)
        let upload = try XCTUnwrap(sut[first])

        // When
        sut.remove(first)
        await until { sut[last]?.isUnderway == false }

        // Then
        XCTAssertNil(sut[first])
        XCTAssertFalse(exists(upload))
        XCTAssertNotNil(sut[last]?.reference)
        await gate.open()
        await until { sut.uploads.allSatisfy { $0.reference != nil } }
        XCTAssertEqual(sut.uploads.map(\.name), ["b", "c"])
    }

    func test_removeAll_ofOneProject_leavesTheOthers() async throws {
        let other = UUID()
        await server.fail(with: URLError(.timedOut))
        try await add("a")
        try await add("b", to: other)
        sut.removeAll(in: project.id)
        XCTAssertEqual(sut.uploads.map(\.name), ["b"])
        XCTAssertEqual(sut.uploads(to: other).count, 1)
        sut.removeAll()
        XCTAssertTrue(sut.uploads.isEmpty)
    }

    // MARK: - Private

    @discardableResult
    private func add(_ name: String, to project: UUID? = nil) async throws -> UUID {
        let file = try await StagedProjectFile.copy(of: makeFile(name), maximum: 100)
        return sut.add(file, to: project ?? self.project.id, through: server)
    }

    private func exists(_ upload: ProjectUpload) -> Bool {
        FileManager.default.fileExists(atPath: upload.source.url.path)
    }
}
