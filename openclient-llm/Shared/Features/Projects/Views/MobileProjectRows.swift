//
//  MobileProjectRows.swift
//  openclient-llm
//
//  Created by Get-Sybers on 26/12/2026.
//  Copyright © 2026 Get-Sybers. AGPL-3.0, see LICENSE.
//

#if os(iOS)
import SwiftUI

/// The projects above the folders, on iPhone and iPad.
struct MobileProjectRows: View {
    let projects: ProjectCatalog
    let scope: ConversationFolderScope?
    let onSelect: (ConversationFolderScope) -> Void
    @State private var action: ProjectAction?

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text("Projects")
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                Button {
                    action = .create
                } label: {
                    Image(systemName: "plus")
                        .frame(minWidth: 44, minHeight: 44)
                }
                .accessibilityLabel("New Project")
                .disabled(!projects.isAvailable)
            }
            .padding(.leading, 10)
            ForEach(projects.projects, content: row)
            if projects.errorMessage != nil {
                Button("Couldn’t load the projects. Retry...", action: projects.refresh)
                    .font(.callout)
                    .padding(.horizontal, 10)
                    .frame(minHeight: 44)
            }
        }
        .projectDialogs(projects, action: $action) { onSelect(.folder($0.id)) }
    }

    private func row(_ project: Project) -> some View {
        HStack(spacing: 0) {
            MobileScopeButton(
                title: Text(verbatim: project.name), symbol: "rectangle.stack",
                isSelected: scope == .folder(project.id)
            ) { onSelect(.folder(project.id)) }
                .contextMenu { ProjectMenuItems(project: project) { action = $0 } }
            Menu {
                ProjectMenuItems(project: project) { action = $0 }
            } label: {
                Image(systemName: "ellipsis.circle")
                    .frame(minWidth: 44, minHeight: 44)
            }
            .accessibilityLabel("Actions for \(project.name)")
        }
    }
}

#Preview("No projects") {
    MobileProjectRows(projects: ProjectCatalog(), scope: nil, onSelect: { _ in })
        .frame(width: 300)
}
#endif
