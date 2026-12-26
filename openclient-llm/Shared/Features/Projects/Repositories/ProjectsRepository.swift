//
//  ProjectsRepository.swift
//  openclient-llm
//
//  Created by Get-Sybers on 26/12/2026.
//  Copyright © 2026 Get-Sybers. AGPL-3.0, see LICENSE.
//

import Foundation

nonisolated protocol ProjectsRepositoryProtocol: Sendable {
    func projects() async throws -> ProjectList
    func create(_ id: UUID, name: String, instructions: String) async throws -> Project
    func update(_ id: UUID, name: String?, instructions: String?) async throws -> Project
    func delete(_ id: UUID) async throws
    func files(in project: UUID) async throws -> [ProjectFile]
    /// Uploads a local file. The progress runs from 0 to 1.
    func upload(
        _ file: URL, name: String, to project: UUID, progress: @escaping @Sendable (Double) -> Void
    ) async throws -> ProjectFile
    func deleteFile(_ file: UUID, from project: UUID) async throws
    /// Downloads a file as it was uploaded, to a temporary file that is the caller's to remove.
    func content(of file: UUID, in project: UUID) async throws -> URL
    func text(of file: UUID, in project: UUID, from piece: Int) async throws -> ProjectFileText
    /// Searches the files of a project, or one of them by its name.
    func search(_ query: String, in project: UUID, file: String?) async throws -> ProjectSearchResults
}

nonisolated struct ProjectsRepository: ProjectsRepositoryProtocol {
    private let apiClient: APIClient

    init(apiClient: APIClient) {
        self.apiClient = apiClient
    }

    func projects() async throws -> ProjectList {
        do {
            return try await apiClient.projectJSON(.list)
        } catch ProjectError.invalidResponse {
            // Another program answers here, a web page for instance.
            throw ProjectError.unsupported
        }
    }

    func create(_ id: UUID, name: String, instructions: String) async throws -> Project {
        try await apiClient.projectJSON(.create(id, name: name, instructions: instructions))
    }

    func update(_ id: UUID, name: String?, instructions: String?) async throws -> Project {
        try await apiClient.projectJSON(.update(id, name: name, instructions: instructions))
    }

    func delete(_ id: UUID) async throws {
        _ = try await apiClient.projectRequest(.delete(id))
    }

    func files(in project: UUID) async throws -> [ProjectFile] {
        let list: ProjectFileList = try await apiClient.projectJSON(.files(in: project))
        return list.data
    }

    func upload(
        _ file: URL, name: String, to project: UUID, progress: @escaping @Sendable (Double) -> Void
    ) async throws -> ProjectFile {
        let answer = try await apiClient.projectUpload(
            .upload(name: name, to: project), file: file, progress: progress
        )
        return try APIClient.decodeProjectAnswer(answer)
    }

    func deleteFile(_ file: UUID, from project: UUID) async throws {
        _ = try await apiClient.projectRequest(.deleteFile(file, from: project))
    }

    func content(of file: UUID, in project: UUID) async throws -> URL {
        try await apiClient.projectDownload(.content(of: file, in: project))
    }

    func text(of file: UUID, in project: UUID, from piece: Int) async throws -> ProjectFileText {
        try await apiClient.projectJSON(.text(of: file, in: project, from: piece))
    }

    func search(_ query: String, in project: UUID, file: String?) async throws -> ProjectSearchResults {
        try await apiClient.projectJSON(.search(project, query: query, file: file))
    }
}
