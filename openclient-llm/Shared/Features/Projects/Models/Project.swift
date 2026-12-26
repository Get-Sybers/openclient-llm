//
//  Project.swift
//  openclient-llm
//
//  Created by Get-Sybers on 26/12/2026.
//  Copyright © 2026 Get-Sybers. AGPL-3.0, see LICENSE.
//

import Foundation

/// A place for one thing the user works on: instructions, files and any number of chats.
///
/// The server keeps the project with its files. Its chats are the app's own: they are in the folder with the
/// project's id, and sync, move and back up as chats in any folder do.
nonisolated struct Project: Identifiable, Codable, Hashable, Sendable {
    let id: UUID
    var name: String
    var instructions: String
    let created: Date
    var updated: Date
    /// How many files it has.
    var files: Int
}

nonisolated struct ProjectLimits: Codable, Hashable, Sendable {
    /// The largest file the server takes, in bytes.
    let fileBytes: Int64
    /// The longest instructions, in characters.
    let instructions: Int
}

nonisolated struct ProjectList: Codable, Equatable, Sendable {
    let data: [Project]
    let limits: ProjectLimits
}
