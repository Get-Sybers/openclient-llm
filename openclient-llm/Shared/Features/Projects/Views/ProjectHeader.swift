//
//  ProjectHeader.swift
//  openclient-llm
//
//  Created by Get-Sybers on 26/12/2026.
//  Copyright © 2026 Get-Sybers. AGPL-3.0, see LICENSE.
//

import SwiftUI

/// What a project has besides its chats, above the list of them.
struct ProjectHeader: View {
    let project: Project
    let catalog: ProjectCatalog

    @State private var action: ProjectAction?
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(spacing: 10))
        layout {
            card(Text("Files"), symbol: "doc.on.doc", detail: files) { action = .files(project) }
            card(Text("Instructions"), symbol: "text.alignleft", detail: instructions) { action = .edit(project) }
        }
        .fixedSize(horizontal: false, vertical: true)
        .projectDialogs(catalog, action: $action)
    }

    private var files: Text {
        if catalog.uploads.uploads(to: project.id).contains(where: \.isUnderway) { return Text("Uploading...") }
        return project.files == 0 ? Text("Add files for all chats") : Text("In this project: \(project.files)")
    }

    private var instructions: Text {
        project.instructions.isEmpty
            ? Text("Tell all chats how to answer") : Text(verbatim: project.instructions)
    }

    private func card(
        _ title: Text, symbol: String, detail: Text, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: symbol)
                    .foregroundStyle(Color.appAccent)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    title
                        .font(.subheadline.weight(.semibold))
                    detail
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
            }
            .padding(12)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 14))
    }
}

#Preview("Project") {
    ProjectHeader(
        project: Project(
            id: UUID(), name: "Garden", instructions: "Answer in one sentence, and name the bed that you mean.",
            created: .now, updated: .now, files: 5
        ),
        catalog: ProjectCatalog()
    )
    .padding()
    .frame(width: 380)
}

#Preview("New project · Dynamic Type") {
    ProjectHeader(
        project: Project(id: UUID(), name: "Garden", instructions: "", created: .now, updated: .now, files: 0),
        catalog: ProjectCatalog()
    )
    .padding()
    .frame(width: 380)
    .dynamicTypeSize(.accessibility2)
}
