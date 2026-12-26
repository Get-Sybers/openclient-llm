//
//  ProjectServerDouble.swift
//  openclient-llm-test
//
//  Created by Get-Sybers on 26/12/2026.
//  Copyright © 2026 Get-Sybers. AGPL-3.0, see LICENSE.
//

import Foundation
@testable import openclient_llm

/// A server that keeps projects, in memory. It answers at once unless a test holds it up or lets it fail.
///
/// An answer that is held up is late only: what was asked for is done by then, as with a slow connection.
actor ProjectServerDouble {
    enum Call: Equatable {
        case list
        case create(String)
        case update(String)
        case delete
        case files
        case upload(String)
        case deleteFile
        case content
        case text(Int)
        case search(String, String?)
    }

    static let limits = ProjectLimits(fileBytes: 1_000, instructions: 40)

    private(set) var calls: [Call] = []
    private(set) var list: [Project]
    private var files: [UUID: [ProjectFile]]
    private var failure: (any Error)?
    private var gate: TestAsyncGate?
    private var held = 0
    private var searches: [ProjectSearchResults] = []
    private var texts: [ProjectFileText] = []

    init(_ list: [Project] = [], files: [UUID: [ProjectFile]] = [:]) {
        self.list = list
        self.files = files
    }

    // MARK: - What a test decides

    /// All that follows fails, until this is called with nothing.
    func fail(with failure: (any Error)?) {
        self.failure = failure
    }

    /// The answers to the next requests wait at the gate. Those to later ones pass.
    func hold(_ count: Int = 1, at gate: TestAsyncGate) {
        self.gate = gate
        held = count
    }

    func untilCalled(_ count: Int) async {
        while calls.count < count { await Task.yield() }
    }

    /// Another device changes something.
    func set(_ list: [Project]) {
        self.list = list
    }

    func set(_ files: [ProjectFile], in project: UUID) {
        self.files[project] = files
    }

    /// The answers to the next searches. The last one stays.
    func answerSearches(with searches: [ProjectSearchResults]) {
        self.searches = searches
    }

    func answerTexts(with texts: [ProjectFileText]) {
        self.texts = texts
    }

    // MARK: - Private

    private func take(_ call: Call) throws {
        calls.append(call)
        if let failure { throw failure }
    }

    private func answer() async throws {
        if held > 0 {
            held -= 1
            await gate?.wait()
        }
        try Task.checkCancellation()
    }
}

// MARK: - The server

extension ProjectServerDouble: ProjectsRepositoryProtocol {
    func projects() async throws -> ProjectList {
        try take(.list)
        let known = ProjectList(data: list, limits: Self.limits)
        try await answer()
        return known
    }

    func create(_ id: UUID, name: String, instructions: String) async throws -> Project {
        try take(.create(name))
        let project = Project(
            id: id, name: name, instructions: instructions, created: .distantPast, updated: .distantPast, files: 0
        )
        list.append(project)
        try await answer()
        return project
    }

    func update(_ id: UUID, name: String?, instructions: String?) async throws -> Project {
        try take(.update(name ?? ""))
        guard let index = list.firstIndex(where: { $0.id == id }) else { throw ProjectError.notFound }
        if let name { list[index].name = name }
        if let instructions { list[index].instructions = instructions }
        let project = list[index]
        try await answer()
        return project
    }

    func delete(_ id: UUID) async throws {
        try take(.delete)
        guard list.contains(where: { $0.id == id }) else { throw ProjectError.notFound }
        list.removeAll { $0.id == id }
        files[id] = nil
        try await answer()
    }

    func files(in project: UUID) async throws -> [ProjectFile] {
        try take(.files)
        guard list.contains(where: { $0.id == project }) else { throw ProjectError.notFound }
        let known = files[project] ?? []
        try await answer()
        return known
    }

    func upload(
        _ file: URL, name: String, to project: UUID, progress: @escaping @Sendable (Double) -> Void
    ) async throws -> ProjectFile {
        let size = Int64(try Data(contentsOf: file).count)
        try take(.upload(name))
        progress(0.5)
        let stored = ProjectFile.fixture(name, size: size, state: .waiting)
        files[project, default: []].insert(stored, at: 0)
        try await answer()
        return stored
    }

    func deleteFile(_ file: UUID, from project: UUID) async throws {
        try take(.deleteFile)
        guard files[project]?.contains(where: { $0.id == file }) == true else { throw ProjectError.notFound }
        files[project]?.removeAll { $0.id == file }
        try await answer()
    }

    func content(of file: UUID, in project: UUID) async throws -> URL {
        try take(.content)
        try await answer()
        guard let name = files[project]?.first(where: { $0.id == file })?.name else { throw ProjectError.notFound }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try Data("The content of \(name)".utf8).write(to: url)
        return url
    }

    func text(of file: UUID, in project: UUID, from piece: Int) async throws -> ProjectFileText {
        try take(.text(piece))
        try await answer()
        guard let text = texts.last(where: { $0.from <= piece }) else { throw ProjectError.notFound }
        return text
    }

    func search(_ query: String, in project: UUID, file: String?) async throws -> ProjectSearchResults {
        try take(.search(query, file))
        try await answer()
        guard let answer = searches.first else { return ProjectSearchResults(results: [], beingRead: []) }
        if searches.count > 1 { searches.removeFirst() }
        return answer
    }
}

nonisolated extension Project {
    static func fixture(
        _ name: String = "Garden", id: UUID = UUID(), instructions: String = "", files: Int = 0
    ) -> Project {
        Project(
            id: id, name: name, instructions: instructions, created: .distantPast, updated: .distantPast, files: files
        )
    }
}

nonisolated extension ProjectFile {
    static func fixture(
        _ name: String = "Plan.pdf", id: UUID = UUID(), size: Int64 = 10, state: State = .ready,
        reason: String? = nil, vectorsDue: Int = 0
    ) -> ProjectFile {
        ProjectFile(
            id: id, name: name, size: size, uploaded: .distantPast, state: state, reason: reason,
            pieces: 3, vectors: 3 - vectorsDue, vectorsDue: vectorsDue
        )
    }
}
