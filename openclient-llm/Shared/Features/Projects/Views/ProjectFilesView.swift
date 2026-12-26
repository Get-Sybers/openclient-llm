//
//  ProjectFilesView.swift
//  openclient-llm
//
//  Created by Get-Sybers on 26/12/2026.
//  Copyright © 2026 Get-Sybers. AGPL-3.0, see LICENSE.
//

import SwiftUI
import UniformTypeIdentifiers

/// The files of a project: adds, opens and deletes them, and shows how far the server is with each.
struct ProjectFilesView: View {
    // MARK: - Properties

    @State private var viewModel: ProjectFilesViewModel
    @State private var preview: ProjectFilePreview
    @State private var isPicking = false
    @State private var isDropTarget = false
    @State private var fileToDelete: ProjectFile?

    // MARK: - Init

    init(project: UUID, catalog: ProjectCatalog) {
        _viewModel = State(initialValue: ProjectFilesViewModel(project: project, catalog: catalog))
        _preview = State(initialValue: ProjectFilePreview(catalog: catalog))
    }

    // MARK: - View

    var body: some View {
        AppSheet(title: Text("Project Files"), isRefreshing: viewModel.isRefreshing, onRefresh: refresh) {
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .overlay {
                    if isDropTarget {
                        RoundedRectangle(cornerRadius: 16)
                            .strokeBorder(Color.appAccent, lineWidth: 2)
                            .padding(4)
                    }
                }
                .onDrop(of: [.data, .fileURL], isTargeted: $isDropTarget) { viewModel.add(dropped: $0) }
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    if let message = viewModel.errorMessage {
                        ProjectProblemView(message: message, onDismiss: viewModel.dismissError)
                            .padding()
                    }
                }
                .toolbar {
                    ToolbarItem(placement: .sheetAction) {
                        Button { isPicking = true } label: { Image(systemName: "plus") }
                            .accessibilityLabel("Add Files")
                            .help("Add Files")
                    }
                }
        }
        .fileImporter(isPresented: $isPicking, allowedContentTypes: [.data], allowsMultipleSelection: true) { result in
            guard case .success(let urls) = result else { return }
            Task { await viewModel.add(urls) }
        }
        .projectFilePreview(preview)
        .alert(
            "Delete File?",
            isPresented: Binding(get: { fileToDelete != nil }, set: { if !$0 { fileToDelete = nil } }),
            presenting: fileToDelete
        ) { file in
            Button("Cancel", role: .cancel) {}
            Button("Delete File", role: .destructive) { Task { await viewModel.delete(file) } }
        } message: { file in
            Text("“\(file.name)” is deleted from the server. The chats of the project can no longer use it.")
        }
        .task(id: viewModel.isSettling) { await viewModel.watch() }
    }
}

// MARK: - Private

private extension ProjectFilesView {
    func refresh() {
        Task { await viewModel.refresh() }
    }

    @ViewBuilder
    var content: some View {
        if !viewModel.files.isEmpty || !viewModel.uploads.isEmpty {
            list
        } else {
            switch viewModel.phase {
            case .loading:
                ProgressView("Loading files...")
            case .failed(let message):
                ContentUnavailableView {
                    Label("Files Unavailable", systemImage: "exclamationmark.triangle")
                } description: {
                    Text(verbatim: message)
                } actions: {
                    Button("Retry") { Task { await viewModel.watch() } }
                }
            case .loaded:
                ContentUnavailableView {
                    Label("No Files", systemImage: "doc.badge.plus")
                } description: {
                    Text("Add documents, notes or data. Every chat of this project can search and read them.")
                } actions: {
                    Button("Add Files...") { isPicking = true }
                        .buttonStyle(.glassProminent)
                }
            }
        }
    }

