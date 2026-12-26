//
//  ProjectUpload.swift
//  openclient-llm
//
//  Created by Get-Sybers on 26/12/2026.
//  Copyright © 2026 Get-Sybers. AGPL-3.0, see LICENSE.
//

import Foundation

/// A file on its way into a project.
nonisolated struct ProjectUpload: Identifiable, Equatable, Sendable {
    enum State: Equatable, Sendable {
        case waiting
        /// How much of the file is sent, from 0 to 1.
        case sending(Double)
        case done(ProjectFile)
        case failed(String)
    }

    let id: UUID
    let projectID: UUID
    let source: StagedProjectFile
    var state = State.waiting

    var name: String { source.name }

    var isUnderway: Bool {
        switch state {
        case .waiting, .sending: true
        case .done, .failed: false
        }
    }

    /// What a message says of the file once the server has it.
    var reference: ProjectFileReference? {
        guard case .done(let file) = state else { return nil }
        return ProjectFileReference(id: file.id, projectID: projectID, name: file.name, size: file.size)
    }
}
