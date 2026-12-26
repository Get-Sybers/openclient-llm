//
//  ProjectEditorViewModel.swift
//  openclient-llm
//
//  Created by Get-Sybers on 26/12/2026.
//  Copyright © 2026 Get-Sybers. AGPL-3.0, see LICENSE.
//

import Foundation

/// A draft of a project's name and instructions. The project itself changes when it is saved.
@MainActor
@Observable
final class ProjectEditorViewModel {
    var name: String
    var instructions: String
    private(set) var isSaving = false
    private(set) var errorMessage: String?
    /// The project that is edited. Nothing while a new one is made.
    let project: Project?
    private let catalog: ProjectCatalog

    // MARK: - Init

    init(project: Project? = nil, catalog: ProjectCatalog) {
        self.project = project
        self.catalog = catalog
        name = project?.name ?? ""
        instructions = project?.instructions ?? ""
    }

    // MARK: - Reading

    var maximumInstructions: Int { catalog.limits?.instructions ?? .max }

    /// The server counts code points.
    var instructionsLength: Int { trimmedInstructions.unicodeScalars.count }

    var canSave: Bool {
        guard !isSaving, !trimmedName.isEmpty, instructionsLength <= maximumInstructions else { return false }
        guard let project else { return true }
        return trimmedName != project.name || trimmedInstructions != project.instructions
    }

    // MARK: - Saving

    /// Saves the draft and returns the project as it is on the server. Returns nothing when that did not work.
    func save() async -> Project? {
        guard canSave else { return nil }
        isSaving = true
        errorMessage = nil
        defer { isSaving = false }
        do {
            guard let project else {
                return try await catalog.create(name: trimmedName, instructions: trimmedInstructions)
            }
            return try await catalog.update(project.id, name: trimmedName, instructions: trimmedInstructions)
        } catch {
            errorMessage = error.localizedDescription
            return nil
        }
    }

    private var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var trimmedInstructions: String { instructions.trimmingCharacters(in: .whitespacesAndNewlines) }
}