    var list: some View {
        List {
            if !viewModel.uploads.isEmpty {
                Section("Uploading") {
                    ForEach(viewModel.uploads) { upload in
                        ProjectUploadRow(upload: upload, uploads: viewModel.catalog.uploads)
                    }
                }
            }
            if !viewModel.files.isEmpty {
                Section {
                    ForEach(viewModel.files) { file in
                        ProjectFileRow(
                            file: file, isOpening: preview.loading == file.id,
                            onOpen: { preview.open(file.id, name: file.name, in: viewModel.project) },
                            onDelete: { fileToDelete = file }
                        )
                    }
                } header: {
                    if !viewModel.uploads.isEmpty { Text("In This Project") }
                } footer: {
                    Text("The chats of this project search the files when a question needs them.")
                }
            }
        }
        .refreshable { await viewModel.refresh() }
    }
}

private struct ProjectFileRow: View {
    let file: ProjectFile
    let isOpening: Bool
    let onOpen: () -> Void
    let onDelete: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Button(action: onOpen) {
                HStack(spacing: 12) {
                    ProjectRowIcon(name: file.name)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: file.name)
                            .lineLimit(2)
                            .truncationMode(.middle)
                        status
                    }
                    Spacer(minLength: 0)
                    if isOpening || file.state == .waiting || file.state == .reading {
                        ProgressView()
                            .controlSize(.small)
                            .accessibilityHidden(true)
                    }
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityHint("Opens a preview")
            Menu { actions } label: {
                Image(systemName: "ellipsis.circle")
                    .frame(minWidth: 44, minHeight: 44)
            }
            .buttonStyle(.plain)
            .fixedSize()
            .accessibilityLabel("Actions for \(file.name)")
        }
        .contextMenu { actions }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button("Delete", systemImage: "trash", action: onDelete)
                .tint(.red)
        }
    }

    @ViewBuilder
    private var status: some View {
        if file.state == .refused {
            note(Text(verbatim: file.status), symbol: "exclamationmark.triangle")
                .foregroundStyle(.red)
        } else {
            Text(verbatim: file.status)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        if let original = file.nearCopyOf {
            note(Text("Nearly the same as “\(original)”"), symbol: "doc.on.doc")
                .foregroundStyle(.secondary)
        }
    }

    // In a list a label keeps a column for its symbol, too wide for this small text.
    private func note(_ text: Text, symbol: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Image(systemName: symbol)
                .accessibilityHidden(true)
            text
        }
        .font(.caption)
    }

    @ViewBuilder
    private var actions: some View {
        Button("Open", systemImage: "eye", action: onOpen)
        Button("Delete File", systemImage: "trash", role: .destructive, action: onDelete)
    }
}

/// The symbol before the name of a file. The names below each other begin in line, with large type too.
private struct ProjectRowIcon: View {
    let name: String
    @ScaledMetric(relativeTo: .title3) private var width: CGFloat = 28

    var body: some View {
        ProjectFileIcon(name: name)
            .font(.title3)
            .foregroundStyle(.secondary)
            .frame(width: width)
    }
}

private struct ProjectUploadRow: View {
    let upload: ProjectUpload
    let uploads: ProjectUploadQueue

    var body: some View {
        HStack(spacing: 12) {
            ProjectRowIcon(name: upload.name)
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: upload.name)
                    .lineLimit(1)
                    .truncationMode(.middle)
                switch upload.state {
                case .failed(let message):
                    Text(verbatim: message)
                        .font(.caption)
                        .foregroundStyle(.red)
                    Button("Retry") { uploads.retry(upload.id) }
                        .buttonStyle(.borderless)
                case .sending(let progress):
                    ProgressView(value: progress)
                        .accessibilityLabel("Uploading")
                case .waiting, .done:
                    Text("Waiting to be uploaded...")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Button { uploads.remove(upload.id) } label: {
                Image(systemName: "xmark.circle.fill")
                    .foregroundStyle(.secondary)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Cancel the upload of \(upload.name)")
        }
    }
}

#Preview("Files unavailable") {
    ProjectFilesView(project: UUID(), catalog: ProjectCatalog())
}
