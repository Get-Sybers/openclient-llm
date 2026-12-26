//
//  ChatProject.swift
//  openclient-llm
//
//  Created by Get-Sybers on 26/12/2026.
//  Copyright © 2026 Get-Sybers. AGPL-3.0, see LICENSE.
//

import Foundation

/// The project of one chat, and the files that go into it from the chat's composer.
///
/// A chat belongs to the project whose id its folder has, so moving it between folders moves it between projects.
@MainActor
@Observable
final class ChatProject {
    /// What went wrong with a file before it could be uploaded.
    private(set) var errorMessage: String?
    /// Called when the project, its files or its availability changed.
    @ObservationIgnored var onChange: () -> Void = {}
    /// Takes over a picture and its copy. It goes into the message, where the model can see it.
    @ObservationIgnored var onPicture: (StagedProjectFile) -> Void = { $0.remove() }
    /// The chat's id once it is saved. Only then it is in a folder.
    @ObservationIgnored var savedChat: () -> UUID? = { nil }

    private var folder: UUID?
    private var uploadIDs: [UUID] = []
    private var copying = 0
    @ObservationIgnored private var lookup: Task<Void, Never>?
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    let catalog: ProjectCatalog
    let preview: ProjectFilePreview

    // MARK: - Init

    init(catalog: ProjectCatalog, folder: UUID? = nil) {
        self.catalog = catalog
        self.folder = folder
        preview = ProjectFilePreview(catalog: catalog)
        observers = [
            NotificationCenter.default.addObserver(
                forName: .projectCatalogDidChange, object: catalog, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.catalogChanged() }
            },
            NotificationCenter.default.addObserver(
                forName: .conversationDidUpdate, object: nil, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.look() }
            }
        ]
    }

    isolated deinit {
        lookup?.cancel()
        observers.forEach(NotificationCenter.default.removeObserver)
    }

    // MARK: - Reading

    /// Nothing for a chat outside a project, and while the server does not offer projects.
    var current: Project? { catalog.project(folder) }

    var files: [ProjectFile]? { current.flatMap { catalog.files[$0.id] } }

    /// The files in the composer that are on their way or arrived.
    var uploads: [ProjectUpload] { uploadIDs.compactMap { catalog.uploads[$0] } }

    /// Whether the message has to wait for a file.
    var isAdding: Bool { copying > 0 || uploads.contains(where: \.isUnderway) }

    var hasNewFiles: Bool { uploads.contains { $0.reference != nil } }

    // MARK: - Following the chat

    /// Another chat is shown. Its project is found by its folder.
    func follow() {
        folder = nil
        clearComposer()
        look()
    }

    /// Looks up the folder of a saved chat. One that is not saved yet stays where it was begun.
    func look() {
        guard catalog.isAvailable, let chat = savedChat() else { return }
        lookup?.cancel()
        lookup = Task { [weak self, catalog] in
            do {
                let found = try await catalog.folder(of: chat)
                guard !Task.isCancelled, let self else { return }
                lookup = nil
                guard savedChat() == chat, folder != found else { return }
                folder = found
                onChange()
            } catch {
                LogManager.error("The folder of a chat could not be read")
            }
        }
    }

    /// Before a question is sent: waits until it is known which project the chat is in and which files that has now.
    func prepare() async {
        await lookup?.value
        guard let id = current?.id else { return }
        do {
            try await catalog.loadFiles(of: id)
        } catch {
            LogManager.error("The files of a project could not be listed")
        }
    }

    private func catalogChanged() {
        look()
        onChange()
    }

    // MARK: - Adding files

    @discardableResult
    func add(_ urls: [URL]) -> Task<Void, Never>? {
        guard let maximum = catalog.limits?.fileBytes else { return nil }
        return add(urls.map { url in { try await StagedProjectFile.copy(of: url, maximum: maximum) } })
    }

    /// Takes the files among what was dropped, and returns the rest.
    func add(dropped providers: [NSItemProvider]) -> [NSItemProvider] {
        guard let maximum = catalog.limits?.fileBytes else { return providers }
        var sources: [StagedProjectFile.Source] = []
        let others = providers.filter { provider in
            guard let source = StagedProjectFile.dropped(provider, maximum: maximum) else { return true }
            sources.append(source)
            return false
        }
        add(sources)
        return others
    }

    @discardableResult
    private func add(_ sources: [StagedProjectFile.Source]) -> Task<Void, Never>? {
        guard let project = current?.id, !sources.isEmpty else { return nil }
        errorMessage = nil
        copying += 1
        return Task {
            defer { copying -= 1 }
            for source in sources {
                do {
                    let file = try await source()
                    if current?.id != project {
                        file.remove()
                    } else if file.isPicture {
                        onPicture(file)
                    } else {
                        uploadIDs.append(try catalog.upload(file, to: project))
                    }
                } catch {
                    errorMessage = error.localizedDescription
                }
            }
        }
    }

    func remove(_ upload: UUID) {
        uploadIDs.removeAll { $0 == upload }
        // One that has arrived is a file of the project by now and stays there.
        catalog.uploads.remove(upload)
    }

    func dismissError() {
        errorMessage = nil
    }

    /// Hands the files that have arrived over to the message that is sent. Failed ones stay in the composer.
    func takeNewFiles() -> [ProjectFileReference]? {
        let arrived = uploads.filter { $0.reference != nil }
        arrived.forEach { remove($0.id) }
        let files = arrived.compactMap(\.reference)
        return files.isEmpty ? nil : files
    }

    private func clearComposer() {
        uploadIDs.forEach { id in
            if catalog.uploads[id]?.isUnderway != true { catalog.uploads.remove(id) }
        }
        uploadIDs = []
        errorMessage = nil
    }
}
