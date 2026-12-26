//
//  ProjectFixture.swift
//  openclient-llm-test
//
//  Created by Get-Sybers on 26/12/2026.
//  Copyright © 2026 Get-Sybers. AGPL-3.0, see LICENSE.
//

import XCTest
@testable import openclient_llm

/// A catalog with a server, settings, folders and a stored list of its own.
@MainActor
final class ProjectFixture {
    let server: ProjectServerDouble
    let folders = ProjectFolderDouble()
    let keychain = MockKeychainManager()
    let settings: SettingsManager
    let store: ProjectListStore
    let catalog: ProjectCatalog

    init(server: ProjectServerDouble, defaults: UserDefaults, directory: URL) {
        self.server = server
        keychain.serverBaseURL = "https://ai.invalid/v1"
        keychain.mcpAuthorizationScope = "first-server"
        settings = SettingsManager(defaults: defaults, keychainManager: keychain)
        store = ProjectListStore(directory: directory)
        catalog = ProjectCatalog(settings: settings, repository: server, folders: folders, store: store)
    }

    /// Asks for the list and waits until it is there.
    func refresh() async {
        catalog.refresh()
        await settle()
    }

    /// Waits until no list is on its way.
    func settle() async {
        while let loading = catalog.loading { await loading.value }
    }

    /// The user enters another server, or another key.
    func changeServer() {
        settings.setServerConfiguration(
            serverBaseURL: "https://other.invalid/v1", apiKey: "other", customHeaders: [], chatIDHeaderName: nil
        )
    }
}

@MainActor
final class ProjectFolderDouble: ConversationFolderRepositoryProtocol {
    private(set) var snapshot = ConversationFolderSnapshot(folders: [], memberships: [])
    var failure: (any Error)?

    var names: [UUID: String] {
        Dictionary(snapshot.folders.map { ($0.id, $0.name) }) { first, _ in first }
    }

    func load() async throws -> ConversationFolderSnapshot {
        // The real one stops in a task that was called off, too.
        try Task.checkCancellation()
        if let failure { throw failure }
        return snapshot
    }

    func create(name: String) async throws -> ConversationFolder {
        let id = UUID()
        try await place(id, name: name)
        return ConversationFolder(id: id, name: name, updatedAt: .distantPast)
    }

    func place(_ id: UUID, name: String) async throws {
        try Task.checkCancellation()
        let others = snapshot.folders.filter { $0.id != id }
        let folder = ConversationFolder(id: id, name: name, updatedAt: .distantPast)
        snapshot = .init(folders: others + [folder], memberships: snapshot.memberships)
    }

    func rename(_ id: UUID, name: String) async throws { try await place(id, name: name) }

    func delete(_ id: UUID) async throws {
        snapshot = .init(folders: snapshot.folders.filter { $0.id != id }, memberships: snapshot.memberships)
    }

    func move(_ conversationIDs: [UUID], to folderID: UUID?) async throws {
        let others = snapshot.memberships.filter { !conversationIDs.contains($0.conversationId) }
        snapshot = .init(folders: snapshot.folders, memberships: others + conversationIDs.map {
            .init(conversationId: $0, folderId: folderID, updatedAt: .distantPast)
        })
    }
}

extension XCTestCase {
    /// A catalog that has the list of its server already.
    @MainActor
    func makeProjects(
        _ projects: [Project] = [], files: [UUID: [ProjectFile]] = [:]
    ) async throws -> ProjectFixture {
        let suite = UUID().uuidString
        let directory = URL.temporaryDirectory.appending(component: suite)
        addTeardownBlock {
            UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: directory)
        }
        let fixture = ProjectFixture(
            server: ProjectServerDouble(projects, files: files),
            defaults: try XCTUnwrap(UserDefaults(suiteName: suite)),
            directory: directory
        )
        await fixture.refresh()
        return fixture
    }

    /// A file that the user picks. It is gone after the test.
    @MainActor
    func makeFile(_ name: String, _ content: String = "Beds") throws -> URL {
        let directory = URL.temporaryDirectory.appending(component: UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appending(component: name)
        try Data(content.utf8).write(to: url)
        return url
    }

    /// Lets everything else run until something has happened that no task tells about.
    @MainActor
    func until(_ condition: () -> Bool, file: StaticString = #filePath, line: UInt = #line) async {
        let start = ContinuousClock.now
        while !condition() {
            guard start.duration(to: .now) < .seconds(10) else {
                return XCTFail("It did not happen", file: file, line: line)
            }
            await Task.yield()
        }
    }
}
