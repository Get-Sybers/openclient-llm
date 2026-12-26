//
//  APIClient+Projects.swift
//  openclient-llm
//
//  Created by Get-Sybers on 26/12/2026.
//  Copyright © 2026 Get-Sybers. AGPL-3.0, see LICENSE.
//

import Foundation

extension APIClient {
    /// Sends a request to the projects API and returns the body of its answer.
    func projectRequest(_ request: ProjectRequest) async throws -> Data {
        let prepared = try projectURLRequest(request)
        let (data, response) = try await projectTransfer {
            try await session.data(for: prepared, delegate: ProjectTransferDelegate())
        }
        try request.validate(response, data: data)
        return data
    }

    /// Sends a file as the body of a request. The progress runs from 0 to 1 and is reported off the main actor.
    func projectUpload(
        _ request: ProjectRequest, file: URL, progress: @escaping @Sendable (Double) -> Void
    ) async throws -> Data {
        let prepared = try projectURLRequest(request)
        let (data, response) = try await projectTransfer {
            try await session.upload(
                for: prepared, fromFile: file, delegate: ProjectTransferDelegate(progress: progress)
            )
        }
        try request.validate(response, data: data)
        return data
    }

    /// Downloads the body of an answer to a temporary file, which is the caller's to remove.
    func projectDownload(_ request: ProjectRequest) async throws -> URL {
        let prepared = try projectURLRequest(request)
        let (file, response) = try await projectTransfer {
            try await session.download(for: prepared, delegate: ProjectTransferDelegate())
        }
        do {
            try request.validate(response, data: (try? Data(contentsOf: file, options: .mappedIfSafe)) ?? Data())
        } catch {
            try? FileManager.default.removeItem(at: file)
            throw error
        }
        return file
    }

    nonisolated func projectJSON<T: Decodable & Sendable>(_ request: ProjectRequest) async throws -> T {
        try Self.decodeProjectAnswer(await projectRequest(request))
    }

    nonisolated static func decodeProjectAnswer<T: Decodable>(_ data: Data) throws -> T {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        decoder.dateDecodingStrategy = .iso8601
        do {
            return try decoder.decode(T.self, from: data)
        } catch {
            LogManager.error("Decoding failed for /projects")
            throw ProjectError.invalidResponse
        }
    }
}

// MARK: - Private

private extension APIClient {
    func projectURLRequest(_ request: ProjectRequest) throws -> URLRequest {
        try Task.checkCancellation()
        var prepared = try buildRequest(
            endpoint: "projects", method: request.method, body: nil,
            timeoutInterval: request.timeout, includeChatID: false
        ).request
        prepared.url = try request.url(serverBaseURL: serverBaseURLProvider())
        prepared.cachePolicy = .reloadIgnoringLocalCacheData
        if request.method != .get {
            prepared.setValue(request.contentType, forHTTPHeaderField: "Content-Type")
        }
        prepared.httpBody = request.body
        LogManager.network("→ \(request.method.rawValue) /projects")
        return prepared
    }

    func projectTransfer<T: Sendable>(_ transfer: () async throws -> T) async throws -> T {
        do {
            return try await transfer()
        } catch {
            try Task.checkCancellation()
            guard let error = error as? URLError else { throw error }
            if error.code == .cancelled { throw CancellationError() }
            throw mapURLError(error)
        }
    }
}

private nonisolated final class ProjectTransferDelegate: NSObject, URLSessionTaskDelegate, Sendable {
    private let progress: @Sendable (Double) -> Void

    init(progress: @escaping @Sendable (Double) -> Void = { _ in }) {
        self.progress = progress
    }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        // Neither a file nor the key follows a redirect to another server.
        let staysHere = ServerRequestRedirectDelegate.hasSameOrigin(task.originalRequest?.url, request.url)
        completionHandler(staysHere ? request : nil)
    }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        didSendBodyData bytesSent: Int64,
        totalBytesSent: Int64,
        totalBytesExpectedToSend: Int64
    ) {
        guard totalBytesExpectedToSend > 0 else { return }
        progress(min(1, Double(totalBytesSent) / Double(totalBytesExpectedToSend)))
    }
}
