//
//  ProjectFileReader.swift
//  openclient-llm
//
//  Created by Get-Sybers on 26/12/2026.
//  Copyright © 2026 Get-Sybers. AGPL-3.0, see LICENSE.
//

import Foundation

/// Searches and reads the files of a project for a model, and words the answers for it.
nonisolated struct ProjectFileReader: Sendable {
    struct Answer: Equatable, Sendable {
        let text: String
        /// The files that it is from, each once.
        var files: [ProjectFileReference] = []
    }

    // Leaves room for the wrapping in the 12,000 bytes that the result of a tool may have.
    static let maximumBytes = 11_500

    let project: UUID
    let repository: any ProjectsRepositoryProtocol
    /// The files that came with the message. The question is about them, so an answer waits until they are read.
    var awaited: [ProjectFileReference] = []
    var patience: Duration = .seconds(60)
    var pause: Duration = .seconds(2)

    // MARK: - Search

    func search(_ query: String, file: String?) async throws -> Answer {
        var found = try await repository.search(query, in: project, file: file)
        let start = ContinuousClock.now
        while mustWait(for: found, file: file), start.duration(to: .now) < patience {
            try await Task.sleep(for: pause)
            found = try await repository.search(query, in: project, file: file)
        }
        return answer(found)
    }

    private func mustWait(for found: ProjectSearchResults, file: String?) -> Bool {
        guard !found.beingRead.isEmpty else { return false }
        return found.results.isEmpty || !Set(awaited.map(\.name)).isDisjoint(with: found.beingRead)
    }

    private func answer(_ found: ProjectSearchResults) -> Answer {
        var text = found.results.isEmpty
            ? "Nothing was found in the project's files."
            : """
            Passages from the project's files, the best first. To read on around one, call read_project_file with its \
            file and with its piece as from.
            """
        if !found.beingRead.isEmpty {
            let names = found.beingRead.joined(separator: ", ")
            text += " Not searched, because the server is still reading them: \(names)."
                + " Tell the user to ask again in a few minutes if the answer may be in there."
        }
        var files: [ProjectFileReference] = []
        for passage in found.results {
            let section = passage.section.map { $0.isEmpty ? "" : ", section \($0)" } ?? ""
            let next = "\n\nFrom \(passage.name)\(section), piece \(passage.piece):\n\(passage.text)"
            guard files.isEmpty || Self.fits(text + next) else { break }
            text += next
            if !files.contains(where: { $0.id == passage.file }) {
                files.append(ProjectFileReference(id: passage.file, projectID: project, name: passage.name, size: 0))
            }
        }
        return Answer(text: text, files: files)
    }

    // MARK: - Read

    /// Reads a file by its name or id, from the start or from where an earlier answer ended.
    func read(_ name: String, from position: String?) async throws -> Answer {
        guard let start = Position(position) else {
            return Answer(text: "from must be a piece, or what an earlier answer gave to read on.")
        }
        var files = try await repository.files(in: project)
        guard var file = Self.file(name, in: files) else {
            let names = files.prefix(ProjectContext.maximumNames).map(\.name).joined(separator: ", ")
            return Answer(text: names.isEmpty
                ? "The project has no files."
                : "The project has no file called \(name). It has these: \(names).")
        }
        let began = ContinuousClock.now
        while file.state == .waiting || file.state == .reading {
            guard began.duration(to: .now) < patience else {
                return Answer(
                    text: "The server is still reading \(file.name). Tell the user to ask again in a few minutes."
                )
            }
            try await Task.sleep(for: pause)
            files = try await repository.files(in: project)
            guard let current = files.first(where: { $0.id == file.id }) else { throw ProjectError.notFound }
            file = current
        }
        guard file.state == .ready else {
            return Answer(text: "The server could not read \(file.name): \(file.reason ?? "it gives no reason").")
        }
        return try await part(of: file, from: start)
    }

    private func part(of file: ProjectFile, from start: Position) async throws -> Answer {
        let page = try await repository.text(of: file.id, in: project, from: start.piece)
        let rest = page.text.dropFirst(start.characters)
        let part = Self.beginning(of: rest)
        let next: Position? = if part.count < rest.count {
            Position(piece: page.from, characters: start.characters + part.count)
        } else {
            page.next.map { Position(piece: $0) }
        }
        let last = max(0, page.pieces - 1)
        var text = "The text of \(page.name) from piece \(page.from) on. Its pieces are 0 to \(last)."
        if let next {
            text += " It goes on after this. To read on, call read_project_file again with \"\(next)\" as from."
        } else if start.isBeginning {
            text = "The whole text of \(page.name)."
        } else {
            text += " The file ends with it."
        }
        return Answer(
            text: "\(text)\n\n\(part)",
            files: [ProjectFileReference(id: file.id, projectID: project, name: file.name, size: file.size)]
        )
    }

    private static func file(_ name: String, in files: [ProjectFile]) -> ProjectFile? {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if let id = UUID(uuidString: name), let file = files.first(where: { $0.id == id }) { return file }
        // The newest is first, so of two files with one name it is that one.
        if let file = files.first(where: { $0.name == name }) { return file }
        let similar = files.filter { $0.name.localizedCaseInsensitiveContains(name) }
        return similar.first { $0.name.caseInsensitiveCompare(name) == .orderedSame }
            ?? (similar.count == 1 ? similar.first : nil)
    }

    // MARK: - Size

    private static func fits(_ text: String) -> Bool {
        MCPDisplayText.wrappedToolResultForModel(text).utf8.count <= maximumBytes
    }

    /// As much of a text as fits, up to the end of a line where there is one near.
    private static func beginning(of text: Substring) -> Substring {
        guard !fits(String(text)) else { return text }
        var (fitting, excess) = (1, text.count)
        while excess - fitting > 1 {
            let middle = (fitting + excess) / 2
            if fits(String(text.prefix(middle))) { fitting = middle } else { excess = middle }
        }
        let part = text.prefix(fitting)
        guard let line = part.lastIndex(where: \.isNewline),
              part.distance(from: part.startIndex, to: line) > fitting * 3 / 4 else { return part }
        return part[...line]
    }
}

private nonisolated extension ProjectFileReader {
    /// A place in the text of a file: a piece, and how far into the text from there on. Written `15` or `15+8800`.
    /// The server counts the pieces from 0.
    struct Position: CustomStringConvertible {
        let piece: Int
        var characters = 0

        var description: String { characters == 0 ? "\(piece)" : "\(piece)+\(characters)" }
        var isBeginning: Bool { piece == 0 && characters == 0 }

        init(piece: Int, characters: Int = 0) {
            self.piece = piece
            self.characters = characters
        }

        init?(_ text: String?) {
            let text = text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard !text.isEmpty else {
                self.init(piece: 0)
                return
            }
            let parts = text.split(separator: "+", omittingEmptySubsequences: false)
            guard parts.count <= 2, let piece = Int(parts[0]), piece >= 0,
                  let characters = parts.count == 2 ? Int(parts[1]) : 0, characters >= 0 else { return nil }
            self.init(piece: piece, characters: characters)
        }
    }
}
