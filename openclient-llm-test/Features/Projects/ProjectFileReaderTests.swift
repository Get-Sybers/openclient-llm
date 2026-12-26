//
//  ProjectFileReaderTests.swift
//  openclient-llm-test
//
//  Created by Get-Sybers on 26/12/2026.
//  Copyright © 2026 Get-Sybers. AGPL-3.0, see LICENSE.
//

import XCTest
@testable import openclient_llm

@MainActor
final class ProjectFileReaderTests: XCTestCase {
    private let project = Project.fixture()
    private let plan = ProjectFile.fixture("Plan 2026.pdf")

    // MARK: - Search

    func test_search_passages_comeWithNameSectionAndPiece() async throws {
        let server = makeServer()
        await server.answerSearches(with: [.init(results: [
            passage("Sow in May.", section: "Beds", piece: 4), passage("Water daily.", piece: 9)
        ], beingRead: [])])
        let answer = try await makeSUT(server).search("when to sow", file: "Plan 2026.pdf")
        XCTAssertTrue(answer.text.hasSuffix("""
        From Plan 2026.pdf, section Beds, piece 4:
        Sow in May.

        From Plan 2026.pdf, piece 9:
        Water daily.
        """), answer.text)
        XCTAssertEqual(answer.files.map(\.name), ["Plan 2026.pdf"])
        XCTAssertEqual(answer.files.first?.projectID, project.id)
        let calls = await server.calls
        XCTAssertEqual(calls, [.search("when to sow", "Plan 2026.pdf")])
    }

    func test_search_nothingFound_saysSo() async throws {
        let answer = try await makeSUT(makeServer()).search("boats", file: nil)
        XCTAssertEqual(answer.text, "Nothing was found in the project's files.")
        XCTAssertTrue(answer.files.isEmpty)
    }

    func test_search_fileOfTheQuestionIsStillRead_waitsForIt() async throws {
        let server = makeServer()
        await server.answerSearches(with: [
            .init(results: [passage("Old plan.")], beingRead: ["New.pdf"]),
            .init(results: [passage("New plan.")], beingRead: [])
        ])
        let awaited = ProjectFileReference(id: UUID(), projectID: project.id, name: "New.pdf", size: 1)
        let answer = try await makeSUT(server, awaited: [awaited]).search("plan", file: nil)
        XCTAssertTrue(answer.text.hasSuffix("New plan."))
    }

    func test_search_anotherFileIsStillRead_answersAndSaysSo() async throws {
        let server = makeServer()
        await server.answerSearches(with: [.init(results: [passage("Sow in May.")], beingRead: ["Later.pdf"])])
        let answer = try await makeSUT(server).search("sow", file: nil)
        XCTAssertTrue(answer.text.contains("still reading them: Later.pdf."))
        XCTAssertTrue(answer.text.hasSuffix("Sow in May."))
        let calls = await server.calls
        XCTAssertEqual(calls.count, 1)
    }

    func test_search_readingTakesTooLong_givesUp() async throws {
        let server = makeServer()
        await server.answerSearches(with: [.init(results: [], beingRead: ["Later.pdf"])])
        let answer = try await makeSUT(server, patience: .zero).search("sow", file: nil)
        XCTAssertTrue(answer.text.hasPrefix("Nothing was found in the project's files. Not searched"))
    }

    func test_search_morePassagesThanFit_dropsTheLast() async throws {
        let server = makeServer()
        let long = String(repeating: "x", count: 5_000)
        await server.answerSearches(with: [.init(results: (1...4).map { passage(long, piece: $0) }, beingRead: [])])
        let answer = try await makeSUT(server).search("x", file: nil)
        XCTAssertTrue(answer.text.contains("piece 2:"))
        XCTAssertFalse(answer.text.contains("piece 3:"))
        XCTAssertLessThanOrEqual(size(answer), ProjectFileReader.maximumBytes)
    }

    // MARK: - Read

    func test_read_nameAsPeopleAndModelsWriteIt_findsTheFile() async throws {
        let server = makeServer([plan, .fixture("Notes.md")])
        await server.answerTexts(with: [.init(name: plan.name, pieces: 1, from: 0, next: nil, text: "Beds.")])
        for name in ["Plan 2026.pdf", " plan 2026.PDF ", "2026", plan.id.uuidString.lowercased()] {
            let answer = try await makeSUT(server).read(name, from: nil)
            XCTAssertEqual(answer.text, "The whole text of Plan 2026.pdf.\n\nBeds.", name)
            XCTAssertEqual(answer.files.map(\.id), [plan.id])
        }
    }

    func test_read_nameThatFitsNoneOrTwo_listsTheNames() async throws {
        let server = makeServer([plan, .fixture("Plan 2025.pdf")])
        for name in ["Plan", "Boat.pdf"] {
            let answer = try await makeSUT(server).read(name, from: nil)
            XCTAssertEqual(answer.text, """
            The project has no file called \(name). It has these: Plan 2026.pdf, Plan 2025.pdf.
            """)
            XCTAssertTrue(answer.files.isEmpty)
        }
        let empty = try await makeSUT(makeServer([])).read("Plan", from: nil)
        XCTAssertEqual(empty.text, "The project has no files.")
    }

