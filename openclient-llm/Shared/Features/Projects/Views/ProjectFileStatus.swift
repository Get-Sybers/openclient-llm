//
//  ProjectFileStatus.swift
//  openclient-llm
//
//  Created by Get-Sybers on 26/12/2026.
//  Copyright © 2026 Get-Sybers. AGPL-3.0, see LICENSE.
//

import SwiftUI
import UniformTypeIdentifiers

extension ProjectFile {
    /// How far the server is with the file, or how large it is once there is nothing left to wait for.
    var status: String {
        switch state {
        case .waiting:
            String(localized: "Waiting to be read...")
        case .reading:
            String(localized: "Being read...")
        case .refused:
            reason.map(ProjectError.sentence) ?? String(localized: "The server could not read this file.")
        case .ready where vectorsDue > 0:
            String(localized: "Can be searched. Parts that are also found by their meaning: \(vectors) of \(pieces)")
        case .ready:
            "\(size.formatted(.byteCount(style: .file))) · \(uploaded.formatted(date: .abbreviated, time: .omitted))"
        }
    }
}

/// The symbol that stands for a kind of file, which its name tells.
struct ProjectFileIcon: View {
    let name: String

    var body: some View {
        Image(systemName: symbol)
            .accessibilityHidden(true)
    }

    private var symbol: String {
        guard let type = UTType(filenameExtension: (name as NSString).pathExtension) else { return "doc" }
        let symbols: [(UTType, String)] = [
            (.pdf, "doc.richtext"), (.spreadsheet, "tablecells"), (.presentation, "rectangle.on.rectangle"),
            (.commaSeparatedText, "tablecells"), (.sourceCode, "chevron.left.forwardslash.chevron.right"),
            (.image, "photo"), (.text, "doc.text")
        ]
        return symbols.first { type.conforms(to: $0.0) }?.1 ?? "doc"
    }
}

/// Says what went wrong, until the user closes it.
struct ProjectProblemView: View {
    let message: String
    let onDismiss: () -> Void

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Label { Text(verbatim: message) } icon: { Image(systemName: "exclamationmark.triangle") }
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Button("Dismiss", action: onDismiss)
        }
        .padding(12)
        .background(.background.secondary, in: .rect(cornerRadius: 16))
    }
}
