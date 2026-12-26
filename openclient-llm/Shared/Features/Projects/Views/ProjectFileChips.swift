//
//  ProjectFileChips.swift
//  openclient-llm
//
//  Created by Get-Sybers on 26/12/2026.
//  Copyright © 2026 Get-Sybers. AGPL-3.0, see LICENSE.
//

import SwiftUI

/// The files of the project that came with a message, or that an answer drew on. A tap opens one.
struct ProjectFileChips: View {
    let files: [ProjectFileReference]
    var alignment = HorizontalAlignment.leading
    @Environment(ProjectFilePreview.self) private var preview: ProjectFilePreview?
    @ScaledMetric(relativeTo: .caption) private var nameWidth: CGFloat = 200

    var body: some View {
        FlowLayout(spacing: 6, alignment: alignment) {
            ForEach(files) { file in
                Button { preview?.open(file.id, name: file.name, in: file.projectID) } label: {
                    HStack(spacing: 6) {
                        if preview?.loading == file.id {
                            ProgressView()
                                .controlSize(.mini)
                        } else {
                            ProjectFileIcon(name: file.name)
                                .foregroundStyle(.secondary)
                        }
                        Text(verbatim: file.name)
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .frame(maxWidth: min(nameWidth, 260))
                    }
                    .font(.caption)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .contentShape(.capsule)
                }
                .buttonStyle(.plain)
                .glassEffect(.regular.interactive(), in: .capsule)
                .accessibilityLabel("Project file \(file.name)")
                .accessibilityHint("Opens a preview")
            }
        }
    }
}

/// The files that an answer drew on.
struct ProjectSourcesView: View {
    let files: [ProjectFileReference]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("From the project’s files")
                .font(.caption)
                .foregroundStyle(.secondary)
            ProjectFileChips(files: files)
        }
        .padding(.vertical, 6)
    }
}

/// The files in the composer that go into the project, each with how far it is.
struct ProjectUploadChips: View {
    let project: ChatProject

    var body: some View {
        VStack(spacing: 8) {
            if let message = project.errorMessage {
                ProjectProblemView(message: message, onDismiss: project.dismissError)
                    .padding(.horizontal, 16)
            }
            if !project.uploads.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(project.uploads) { upload in
                            ProjectUploadChip(
                                upload: upload, onRetry: { project.catalog.uploads.retry(upload.id) },
                                onRemove: { project.remove(upload.id) }
                            )
                        }
                    }
                    .padding(.horizontal, 16)
                }
            }
        }
        .padding(.bottom, project.errorMessage == nil && project.uploads.isEmpty ? 0 : 8)
    }
}

struct ProjectUploadChip: View {
    let upload: ProjectUpload
    let onRetry: () -> Void
    let onRemove: () -> Void
    @ScaledMetric(relativeTo: .caption) private var textWidth: CGFloat = 200

    var body: some View {
        HStack(spacing: 6) {
            symbol
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: upload.name)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .frame(maxWidth: textWidth, alignment: .leading)
                if case .failed(let message) = upload.state {
                    Text(verbatim: message)
                        .foregroundStyle(.red)
                        .lineLimit(2)
                        .frame(maxWidth: textWidth, alignment: .leading)
                }
            }
            if case .failed = upload.state {
                Button("Retry", action: onRetry)
                    .buttonStyle(.borderless)
            }
            Button(action: onRemove) {
                Image(systemName: "xmark.circle.fill")
                    .foregroundStyle(.secondary)
#if os(iOS)
                    .frame(width: 44, height: 44)
#else
                    .frame(width: 28, height: 28)
#endif
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Remove \(upload.name) from the message")
        }
        .font(.caption)
        .padding(.leading, 10)
        .padding(.vertical, 4)
        .glassEffect(.regular, in: .rect(cornerRadius: 16))
    }

    @ViewBuilder
    private var symbol: some View {
        switch upload.state {
        case .waiting:
            ProgressView()
                .controlSize(.mini)
                .accessibilityLabel("Waiting to be uploaded...")
        case .sending(let progress):
            ProgressView(value: progress)
                .progressViewStyle(.circular)
                .controlSize(.mini)
                .accessibilityLabel("Uploading")
        case .done:
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(.green)
                .accessibilityLabel("Added to the project")
        case .failed:
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.red)
                .accessibilityLabel("Not uploaded")
        }
    }
}

#Preview("Files of a message") {
    ProjectFileChips(files: ["Garden plan.pdf", "Seeds.docx", "What the neighbours said about the fence.md"].map {
        ProjectFileReference(id: UUID(), projectID: UUID(), name: $0, size: 1)
    })
    .padding()
    .frame(width: 360)
}