    func test_read_fileThatCannotBeRead_saysWhy() async throws {
        let refused = ProjectFile.fixture("Scan.pdf", state: .refused, reason: "it holds no text")
        let waiting = ProjectFile.fixture("Later.pdf", state: .waiting)
        let sut = makeSUT(makeServer([refused, waiting]), patience: .zero)
        let first = try await sut.read("Scan.pdf", from: nil)
        XCTAssertEqual(first.text, "The server could not read Scan.pdf: it holds no text.")
        let second = try await sut.read("Later.pdf", from: nil)
        XCTAssertEqual(
            second.text, "The server is still reading Later.pdf. Tell the user to ask again in a few minutes."
        )
    }

    func test_read_fileThatIsBeingRead_waitsForIt() async throws {
        let id = UUID()
        let server = makeServer([.fixture("New.pdf", id: id, state: .reading)])
        await server.answerTexts(with: [.init(name: "New.pdf", pieces: 1, from: 0, next: nil, text: "Beds.")])
        let reading = Task { try await makeSUT(server).read("New.pdf", from: nil) }
        await server.untilCalled(2)
        await server.set([.fixture("New.pdf", id: id)], in: project.id)
        let answer = try await reading.value
        XCTAssertTrue(answer.text.hasSuffix("Beds."))
    }

    func test_read_longText_isGivenInPartsWithoutAGap() async throws {
        // Given: two pages of the server, with signs that take more room when they are wrapped for the model.
        let line = "Zeile \"eins\" \\ größer 🌱\n"
        let pages = [String(repeating: line, count: 700), String(repeating: "y", count: 13_000)]
        let server = makeServer()
        await server.answerTexts(with: [
            .init(name: plan.name, pieces: 30, from: 0, next: 16, text: pages[0]),
            .init(name: plan.name, pieces: 30, from: 16, next: nil, text: pages[1])
        ])

        // When
        var (parts, position, asked) = ([String](), String?.none, 0)
        repeat {
            let answer = try await makeSUT(server).read(plan.name, from: position)
            XCTAssertLessThanOrEqual(size(answer), ProjectFileReader.maximumBytes + 300)
            let halves = answer.text.split(separator: "\n\n", maxSplits: 1)
            parts.append(String(try XCTUnwrap(halves.last)))
            position = try next(in: String(try XCTUnwrap(halves.first)))
            asked += 1
        } while position != nil && asked < 20

        // Then
        XCTAssertEqual(parts.joined(), pages.joined())
        XCTAssertTrue(parts[0].hasSuffix("\n"))
        let calls = await server.calls
        XCTAssertEqual(calls.prefix(2), [.files, .text(0)])
    }

    func test_read_onFromAPassage_saysWhereItIsInTheFile() async throws {
        let server = makeServer()
        await server.answerTexts(with: [.init(name: plan.name, pieces: 30, from: 16, next: nil, text: "Beds.")])
        let answer = try await makeSUT(server).read(plan.name, from: "16")
        XCTAssertEqual(answer.text, """
        The text of Plan 2026.pdf from piece 16 on. Its pieces are 0 to 29. The file ends with it.

        Beds.
        """)
    }

    func test_read_positionThatIsNone_explainsIt() async throws {
        for position in ["start", "1+", "1+2+3", "-4"] {
            let answer = try await makeSUT(makeServer()).read(plan.name, from: position)
            XCTAssertEqual(
                answer.text, "from must be a piece, or what an earlier answer gave to read on.", position
            )
        }
    }

    // MARK: - Private

    private func makeServer(_ files: [ProjectFile]? = nil) -> ProjectServerDouble {
        ProjectServerDouble([project], files: [project.id: files ?? [plan]])
    }

    private func makeSUT(
        _ server: ProjectServerDouble, awaited: [ProjectFileReference] = [], patience: Duration = .seconds(10)
    ) -> ProjectFileReader {
        ProjectFileReader(
            project: project.id, repository: server, awaited: awaited, patience: patience, pause: .zero
        )
    }

    private func passage(_ text: String, section: String? = nil, piece: Int = 1) -> ProjectSearchResults.Passage {
        .init(file: plan.id, name: plan.name, section: section, text: text, piece: piece)
    }

    private func size(_ answer: ProjectFileReader.Answer) -> Int {
        MCPDisplayText.wrappedToolResultForModel(answer.text).utf8.count
    }

    /// What an answer gives to read on.
    private func next(in head: String) throws -> String? {
        guard let start = head.range(of: "again with \""), let end = head.range(of: "\" as from") else { return nil }
        return String(head[start.upperBound..<end.lowerBound])
    }
}
