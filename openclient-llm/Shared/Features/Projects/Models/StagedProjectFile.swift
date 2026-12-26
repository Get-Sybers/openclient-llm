//
//  StagedProjectFile.swift
//  openclient-llm
//
//  Created by Get-Sybers on 26/12/2026.
//  Copyright © 2026 Get-Sybers. AGPL-3.0, see LICENSE.
//

import Foundation
import UniformTypeIdentifiers

/// The app's own copy of a file that the user gave it, in a directory by itself.
nonisolated struct StagedProjectFile: Equatable, Sendable {
    /// Makes the copy. It fails for a file that is larger than the server takes.
    typealias Source = @Sendable () async throws -> StagedProjectFile

    let url: URL
    let name: String
    let size: Int64

    var isPicture: Bool {
        let ending = (name as NSString).pathExtension
        return UTType(filenameExtension: ending).map(Self.isPicture) ?? false
    }

    // MARK: - Making a copy

    @concurrent
    static func copy(of url: URL, maximum: Int64) async throws -> Self {
        try take(url, maximum: maximum)
    }

    /// A dropped file. Nothing for text that was dragged from somewhere, and for a picture that says that it is one.
    ///
    /// What was dropped can only be asked for until the drop is over. So this begins to load it, and the returned
    /// function waits for it.
    static func dropped(_ provider: NSItemProvider, maximum: Int64) -> Source? {
        guard let type = fileType(of: provider) else { return nil }
        let (copies, copied) = AsyncStream.makeStream(of: Result<Self, any Error>.self)
        let receive: @Sendable (URL?) -> Void = { url in
            // The file may be gone as soon as this returns.
            copied.yield(Result {
                guard let url else { throw ProjectError.unreadableFile }
                return try take(url, maximum: maximum)
            })
            copied.finish()
        }
        if type == .fileURL {
            _ = provider.loadObject(ofClass: URL.self) { url, _ in receive(url) }
        } else {
            _ = provider.loadFileRepresentation(forTypeIdentifier: type.identifier) { url, _ in receive(url) }
        }
        return {
            for await copy in copies { return try copy.get() }
            throw CancellationError()
        }
    }

    // MARK: - Its end

    func remove() {
        try? FileManager.default.removeItem(at: url.deletingLastPathComponent())
    }
}

// MARK: - Private

private nonisolated extension StagedProjectFile {
    static func take(_ url: URL, maximum: Int64) throws -> Self {
        let isScoped = url.startAccessingSecurityScopedResource()
        defer { if isScoped { url.stopAccessingSecurityScopedResource() } }
        return try stage(url.lastPathComponent, maximum: maximum) { target in
            // The coordinator waits for a file that is still in iCloud.
            var problem: NSError?
            var outcome = Result<Void, any Error>.failure(ProjectError.unreadableFile)
            NSFileCoordinator().coordinate(readingItemAt: url, options: .withoutChanges, error: &problem) { readable in
                outcome = Result {
                    let values = try readable.resourceValues(forKeys: [.isDirectoryKey, .fileSizeKey])
                    guard values.isDirectory != true else { throw ProjectError.isFolder }
                    guard Int64(values.fileSize ?? 0) <= maximum else { throw ProjectError.tooLarge(maximum: maximum) }
                    try FileManager.default.copyItem(at: readable, to: target)
                }
            }
            try outcome.get()
        }
    }

    static func stage(_ name: String, maximum: Int64, write: (URL) throws -> Void) throws -> Self {
        let directory = URL.temporaryDirectory.appending(components: "ProjectUploads", UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let target = directory.appending(component: "file")
        do {
            try write(target)
            let size = Int64(try target.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0)
            guard size > 0 else { throw ProjectError.emptyFile }
            guard size <= maximum else { throw ProjectError.tooLarge(maximum: maximum) }
            return Self(url: target, name: name, size: size)
        } catch {
            try? FileManager.default.removeItem(at: directory)
            throw error is ProjectError ? error : ProjectError.unreadableFile
        }
    }

    /// Models see pixels. A drawing counts as an image too, but it is text for the project.
    static func isPicture(_ type: UTType) -> Bool {
        type.conforms(to: .image) && !type.conforms(to: .svg)
    }

    static func fileType(of provider: NSItemProvider) -> UTType? {
        let types = provider.registeredTypeIdentifiers.compactMap { UTType($0) }
        guard !types.contains(where: isPicture) else { return nil }
        if types.contains(where: { $0.conforms(to: .fileURL) }) { return .fileURL }
        let contents = types.filter { $0.conforms(to: .data) && !$0.conforms(to: .url) }
        // Selected text comes without a name, a text file with its own.
        guard provider.suggestedName != nil || !contents.contains(where: { $0.conforms(to: .text) }) else { return nil }
        return contents.first
    }
}
