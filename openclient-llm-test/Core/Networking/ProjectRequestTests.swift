//
//  ProjectRequestTests.swift
//  openclient-llm-test
//
//  Created by Get-Sybers on 26/12/2026.
//  Copyright © 2026 Get-Sybers. AGPL-3.0, see LICENSE.
//

import XCTest
@testable import openclient_llm

final class ProjectRequestTests: XCTestCase {
    private let project = UUID()
    private let file = UUID()

    // MARK: - Address

    func test_url_withAndWithoutVersion_isTheSame() throws {
        for server in ["https://ai.example/v1", "https://ai.example/v1/", "https://ai.example"] {
            let url = try ProjectRequest.list.url(serverBaseURL: server)
            XCTAssertEqual(url.absoluteString, "https://ai.example/v1/projects", server)
        }
    }

    func test_url_serverBelowAPath_keepsThePath() throws {
        let url = try ProjectRequest.list.url(serverBaseURL: "https://ai.example/gateway/v1")
        XCTAssertEqual(url.absoluteString, "https://ai.example/gateway/v1/projects")
    }

    func test_url_ids_areInSmallLetters() throws {
        let url = try ProjectRequest.deleteFile(file, from: project).url(serverBaseURL: "https://ai.example")
        XCTAssertEqual(
            url.path, "/v1/projects/\(project.uuidString.lowercased())/files/\(file.uuidString.lowercased())"
        )
    }

    func test_url_nameWithSignsOfAQuery_arrivesAsItIs() throws {
        // Given
        let name = "Q&A 1+1=2; 50% größer?#ende.pdf"

        // When
        let url = try ProjectRequest.upload(name: name, to: project).url(serverBaseURL: "https://ai.example")

        // Then
        let query = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false)?.percentEncodedQuery)
        XCTAssertTrue(query.hasPrefix("name="))
        XCTAssertNil(query.dropFirst(5).rangeOfCharacter(from: CharacterSet(charactersIn: "&+=;# ?")))
        XCTAssertEqual(String(query.dropFirst(5)).removingPercentEncoding, name)
    }

    func test_url_noAddress_throws() {
        XCTAssertThrowsError(try ProjectRequest.list.url(serverBaseURL: ""))
    }

    // MARK: - Body

    func test_create_sendsTheIdOfTheApp() throws {
        let body = try XCTUnwrap(ProjectRequest.create(project, name: "Garden", instructions: "Be brief.").body)
        XCTAssertEqual(try JSONDecoder().decode([String: String].self, from: body), [
            "id": project.uuidString.lowercased(), "name": "Garden", "instructions": "Be brief."
        ])
    }

    func test_update_leavesOutWhatStays() throws {
        let body = try XCTUnwrap(ProjectRequest.update(project, name: "Beds", instructions: nil).body)
        XCTAssertEqual(try JSONDecoder().decode([String: String].self, from: body), ["name": "Beds"])
    }

    // MARK: - Answer

    func test_validate_anyFailure_tellsWhatItMeans() {
        let tooLarge = #"{"error":{"message":"the file is too large","type":"invalid","code":"too_large"}}"#
        let beingRead = #"{"error":{"code":"being_read"}}"#
        assert(.list, status: 404, means: .unsupported)
        assert(.list, status: 403, means: .unsupported)
        assert(.files(in: project), status: 404, means: .notFound)
        assert(.content(of: file, in: project), status: 409, body: beingRead, means: .beingRead)
        assert(.upload(name: "a", to: project), status: 413, body: tooLarge, means: .refused("the file is too large"))
    }

    func test_validate_failureOfAnotherProgram_keepsTheStatus() {
        // The proxy in front of the server answers in plain text.
        for (status, body) in [(502, "Bad Gateway"), (400, "nope")] {
            XCTAssertThrowsError(try validate(.files(in: project), status: status, body: body)) {
                guard case APIError.httpError(status)? = $0 as? APIError else { return XCTFail("\($0)") }
            }
        }
    }

    func test_validate_wrongKey_isUnauthorized() {
        XCTAssertThrowsError(try validate(.list, status: 401, body: "")) {
            guard case APIError.unauthorized? = $0 as? APIError else { return XCTFail("\($0)") }
        }
    }

    func test_refused_reasonOfTheServer_isWrittenAsASentence() {
        XCTAssertEqual(ProjectError.refused("it holds no text").errorDescription, "It holds no text.")
        XCTAssertEqual(ProjectError.refused("Try again!").errorDescription, "Try again!")
    }

    // MARK: - Private

    private func assert(
        _ request: ProjectRequest, status: Int, body: String = "", means expected: ProjectError, line: UInt = #line
    ) {
        XCTAssertThrowsError(try validate(request, status: status, body: body), line: line) {
            XCTAssertEqual($0 as? ProjectError, expected, line: line)
        }
    }

    private func validate(_ request: ProjectRequest, status: Int, body: String) throws {
        let url = try request.url(serverBaseURL: "https://ai.example")
        let response = try XCTUnwrap(
            HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)
        )
        try request.validate(response, data: Data(body.utf8))
    }
}
