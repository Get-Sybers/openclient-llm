//
//  ProjectEditorView.swift
//  openclient-llm
//
//  Created by Get-Sybers on 26/12/2026.
//  Copyright © 2026 Get-Sybers. AGPL-3.0, see LICENSE.
//

import SwiftUI

/// Makes a project, or changes the name and the instructions of one.
struct ProjectEditorView: View {
    // MARK: - Properties

    @State private var viewModel: ProjectEditorViewModel
    @FocusState private var isNameFocused: Bool
    @Environment(\.dismiss) private var dismiss
    private let onSaved: (Project) -> Void

    // MARK: - Init

    init(project: Project? = nil, catalog: ProjectCatalog, onSaved: @escaping (Project) -> Void = { _ in }) {
        _viewModel = State(initialValue: ProjectEditorViewModel(project: project, catalog: catalog))
        self.onSaved = onSaved
    }

    // MARK: - View

    var body: some View {
        NavigationStack {
            form
                .navigationTitle(viewModel.project == nil
                    ? String(localized: "New Project")
                    : String(localized: "Project Settings"))
#if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
#endif
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { dismiss() }
                            .disabled(viewModel.isSaving)
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Save", action: save)
                            .disabled(!viewModel.canSave)
                    }
                }
        }
        .interactiveDismissDisabled(viewModel.isSaving)
        .onAppear { isNameFocused = viewModel.project == nil }
#if os(macOS)
        .frame(width: 700, height: 500)
#endif
    }
}

// MARK: - Private

private extension ProjectEditorView {
    var form: some View {
        Form {
            Section {
                TextField("Name", text: $viewModel.name)
                    .focused($isNameFocused)
            } footer: {
                if let message = viewModel.errorMessage {
                    Label { Text(verbatim: message) } icon: { Image(systemName: "exclamationmark.triangle") }
                        .foregroundStyle(.red)
                }
            }
            Section {
                TextEditor(text: $viewModel.instructions)
                    .font(.body)
                    .scrollContentBackground(.hidden)
                    .frame(minHeight: 200)
                    .accessibilityLabel("Instructions")
            } header: {
                Text("Instructions")
            } footer: {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Every chat of the project follows them. Leave them empty if it needs none.")
                    if viewModel.instructionsLength > viewModel.maximumInstructions {
                        Text("""
                            They are too long: \(viewModel.instructionsLength) characters, and the server keeps \
                            \(viewModel.maximumInstructions).
                            """)
                            .foregroundStyle(.red)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .disabled(viewModel.isSaving)
        .overlay {
            if viewModel.isSaving {
                ProgressView()
                    .accessibilityLabel("Saving project...")
            }
        }
    }

    func save() {
        Task {
            guard let project = await viewModel.save() else { return }
            dismiss()
            onSaved(project)
        }
    }
}
