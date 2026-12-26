//
//  ProjectRequest.swift
//  openclient-llm
//
//  Created by Get-Sybers on 26/12/2026.
//  Copyright © 2026 Get-Sybers. AGPL-3.0, see LICENSE.
//

import Foundation

/// One request to the projects API: the `projects` collection of the configured server and what is below it.
nonisolated struct ProjectRequest: Sendable {
    let method: HTTPMethod
    private(set) var path: [String] = []
    private(set) var query: (name: String, value: String)?
    private(set) var body: Data?
    private(set) var contentType = "application/json"
    private(set) var timeout: TimeInterval = 30

    // MARK: - Projects

    static let list = ProjectRequest(method: .get)

    static func create(_ id: UUID, name: String, instructions: String) throws -> Self {
        let change = Change(id: id.pathComponent, name: name, instructions: instructions)
        return Self(method: .post, body: try JSONEncoder().encode(change))
    }

    static func update(_ id: UUID, name: String?, instructions: String?) throws -> Self {
        let change = Change(name: name, instructions: instructions)
        return Self(method: .patch, path: [id.pathComponent], body: try JSONEncoder().encode(change))
    }

    static func delete(_ id: UUID) -> Self {
        Self(method: .delete, path: [id.pathComponent])
    }

    static func search(_ project: UUID, query: String, file: String?) throws -> Self {
        let search = Search(query: query, file: file)
        return Self(
            method: .post, path: [project.pathComponent, "search"], body: try JSONEncoder().encode(search), timeout: 60
        )
    }

    // MARK: - Files

    static func files(in project: UUID) -> Self {
        Self(method: .get, path: [project.pathComponent, "files"])
    }

    static func upload(name: String, to project: UUID) -> Self {
        // The body is the file as it is. The server answers once it has stored all of it.
        Self(
            method: .post, path: [project.pathComponent, "files"], query: ("name", name),
            contentType: "application/octet-stream", timeout: 120
        )
    }

    static func deleteFile(_ file: UUID, from project: UUID) -> Self {
        Self(method: .delete, path: [project.pathComponent, "files", file.pathComponent])
    }

    static func content(of file: UUID, in project: UUID) -> Self {
        Self(method: .get, path: [project.pathComponent, "files", file.pathComponent, "content"], timeout: 120)
    }

    static func text(of file: UUID, in project: UUID, from piece: Int) -> Self {
        Self(
            method: .get, path: [project.pathComponent, "files", file.pathComponent, "text"],
            query: ("from", String(piece)), timeout: 60
        )
    }

    // MARK: - Address and answer

    /// The projects are at `/v1/projects`, whether or not the configured address names the version.
    func url(serverBaseURL: String) throws -> URL {
        guard var url = URL(string: serverBaseURL), url.host?.isEmpty == false else { throw APIError.invalidURL }
        if url.lastPathComponent != "v1" { url = url.appending(component: "v1") }
        url = (["projects"] + path).reduce(url) { $0.appending(component: $1) }
        guard let query else { return url }
        // A file may have any name. `+`, `;` and `&` mean something else in a query unless they are encoded.
        guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let value = query.value.addingPercentEncoding(withAllowedCharacters: Self.unreserved) else {
            throw APIError.invalidURL
        }
        components.percentEncodedQuery = "\(query.name)=\(value)"
        guard let result = components.url else { throw APIError.invalidURL }
        return result
    }

    func validate(_ response: URLResponse, data: Data) throws {
        guard let http = response as? HTTPURLResponse else { throw ProjectError.invalidResponse }
        let status = http.statusCode
        guard !(200...299).contains(status) else { return }
        LogManager.error("HTTP \(status) \(method.rawValue) /projects (\(data.count) bytes)")
        let answer = try? JSONDecoder().decode(Failure.self, from: data.prefix(16_384)).error
        switch status {
        case 401: throw APIError.unauthorized
        case 429: throw APIError.rateLimited
        case 403, 405, 501: throw ProjectError.unsupported
        case 404: throw path.isEmpty ? ProjectError.unsupported : .notFound
        case 409 where answer?.code == "being_read": throw ProjectError.beingRead
        case 400...499:
            guard let message = answer?.message, !message.isEmpty else { fallthrough }
            throw ProjectError.refused(message)
        default: throw APIError.httpError(statusCode: status)
        }
    }

    private static let unreserved = CharacterSet(
        charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~"
    )
}

nonisolated enum ProjectError: LocalizedError, Sendable, Equatable {
    /// The server keeps no projects, or none for this key.
    case unsupported
    /// The project or the file is gone. It may have been deleted on another device.
    case notFound
    case beingRead
    /// What the server says about a request that it declines.
    case refused(String)
    case tooLarge(maximum: Int64)
    case emptyFile
    case isFolder
    case unreadableFile
    case invalidResponse

    var errorDescription: String? {
        switch self {
        case .unsupported:
            String(localized: "This server does not keep projects.")
        case .notFound:
            String(localized: "It is not there anymore. It may have been deleted on another device.")
        case .beingRead:
            String(localized: "The file is still being read. Try again in a moment.")
        case .refused(let message):
            Self.sentence(message)
        case .tooLarge(let maximum):
            String(localized: "The file is larger than \(maximum.formatted(.byteCount(style: .binary))).")
        case .emptyFile:
            String(localized: "The file is empty.")
        case .isFolder:
            String(localized: "A folder cannot be added, only the files in it.")
        case .unreadableFile:
            String(localized: "The file could not be read.")
        case .invalidResponse:
            String(localized: "The server returned an invalid response.")
        }
    }

    /// The server writes its reasons in small letters and without a full stop, to be quoted.
    static func sentence(_ message: String) -> String {
        let text = message.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let first = text.first else { return text }
        let closing = text.last.map { ".!?".contains($0) } == true ? "" : "."
        return first.uppercased() + text.dropFirst() + closing
    }
}

// MARK: - Private

private nonisolated extension ProjectRequest {
    struct Change: Encodable {
        var id: String?
        var name: String?
        var instructions: String?
    }

    struct Search: Encodable {
        let query: String
        var file: String?
    }

    struct Failure: Decodable {
        let error: FailureDetail
    }

    struct FailureDetail: Decodable {
        let message: String?
        let code: String?
    }
}

private nonisolated extension UUID {
    /// The server writes ids in small letters, and takes them only so.
    var pathComponent: String { uuidString.lowercased() }
}
