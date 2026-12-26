//
//  ProjectCatalog.swift
//  openclient-llm
//
//  Created by Get-Sybers on 26/12/2026.
//  Copyright © 2026 Get-Sybers. AGPL-3.0, see LICENSE.
//

import Foundation

extension Notification.Name {
    nonisolated static let projectCatalogDidChange = Notification.Name("openclient.projectCatalogDidChange")
}

/// The projects of the configured server, for every screen of the app.
///
/// A server that keeps none leaves the catalog unavailable, and the app then shows no sign of projects.
@MainActor
@Observable
final class ProjectCatalog {
    static let shared = ProjectCatalog(
        settings: SettingsManager(), folders: ConversationFolderRepository(), store: ProjectListStore()
    )

    private(set) var projects: [Project] = []
    /// What the server takes. Known as soon as a server that keeps projects has answered once.
    private(set) var limits: ProjectLimits?
    private(set) var isLoading = false
    private(set) var errorMessage: String?
    /// The files of the projects that were looked into, newest first.
    private(set) var files: [UUID: [ProjectFile]] = [:]
    let uploads: ProjectUploadQueue

    @ObservationIgnored private(set) var loading: Task<Void, Never>?
    @ObservationIgnored private var scope = ""
    @ObservationIgnored private var hasAnswered = false
    // Tells a list that was asked for before a change from one that includes it.
    @ObservationIgnored private var revision = 0
    @ObservationIgnored private var serverObserver: NSObjectProtocol?
    // Models that answered a request with tools by refusing it.
    @ObservationIgnored private var modelsWithoutTools: Set<String> = []
    private let settings: SettingsManager?
    private let folders: (any ConversationFolderRepositoryProtocol)?
    private let store: ProjectListStore?
    private let injectedRepository: (any ProjectsRepositoryProtocol)?

    // MARK: - Init

    // Views inject the shared instance. Previews and isolated ViewModels never contact a live server by default.
    init(
        settings: SettingsManager? = nil,
        repository: (any ProjectsRepositoryProtocol)? = nil,
        folders: (any ConversationFolderRepositoryProtocol)? = nil,
        store: ProjectListStore? = nil,
        uploads: ProjectUploadQueue? = nil
    ) {
        self.settings = settings
        injectedRepository = repository
        self.folders = folders
        self.store = store
        self.uploads = uploads ?? ProjectUploadQueue()
        self.uploads.onArrival = { [weak self] file, project in self?.add(file, to: project) }
        guard settings != nil else { return }
        serverObserver = NotificationCenter.default.addObserver(
            forName: .serverConfigurationDidChange, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.followServer() }
        }
        followServer()
    }

    /// A list that is there already and belongs to no server, for previews.
    convenience init(_ projects: [Project], files: [UUID: [ProjectFile]], uploads: [ProjectUpload] = []) {
        self.init(uploads: ProjectUploadQueue(uploads))
        self.projects = projects
        self.files = files
        limits = ProjectLimits(fileBytes: 32 << 20, instructions: 16_000)
    }

    isolated deinit {
        loading?.cancel()
        if let serverObserver { NotificationCenter.default.removeObserver(serverObserver) }
    }

    // MARK: - Reading

    var isAvailable: Bool { limits != nil }

    func project(_ id: UUID?) -> Project? {
        guard let id else { return nil }
        return projects.first { $0.id == id }
    }

    /// The folders that are folders only. Those of projects are shown as projects.
    func plain(_ folders: [ConversationFolder]) -> [ConversationFolder] {
        folders.filter { project($0.id) == nil }
    }

    /// The folder that a saved chat is in. It is the one with the project's id when the chat belongs to a project.
    func folder(of chat: UUID) async throws -> UUID? {
        try await folders?.load().folderID(for: chat)
    }

    func takesNoTools(_ model: String) -> Bool { modelsWithoutTools.contains(model) }

    func rememberTakesNoTools(_ model: String) { modelsWithoutTools.insert(model) }

    /// Loads the list, unless the server has answered since the app started.
    func loadIfNeeded() {
        followServer()
        if !hasAnswered { refresh() }
    }

    func refresh() {
        followServer()
        guard !scope.isEmpty, loading == nil else { return }
        isLoading = true
        errorMessage = nil
        loading = Task { [weak self, scope] in await self?.load(scope) }
    }

    /// The way to the server that the list came from. Ids of its projects are never sent to another one.
    func repository() throws -> any ProjectsRepositoryProtocol {
        guard let settings, !scope.isEmpty, scope == settings.getMCPAuthorizationScope() else {
            throw ProjectError.unsupported
        }
        return injectedRepository ?? ProjectsRepository(apiClient: APIClient(
            serverBaseURL: settings.getServerBaseURL(), apiKey: settings.getAPIKey(),
            customHeaders: settings.getCustomHeaders()
        ))
    }

    // MARK: - Changing

    @discardableResult
    func create(name: String, instructions: String) async throws -> Project {
        let project = try await change { try await $0.create(UUID(), name: name, instructions: instructions) }
        // A list that was loaded meanwhile may have it already.
        projects = projects.filter { $0.id != project.id } + [project]
        await publish()
        return project
    }

    @discardableResult
    func update(_ id: UUID, name: String, instructions: String) async throws -> Project {
        let project = try await change { try await $0.update(id, name: name, instructions: instructions) }
        projects = projects.map { $0.id == id ? project : $0 }
        await publish()
        return project
    }

    /// Deletes the project with its files. The chats stay, in a folder that is an ordinary one from then on.
    func delete(_ id: UUID) async throws {
        do {
            try await change { try await $0.delete(id) }
        } catch ProjectError.notFound {
            // Another device was faster.
            revision += 1
        }
        uploads.removeAll(in: id)
        files[id] = nil
        projects.removeAll { $0.id == id }
        await publish()
    }
}

