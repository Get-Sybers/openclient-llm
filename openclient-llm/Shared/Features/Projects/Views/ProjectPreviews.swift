//
//  ProjectPreviews.swift
//  openclient-llm
//
//  Created by Get-Sybers on 26/12/2026.
//  Copyright © 2026 Get-Sybers. AGPL-3.0, see LICENSE.
//

#if DEBUG
import SwiftUI

/// The screens that show projects, as they look with a server that keeps two. A test draws each of them.
enum ProjectScreen: String, CaseIterable, View {
    case files = "Files"
    case noFiles = "No files"
    case newProject = "New project"
    case settings = "Project settings"
    case chats = "Chats"
    case noChats = "No chats"
    case newChat = "New chat"
    case answer = "Question and answer"
    case composer = "Files in the composer"
    case overview = "Projects and folders"

    var body: some View {
        switch self {
        case .files:
            ProjectFilesView(project: Sample.garden.id, catalog: Sample.catalog(uploads: Sample.uploads))
        case .noFiles:
            ProjectFilesView(project: Sample.kitchen.id, catalog: Sample.catalog())
        case .newProject:
            ProjectEditorView(catalog: Sample.catalog())
        case .settings:
            ProjectEditorView(project: Sample.garden, catalog: Sample.catalog())
        case .chats:
            SampleChats(history: Sample.history())
        case .noChats:
            SampleChats(history: Sample.history([]))
        case .newChat:
            NavigationStack {
                ChatView(viewModel: ChatViewModel(initialFolderID: Sample.garden.id, projects: Sample.catalog()))
            }
        case .answer:
            SampleAnswer()
        case .composer:
            // In the composer, too, they are in something that scrolls sideways.
            ScrollView(.horizontal) {
                VStack(alignment: .leading) {
                    ForEach(Sample.uploads) { ProjectUploadChip(upload: $0, onRetry: {}, onRemove: {}) }
                }
                .padding()
            }
        case .overview:
            SampleOverview()
        }
    }
}

// MARK: - Screens

private struct SampleChats: View {
    let history: ConversationListViewModel

    var body: some View {
        NavigationStack {
            ConversationListView(
                viewModel: history, folderScope: .constant(.folder(Sample.garden.id)),
                onConversationSelected: { _ in }, onPrivateChatSelected: {}
            )
        }
        .environment(Sample.catalog())
    }
}

private struct SampleAnswer: View {
    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                MessageBubbleView(message: ChatMessage(
                    role: .user, content: "When do I sow the beans?",
                    projectFiles: [Sample.reference("Soil report.pdf")]
                ))
                MessageBubbleView(
                    message: ChatMessage(
                        role: .assistant, content: "From **mid May**, once the soil stays above 10 °C.",
                        projectFiles: [
                            Sample.reference("Planting plan.pdf"), Sample.reference("Beds and paths.md"),
                            Sample.reference("Soil report.pdf")
                        ]
                    ),
                    isLastMessage: true, onRegenerateTapped: {}
                )
            }
            .padding(16)
        }
    }
}

/// The projects above the folders: in the drawer of an iPhone, and in the sidebar of a Mac.
private struct SampleOverview: View {
#if os(macOS)
    @State private var selection = MacChatSidebar.Destination.history(.folder(Sample.garden.id))

    var body: some View {
        MacChatSidebar(selection: $selection, history: Sample.history(), showsFolderIssues: false)
            .environment(Sample.catalog())
            .frame(width: 180, height: 420)
    }
#else
    var body: some View {
        ChatFolderDrawer(
            history: Sample.history(), isPresented: true, scope: .folder(Sample.garden.id),
            onSelect: { _ in }, onClose: {}
        )
        .environment(Sample.catalog())
    }
#endif
}

// MARK: - Data

private enum Sample {
    static let day = Date(timeIntervalSince1970: 1_790_000_000)
    static let garden = Project(
        id: UUID(), name: "Garden", instructions: "Answer in short sentences, and in metric units.",
        created: day, updated: day, files: 5
    )
    static let kitchen = Project(
        id: UUID(), name: "Kitchen renovation", instructions: "", created: day, updated: day, files: 0
    )

