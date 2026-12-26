//
//  ProjectsRepositoryTests.swift
//  openclient-llm-test
//
//  Created by Get-Sybers on 26/12/2026.
//  Copyright © 2026 Get-Sybers. AGPL-3.0, see LICENSE.
//

import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import openclient_llm

@MainActor
final class ProjectsRepositoryTests: XCTestCase {
    private let project = UUID()
    private let file = UUID()

    func test_projects_answerOfTheServer_isRead() async throws {
        let list = try await makeSUT().projects()
        let first = try XCTUnwrap(list.data.first)
        XCTAssertEqual(first.name, "Garden")
        XCTAssertEqual(first.instructions, "Be brief.")
        XCTAssertEqual(first.files, 2)
        XCTAssertEqual(first.created, Date(timeIntervalSince1970: 1_798_243_200))
        XCTAssertEqual(list.limits, ProjectLimits(fileBytes: 33_554_432, instructions: 16_000))
    }

    func test_projects_webPageInstead_meansThatTheServerKeepsNone() async {
        do {
            _ = try await makeSUT(server: "https://web-page.invalid").projects()
            XCTFail("Read a web page as projects")
        } catch {
            XCTAssertEqual(error as? ProjectError, .unsupported)
        }
    }

    func test_files_statesAndMissingFields_areRead() async throws {
        let files = try await makeSUT().files(in: project)
        XCTAssertEqual(files.map(\.state), [.ready, .refused, .reading])
        XCTAssertEqual(files.map(\.vectorsDue), [4, 0, 0])
        XCTAssertEqual(files.map(\.reason), [nil, "it holds no text", nil])
        XCTAssertEqual(files.map(\.nearCopyOf), ["Plan 2025.pdf", nil, nil])
        XCTAssertEqual(files.map(\.isSettling), [true, false, true])
    }

    func test_upload_sendsNameTypeAndKey() async throws {
        // Given
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try Data("Beds".utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }

        // When
        let stored = try await makeSUT().upload(url, name: "Pläne & mehr.pdf", to: project) { _ in }

        // Then
        XCTAssertEqual(stored.name, "Pläne & mehr.pdf")
        XCTAssertEqual(stored.reason, "application/octet-stream Bearer test-key")
    }

    func test_content_isATemporaryFileOfTheCaller() async throws {
        let url = try await makeSUT().content(of: file, in: project)
        defer { try? FileManager.default.removeItem(at: url) }
        XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), "content of \(file.uuidString.lowercased())")
    }

    func test_text_asksFromAPiece() async throws {
        let text = try await makeSUT().text(of: file, in: project, from: 7)
        XCTAssertEqual(text, ProjectFileText(name: "Plan.pdf", pieces: 9, from: 7, next: 9, text: "from=7"))
    }

    func test_search_sendsQueryAndFile() async throws {
        let found = try await makeSUT().search("when to sow", in: project, file: "Plan.pdf")
        XCTAssertEqual(found.results.map(\.text), ["when to sow in Plan.pdf"])
        XCTAssertEqual(found.beingRead, ["New.pdf"])
    }

    func test_update_refusal_isWhatTheServerSays() async {
        do {
            _ = try await makeSUT().update(project, name: "", instructions: nil)
            XCTFail("Accepted an empty name")
        } catch {
            XCTAssertEqual(error as? ProjectError, .refused("a project needs a name"))
        }
    }

    // MARK: - Private

    private func makeSUT(server: String = "https://ai.invalid/v1") -> ProjectsRepository {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [ProjectsURLProtocol.self]
        let session = URLSession(configuration: configuration)
        addTeardownBlock { session.invalidateAndCancel() }
        return ProjectsRepository(apiClient: APIClient(session: session, serverBaseURL: server, apiKey: "test-key"))
    }
}

/// Answers as the server does. What it answers depends on the request alone, so tests share no state.
private final class ProjectsURLProtocol: URLProtocol {
    override static func canInit(with request: URLRequest) -> Bool { true }

    override static func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url else { return }
        let (status, answer) = answer(to: url)
        guard let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil) else {
            return
        }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(answer.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}

    // MARK: - Private

    private func answer(to url: URL) -> (Int, String) {
        if url.host == "web-page.invalid" { return (200, "<!DOCTYPE html><html></html>") }
        let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first?.value ?? ""
        let path = url.path.split(separator: "/").dropFirst(2).map(String.init)
        switch (request.httpMethod, path.count, path.last) {
        case ("GET", 0, _):
            return (200, #"""
            {"object":"list","data":[{"id":"0b4e7c1e-6a54-4d0e-9f0e-2f6f0f5a7f11","object":"project","name":"Garden",
            "instructions":"Be brief.","created":"2026-12-26T00:00:00Z","updated":"2026-12-26T00:00:00Z","files":2}],
            "limits":{"file_bytes":33554432,"instructions":16000}}
            """#)
        case ("PATCH", _, _):
            return (400, #"{"error":{"message":"a project needs a name","type":"invalid_request","code":"name"}}"#)
        case ("POST", _, "files"):
            let sent = [request.value(forHTTPHeaderField: "Content-Type"),
                        request.value(forHTTPHeaderField: "Authorization")].compactMap { $0 }.joined(separator: " ")
            return (201, file(named: query, #""state":"waiting","reason":"\#(sent)""#))
        case ("GET", _, "files"):
            return (200, #"{"object":"list","data":[\#(files.joined(separator: ","))]}"#)
        case ("GET", _, "content"):
            return (200, "content of \(path.dropLast().last ?? "")")
        case ("GET", _, "text"):
            return (200, #"{"name":"Plan.pdf","pieces":9,"from":\#(query),"next":9,"text":"from=\#(query)"}"#)
        case ("POST", _, "search"):
            let sent = (try? JSONDecoder().decode([String: String].self, from: body)) ?? [:]
            let text = "\(sent["query"] ?? "") in \(sent["file"] ?? "")"
            return (200, #"""
            {"id":"\#(path[0])","results":[{"number":1,"file":"\#(path[0])","name":"Plan.pdf","text":"\#(text)",
            "piece":3}],"being_read":["New.pdf"]}
            """#)
        default:
            return (500, "")
        }
    }

    private var files: [String] {
        [
            file(named: "Plan.pdf", #""state":"ready","vectors_due":4,"near_copy_of":"Plan 2025.pdf""#),
            file(named: "Scan.pdf", #""state":"refused","reason":"it holds no text""#),
            file(named: "Later.pdf", #""state":"a state of a later server""#)
        ]
    }

    private func file(named name: String, _ rest: String) -> String {
        let due = rest.contains("vectors_due") ? "" : #""vectors_due":0,"#
        return #"""
        {"id":"0b4e7c1e-6a54-4d0e-9f0e-2f6f0f5a7f11","object":"project.file","name":"\#(name)","size":5,
        "uploaded":"2026-12-26T00:00:00Z","pieces":6,"vectors":2,\#(due)\#(rest)}
        """#
    }

    private var body: Data {
        if let body = request.httpBody { return body }
        guard let stream = request.httpBodyStream else { return Data() }
        stream.open()
        defer { stream.close() }
        var body = Data()
        var buffer = [UInt8](repeating: 0, count: 4_096)
        while case let count = stream.read(&buffer, maxLength: buffer.count), count > 0 {
            body.append(contentsOf: buffer.prefix(count))
        }
        return body
    }
}