// MARK: - Files

extension ProjectCatalog {
    @discardableResult
    func loadFiles(of project: UUID) async throws -> [ProjectFile] {
        let asked = scope
        do {
            let list = try await repository().files(in: project)
            guard scope == asked else { throw CancellationError() }
            setFiles(list, of: project)
            return list
        } catch ProjectError.notFound {
            // It was deleted on another device.
            refresh()
            throw ProjectError.notFound
        }
    }

    /// Sends a copied file to a project. That goes on when the screen that began it is left.
    @discardableResult
    func upload(_ file: StagedProjectFile, to project: UUID) throws -> UUID {
        do {
            return uploads.add(file, to: project, through: try repository())
        } catch {
            file.remove()
            throw error
        }
    }

    func deleteFile(_ file: UUID, from project: UUID) async throws {
        let asked = scope
        do {
            try await repository().deleteFile(file, from: project)
        } catch ProjectError.notFound {
            // It is gone already.
        }
        guard scope == asked, let known = files[project] else { return }
        setFiles(known.filter { $0.id != file }, of: project)
    }

    private func add(_ file: ProjectFile, to project: UUID) {
        let others = files[project]?.filter { $0.id != file.id }
        if let others {
            setFiles([file] + others, of: project)
        } else if let count = self.project(project)?.files {
            // The list is not known. The next look at the files counts them.
            setCount(count + 1, of: project)
        }
    }

    private func setFiles(_ list: [ProjectFile], of project: UUID) {
        guard self.project(project) != nil else { return }
        let isNew = files[project] != list
        files[project] = list
        setCount(list.count, of: project)
        if isNew { notify() }
    }

    private func setCount(_ count: Int, of id: UUID) {
        guard let index = projects.firstIndex(where: { $0.id == id }), projects[index].files != count else { return }
        projects[index].files = count
        save()
        notify()
    }
}

// MARK: - Private

private extension ProjectCatalog {
    /// Drops the list of a server that is no longer the configured one, and takes up what is known of the new one.
    func followServer() {
        guard let settings else { return }
        let current = settings.hasValidServerConfiguration() ? settings.getMCPAuthorizationScope() : ""
        guard current != scope else { return }
        loading?.cancel()
        finishLoading()
        uploads.removeAll()
        files = [:]
        modelsWithoutTools = []
        scope = current
        hasAnswered = false
        errorMessage = nil
        let known = current.isEmpty ? nil : store?.load(scope: current)
        if known == nil { store?.remove() }
        show(known)
    }

    func finishLoading() {
        loading = nil
        isLoading = false
        revision += 1
    }

    func load(_ asked: String) async {
        let revision = revision
        var failure: (any Error)?
        var list: ProjectList?
        do {
            list = try await repository().projects()
        } catch {
            failure = error
        }
        guard !Task.isCancelled, scope == asked else { return }
        guard self.revision == revision else {
            // Something was changed meanwhile. The list may or may not have it.
            loading = nil
            return refresh()
        }
        finishLoading()
        if let list {
            hasAnswered = true
            show(list)
            save()
            await placeFolders()
        } else if case ProjectError.unsupported? = failure as? ProjectError {
            hasAnswered = true
            store?.remove()
            show(nil)
        } else {
            errorMessage = String(localized: "The projects could not be loaded. Try again.")
        }
    }

    func show(_ list: ProjectList?) {
        let sorted = Self.sorted(list?.data ?? [])
        guard projects != sorted || limits != list?.limits else { return }
        projects = sorted
        limits = list?.limits
        notify()
    }

    func change<T>(_ request: (any ProjectsRepositoryProtocol) async throws -> T) async throws -> T {
        let asked = scope
        let result = try await request(repository())
        guard scope == asked else { throw CancellationError() }
        revision += 1
        return result
    }

    func publish() async {
        projects = Self.sorted(projects)
        save()
        notify()
        await placeFolders()
    }

    func save() {
        guard let limits, !scope.isEmpty else { return }
        store?.save(ProjectList(data: projects, limits: limits), scope: scope)
    }

    func notify() {
        NotificationCenter.default.post(name: .projectCatalogDidChange, object: self)
    }

    /// The chats of a project are in the folder with its id. It is made where it is missing, and named as the project.
    func placeFolders() async {
        guard let folders else { return }
        do {
            let known = try await folders.load().folders
            let names = Dictionary(known.map { ($0.id, $0.name) }) { first, _ in first }
            for project in projects where names[project.id] != project.name {
                do {
                    try await folders.place(project.id, name: project.name)
                } catch {
                    LogManager.error("The folder of a project could not be made")
                }
            }
        } catch {
            LogManager.error("The folders of the projects could not be read")
        }
    }

    static func sorted(_ projects: [Project]) -> [Project] {
        projects.sorted {
            let order = $0.name.localizedStandardCompare($1.name)
            return order == .orderedSame ? $0.id.uuidString < $1.id.uuidString : order == .orderedAscending
        }
    }
}
