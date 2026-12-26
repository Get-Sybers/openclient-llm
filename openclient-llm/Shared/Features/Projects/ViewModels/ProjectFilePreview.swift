//
//  ProjectFilePreview.swift
//  openclient-llm
//
//  Created by Get-Sybers on 26/12/2026.
//  Copyright © 2026 Get-Sybers. AGPL-3.0, see LICENSE.
//

import Foundation

/// Fetches a file of a project to look at it, and removes it when the preview is closed.
@MainActor
@Observable
final class ProjectFilePreview {
    /// The file that is shown.
    private(set) var url: URL?
    /// The file that is on its way.
    private(set) var loading: UUID?
    private(set) var errorMessage: String?
    private let catalog: ProjectCatalog
    @ObservationIgnored private var task: Task<Void, Never>?

    // MARK: - Init

    init(catalog: ProjectCatalog) {
        self.catalog = catalog
    }

    isolated deinit {
        task?.cancel()
        Self.remove(url)
    }

    // MARK: - Opening and closing

    @discardableResult
    func open(_ file: UUID, name: String, in project: UUID) -> Task<Void, Never> {
        close()
        loading = file
        let task = Task { [weak self, catalog] in
            do {
                let download = try await catalog.repository().content(of: file, in: project)
                let named = try Self.rename(download, to: name)
                guard !Task.isCancelled, let self else { return Self.remove(named) }
                loading = nil
                url = named
            } catch {
                guard !Task.isCancelled, let self else { return }
                loading = nil
                errorMessage = error.localizedDescription
            }
        }
        self.task = task
        return task
    }

    func close() {
        task?.cancel()
        task = nil
        loading = nil
        errorMessage = nil
        Self.remove(url)
        url = nil
    }
}

// MARK: - Private

private extension ProjectFilePreview {
    /// The preview goes by the ending of the name. The name is what another device sent, so it must not be a path.
    static func rename(_ download: URL, to name: String) throws -> URL {
        do {
            let directory = URL.temporaryDirectory.appending(components: "ProjectPreviews", UUID().uuidString)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let plain = String(name.map { "/\\:\0".contains($0) ? "-" : $0 }.suffix(120))
            let target = directory.appending(component: plain.allSatisfy { $0 == "." } ? "file" : plain)
            try FileManager.default.moveItem(at: download, to: target)
            return target
        } catch {
            try? FileManager.default.removeItem(at: download)
            throw ProjectError.unreadableFile
        }
    }

    static func remove(_ url: URL?) {
        guard let url else { return }
        try? FileManager.default.removeItem(at: url.deletingLastPathComponent())
    }
}
