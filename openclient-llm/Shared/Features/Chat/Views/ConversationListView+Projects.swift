//
//  ConversationListView+Projects.swift
//  openclient-llm
//
//  Created by Get-Sybers on 26/12/2026.
//  Copyright © 2026 Get-Sybers. AGPL-3.0, see LICENSE.
//

import SwiftUI

extension ConversationListView {
    /// The project whose chats are shown.
    func project(in loaded: ConversationListViewModel.LoadedState) -> Project? {
        guard case .folder(let id) = loaded.folderScope, !loaded.searchesAllFolders else { return nil }
        return projects?.project(id)
    }

    @ViewBuilder
    func projectHeader(_ loaded: ConversationListViewModel.LoadedState) -> some View {
        if let projects, let project = project(in: loaded), viewModel.moveSelection == nil {
            VStack(alignment: .leading, spacing: 12) {
                if listLayout.hidesTitle {
                    Text(verbatim: project.name)
                        .font(.title2.bold())
                        .lineLimit(2)
                        .accessibilityAddTraits(.isHeader)
                }
                ProjectHeader(project: project, catalog: projects)
            }
            .frame(maxWidth: listLayout.maximumWidth, alignment: .leading)
            .padding(.horizontal, listLayout.margin ?? 16)
            .padding(.vertical, 8)
        }
    }
}
