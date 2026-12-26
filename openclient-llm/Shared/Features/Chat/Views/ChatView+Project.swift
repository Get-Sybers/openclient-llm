//
//  ChatView+Project.swift
//  openclient-llm
//
//  Created by Get-Sybers on 26/12/2026.
//  Copyright © 2026 Get-Sybers. AGPL-3.0, see LICENSE.
//

import SwiftUI

extension ChatView {
    /// Takes the files that are picked, when they go into the chat's project and not into the message.
    var takeProjectFiles: (([URL]) -> Void)? {
        viewModel.addsFilesToProject ? { viewModel.project.add($0) } : nil
    }
}

/// Lets a chat show the files of its project.
struct ChatProjectModifier: ViewModifier {
    let project: ChatProject
    @Binding var showsFiles: Bool

    func body(content: Content) -> some View {
        content
            .environment(project.preview)
            .projectFilePreview(project.preview)
            .sheet(isPresented: $showsFiles) {
                if let id = project.current?.id {
                    ProjectFilesView(project: id, catalog: project.catalog)
                }
            }
    }
}
