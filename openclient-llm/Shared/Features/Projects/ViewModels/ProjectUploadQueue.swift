//
//  ProjectUploadQueue.swift
//  openclient-llm
//
//  Created by Get-Sybers on 26/12/2026.
//  Copyright © 2026 Get-Sybers. AGPL-3.0, see LICENSE.
//

import Foundation

/// Sends files to their projects, a few at a time. An upload goes on when the screen that started it is left.
@MainActor
@Observable
final class ProjectUploadQueue {
    private(set) var uploads: [ProjectUpload] = []
    /// Called with each file that the server has taken, and with its project.
    @ObservationIgnored var onArrival: (ProjectFile, UUID) -> Void = { _, _ in }
    @ObservationIgnored private var tasks: [UUID: Task<Void, Never>] = [:]
    @ObservationIgnored private var repositories: [UUID: any ProjectsRepositoryProtocol] = [:]
    // The server takes four files at once, from all devices together.
    private static let parallel = 2

    // MARK: - Init

    /// The queue starts empty. Only a preview gives it uploads, and those stand still.
    init(_ uploads: [ProjectUpload] = []) {
        self.uploads = uploads
    }

    // MARK: - Reading

    subscript(id: UUID) -> ProjectUpload? {
        uploads.first { $0.id == id }
    }

    func uploads(to project: UUID) -> [ProjectUpload] {
        uploads.filter { $0.projectID == project }
    }

    // MARK: - Changing

    @discardableResult
    func add(
        _ source: StagedProjectFile, to project: UUID, through repository: any ProjectsRepositoryProtocol
    ) -> UUID {
        let upload = ProjectUpload(id: UUID(), projectID: project, source: source)
        uploads.append(upload)
        repositories[upload.id] = repository
        startNext()
        return upload.id
    }

    func retry(_ id: UUID) {
        guard case .failed = self[id]?.state else { return }
        set(.waiting, for: id)
        startNext()
    }

    /// Takes an upload out of the list. One that is underway is called off.
    func remove(_ id: UUID) {
        tasks.removeValue(forKey: id)?.cancel()
        repositories[id] = nil
        self[id]?.source.remove()
        uploads.removeAll { $0.id == id }
        startNext()
    }

    func removeAll(in project: UUID? = nil) {
        for upload in uploads where project == nil || upload.projectID == project {
            remove(upload.id)
        }
    }
}

// MARK: - Private

private extension ProjectUploadQueue {
    func startNext() {
        while tasks.count < Self.parallel, let next = uploads.first(where: { $0.state == .waiting }),
              let repository = repositories[next.id] {
            set(.sending(0), for: next.id)
            tasks[next.id] = Task { await send(next, through: repository) }
        }
    }

    func send(_ upload: ProjectUpload, through repository: any ProjectsRepositoryProtocol) async {
        let outcome: ProjectUpload.State
        do {
            let file = try await repository.upload(
                upload.source.url, name: upload.name, to: upload.projectID
            ) { [weak self] progress in
                Task { @MainActor in self?.advance(upload.id, to: progress) }
            }
            upload.source.remove()
            outcome = .done(file)
        } catch {
            outcome = .failed(error.localizedDescription)
        }
        guard !Task.isCancelled else { return }
        set(outcome, for: upload.id)
        tasks[upload.id] = nil
        if case .done(let file) = outcome { onArrival(file, upload.projectID) }
        startNext()
    }

    func advance(_ id: UUID, to progress: Double) {
        guard case .sending(let known) = self[id]?.state, progress > known else { return }
        set(.sending(progress), for: id)
    }

    func set(_ state: ProjectUpload.State, for id: UUID) {
        guard let index = uploads.firstIndex(where: { $0.id == id }) else { return }
        uploads[index].state = state
    }
}
