//
//  ProjectFilesViewModel.swift
//  openclient-llm
//
//  Created by Get-Sybers on 26/12/2026.
//  Copyright © 2026 Get-Sybers. AGPL-3.0, see LICENSE.
//

import Foundation

/// The files of one project, and those on their way into it.
@MainActor
@Observable
final class ProjectFilesViewModel {
    enum Phase: Equatable {
        case loading
        case loaded
        case failed(String)
    }

    private(set) var phase: Phase
    private(set) var isRefreshing = false
    /// What went wrong with something the user did.
    private(set) var errorMessage: String?
    let project: UUID
    let catalog: ProjectCatalog
    private let pause: Duration

    // MARK: - Init

    init(project: UUID, catalog: ProjectCatalog, pause: Duration = .seconds(3)) {
        self.project = project
        self.catalog = catalog
        self.pause = pause
        phase = catalog.files[project] == nil ? .loading : .loaded
    }

    // MARK: - Reading

    var files: [ProjectFile] { catalog.files[project] ?? [] }

    /// Those that the server does not have yet.
    var uploads: [ProjectUpload] { catalog.uploads.uploads(to: project).filter { $0.reference == nil } }

    /// Whether the server is still at work on one of the files.
    var isSettling: Bool { files.contains(where: \.isSettling) }

    /// Loads the list, and looks again until the server is done with every file.
    func watch() async {
        await load()
        while isSettling, !Task.isCancelled {
            try? await Task.sleep(for: pause)
            guard !Task.isCancelled else { return }
            await load()
        }
    }

    func refresh() async {
        guard !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false }
        await load(isAsked: true)
    }

    private func load(isAsked: Bool = false) async {
        do {
            try await catalog.loadFiles(of: project)
            phase = .loaded
        } catch {
            guard !Task.isCancelled, !(error is CancellationError) else { return }
            if phase != .loaded {
                phase = .failed(error.localizedDescription)
            } else if isAsked {
                errorMessage = error.localizedDescription
            }
        }
    }

    // MARK: - Changing

    func add(_ urls: [URL]) async {
        guard let maximum = catalog.limits?.fileBytes else { return }
        await add(urls.map { url in { try await StagedProjectFile.copy(of: url, maximum: maximum) } })
    }

    /// Takes dropped files, and says whether there were any.
    func add(dropped providers: [NSItemProvider]) -> Bool {
        guard let maximum = catalog.limits?.fileBytes else { return false }
        let sources = providers.compactMap { StagedProjectFile.dropped($0, maximum: maximum) }
        Task { await add(sources) }
        return !sources.isEmpty
    }

    private func add(_ sources: [StagedProjectFile.Source]) async {
        errorMessage = nil
        for source in sources {
            do {
                try catalog.upload(await source(), to: project)
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    func delete(_ file: ProjectFile) async {
        errorMessage = nil
        do {
            try await catalog.deleteFile(file.id, from: project)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func dismissError() {
        errorMessage = nil
    }
}