    static let files = [
        file("Water bill.xlsx", state: .reading),
        file("Beds and paths.md", vectorsDue: 9),
        file("Planting plan.pdf"),
        file("Seeds and what they need in the first weeks after sowing.docx", nearCopyOf: "Seeds.docx"),
        file("Old map.pdf", state: .refused, reason: "it holds no text")
    ]

    static let uploads = [
        upload("Soil report.pdf", .sending(0.6)),
        upload("Greenhouse.pptx", .waiting),
        upload("Harvest.mov", .failed("The network connection was lost."))
    ]

    static func catalog(uploads: [ProjectUpload] = []) -> ProjectCatalog {
        ProjectCatalog([garden, kitchen], files: [garden.id: files, kitchen.id: []], uploads: uploads)
    }

    /// The chats of the first project. Its folder stands among others.
    static func history(_ titles: [String] = ["When to sow what", "Water for the greenhouse"])
        -> ConversationListViewModel {
        let chats = titles.map {
            Conversation(
                title: $0, modelId: "Preview",
                messages: [ChatMessage(role: .assistant, content: "From mid May, once the soil stays warm.")],
                updatedAt: day
            )
        }
        let folders = [(garden.id, garden.name), (kitchen.id, kitchen.name), (UUID(), "Reading")].map {
            ConversationFolder(id: $0, name: $1, updatedAt: day)
        }
        let history = ConversationListViewModel(state: .loaded(.init(
            conversations: chats, filteredConversations: chats, folderScope: .folder(garden.id), folders: folders,
            folderIDs: Dictionary(uniqueKeysWithValues: chats.map { ($0.id, garden.id) }), hasLoadedFolders: true
        )))
        // It has its chats, and must not look for those of the device.
        history.hasStartedInitialLoad = true
        return history
    }

    static func reference(_ name: String) -> ProjectFileReference {
        ProjectFileReference(id: UUID(), projectID: garden.id, name: name, size: 1)
    }

    private static func file(
        _ name: String, state: ProjectFile.State = .ready, reason: String? = nil, vectorsDue: Int = 0,
        nearCopyOf: String? = nil
    ) -> ProjectFile {
        ProjectFile(
            id: UUID(), name: name, size: 1_240_000, uploaded: day, state: state, reason: reason,
            pieces: 12, vectors: 12 - vectorsDue, vectorsDue: vectorsDue, nearCopyOf: nearCopyOf
        )
    }

    private static func upload(_ name: String, _ state: ProjectUpload.State) -> ProjectUpload {
        let copy = URL.temporaryDirectory.appending(components: "ProjectPreviews", name)
        return ProjectUpload(
            id: UUID(), projectID: garden.id, source: StagedProjectFile(url: copy, name: name, size: 1), state: state
        )
    }
}

// MARK: - Previews

#Preview("Files") {
    ProjectScreen.files
}

#Preview("No files") {
    ProjectScreen.noFiles
}

#Preview("New project") {
    ProjectScreen.newProject
}

#Preview("Project settings") {
    ProjectScreen.settings
}

#Preview("Chats, compact") {
    ProjectScreen.chats
        .frame(width: 390)
}

#Preview("Chats, wide") {
    ProjectScreen.chats
        .frame(width: 700)
}

#Preview("No chats") {
    ProjectScreen.noChats
        .frame(width: 390)
}

#Preview("New chat") {
    ProjectScreen.newChat
}

#Preview("Question and answer") {
    ProjectScreen.answer
        .frame(width: 390)
}

#Preview("Files in the composer") {
    ProjectScreen.composer
        .frame(width: 390)
}

#Preview("Projects and folders") {
    ProjectScreen.overview
}

#Preview("Projects and folders · Dynamic Type") {
    ProjectScreen.overview
        .dynamicTypeSize(.accessibility2)
}
#endif
