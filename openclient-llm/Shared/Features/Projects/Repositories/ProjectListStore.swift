//
//  ProjectListStore.swift
//  openclient-llm
//
//  Created by Get-Sybers on 26/12/2026.
//  Copyright © 2026 Get-Sybers. AGPL-3.0, see LICENSE.
//

import Foundation

/// Keeps the last list of projects, so that they are there at the start and without a connection.
nonisolated struct ProjectListStore: Sendable {
    private struct Record: Codable {
        /// Stands for the server and the key that the list came from, and changes with either.
        let scope: String
        let list: ProjectList
    }

    private let url: URL

    init(directory: URL = .applicationSupportDirectory) {
        url = directory.appending(component: "ProjectList.json")
    }

    func load(scope: String) -> ProjectList? {
        guard let data = try? Data(contentsOf: url),
              let record = try? JSONDecoder().decode(Record.self, from: data),
              record.scope == scope else { return nil }
        return record.list
    }

    func save(_ list: ProjectList, scope: String) {
        do {
            let data = try JSONEncoder().encode(Record(scope: scope, list: list))
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(), withIntermediateDirectories: true
            )
            try data.write(to: url, options: .atomic)
        } catch {
            LogManager.error("The list of projects could not be kept")
        }
    }

    func remove() {
        try? FileManager.default.removeItem(at: url)
    }
}
