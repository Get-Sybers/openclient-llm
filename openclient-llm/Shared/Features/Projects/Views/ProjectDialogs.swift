//
//  ProjectDialogs.swift
//  openclient-llm
//
//  Created by Get-Sybers on 26/12/2026.
//  Copyright © 2026 Get-Sybers. AGPL-3.0, see LICENSE.
//

import QuickLook
import SwiftUI

/// What the user wants to do with a project, from a menu or a button.
enum ProjectAction: Hashable, Identifiable {
    case create
    case edit(Project)
    case files(Project)
    case delete(Project)

    var id: Self { self }
}

/// The menu of a project.
struct ProjectMenuItems: View {
    let project: Project
    let onAction: (ProjectAction) -> Void

    var body: some View {
        Button("Project Files", systemImage: "doc.on.doc") { onAction(.files(project)) }
        Button("Project Settings", systemImage: "slider.horizontal.3") { onAction(.edit(project)) }
        Divider()
        Button("Delete Project", systemImage: "trash", role: .destructive) { onAction(.delete(project)) }
    }
}

extension View {
    /// Shows the sheet or the question that belongs to an action on a project.
    func projectDialogs(
        _ catalog: ProjectCatalog?, action: Binding<ProjectAction?>, onCreated: @escaping (Project) -> Void = { _ in }
    ) -> some View {
        modifier(ProjectDialogs(catalog: catalog, action: action, onCreated: onCreated))
    }

    func projectFilePreview(_ preview: ProjectFilePreview) -> some View {
        quickLookPreview(Binding(get: { preview.url }, set: { if $0 == nil { preview.close() } }))
            .alert(
                "Couldn’t Open the File",
                isPresented: Binding(
                    get: { preview.errorMessage != nil }, set: { if !$0 { preview.close() } }
                ),
                presenting: preview.errorMessage
            ) { _ in
                Button("OK") {}
            } message: { message in
                Text(verbatim: message)
            }
    }
}

private struct ProjectDialogs: ViewModifier {
    let catalog: ProjectCatalog?
    @Binding var action: ProjectAction?
    let onCreated: (Project) -> Void
    @State private var errorMessage: String?

    private var doomed: Project? {
        if case .delete(let project) = action { return project }
        return nil
    }

    func body(content: Content) -> some View {
        content
            .sheet(item: Binding(get: { doomed == nil ? action : nil }, set: { action = $0 })) { action in
                if let catalog {
                    switch action {
                    case .create: ProjectEditorView(catalog: catalog, onSaved: onCreated)
                    case .edit(let project): ProjectEditorView(project: project, catalog: catalog)
                    case .files(let project): ProjectFilesView(project: project.id, catalog: catalog)
                    case .delete: EmptyView()
                    }
                }
            }
            .alert(
                "Delete Project?",
                isPresented: Binding(get: { doomed != nil }, set: { if !$0 { action = nil } }),
                presenting: doomed
            ) { project in
                Button("Cancel", role: .cancel) {}
                Button("Delete Project", role: .destructive) { delete(project) }
            } message: { project in
                Text("""
                    “\(project.name)” is deleted from the server for all your devices, with its instructions and its \
                    files (\(project.files)). Its chats stay, in a folder with the same name.
                    """)
            }
            .alert(
                "Couldn’t Delete the Project",
                isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } }),
                presenting: errorMessage
            ) { _ in
                Button("OK") {}
            } message: { message in
                Text(verbatim: message)
            }
    }

    private func delete(_ project: Project) {
        Task {
            do {
                try await catalog?.delete(project.id)
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}
