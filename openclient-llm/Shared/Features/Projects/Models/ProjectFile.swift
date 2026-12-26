//
//  ProjectFile.swift
//  openclient-llm
//
//  Created by Get-Sybers on 26/12/2026.
//  Copyright © 2026 Get-Sybers. AGPL-3.0, see LICENSE.
//

import Foundation

/// A file of a project, as the server keeps it.
nonisolated struct ProjectFile: Identifiable, Decodable, Hashable, Sendable {
    enum State: String, Sendable {
        case waiting
        case reading
        case ready
        case refused
    }

    let id: UUID
    let name: String
    let size: Int64
    let uploaded: Date
    let state: State
    /// Why the server does not keep the text of a refused file, in its own words.
    var reason: String?
    /// Into how many pieces its text was cut.
    let pieces: Int
    /// How many pieces have the vector that finds them by their meaning, and how many still get one.
    let vectors: Int
    let vectorsDue: Int
    /// The name of an earlier file that says nearly the same.
    var nearCopyOf: String?

    /// Whether something about the file will still change by itself.
    var isSettling: Bool {
        switch state {
        case .waiting, .reading: true
        case .ready: vectorsDue > 0
        case .refused: false
        }
    }
}

nonisolated extension ProjectFile.State: Decodable {
    init(from decoder: any Decoder) throws {
        // A state that a later server adds is one the file passes through.
        self = Self(rawValue: try decoder.singleValueContainer().decode(String.self)) ?? .reading
    }
}

nonisolated struct ProjectFileList: Decodable, Sendable {
    let data: [ProjectFile]
}

/// The text of a file from one of its pieces on, as much as the server gives at once.
nonisolated struct ProjectFileText: Decodable, Equatable, Sendable {
    let name: String
    let pieces: Int
    let from: Int
    /// The piece to go on from, unless this is the end.
    var next: Int?
    let text: String
}

nonisolated struct ProjectSearchResults: Decodable, Equatable, Sendable {
    struct Passage: Decodable, Equatable, Sendable {
        let file: UUID
        let name: String
        var title: String?
        var section: String?
        let text: String
        let piece: Int
    }

    let results: [Passage]
    /// The names of the files whose text is not in the index yet.
    let beingRead: [String]
}

/// What a message remembers of a file that was added to the project with it.
nonisolated struct ProjectFileReference: Identifiable, Codable, Hashable, Sendable {
    let id: UUID
    let projectID: UUID
    let name: String
    let size: Int64
}
