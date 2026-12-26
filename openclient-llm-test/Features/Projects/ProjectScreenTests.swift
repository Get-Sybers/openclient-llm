//
//  ProjectScreenTests.swift
//  openclient-llm-test
//
//  Created by Get-Sybers on 26/12/2026.
//  Copyright © 2026 Get-Sybers. AGPL-3.0, see LICENSE.
//

import SwiftUI
import XCTest
@testable import openclient_llm

/// Whether a screen can be drawn shows only when it is. The pictures are kept with the results of the test.
@MainActor
final class ProjectScreenTests: XCTestCase {
    func test_everyScreen_isDrawn() async throws {
        // Given
        let scene = try await windowScene()
        let nothing = try await picture(of: Color.clear, in: scene).pngData()

        for screen in ProjectScreen.allCases {
            // When
            let picture = try await picture(of: screen, in: scene)

            // Then
            XCTAssertNotEqual(picture.pngData(), nothing, screen.rawValue)
            let attachment = XCTAttachment(image: picture)
            attachment.name = screen.rawValue
            attachment.lifetime = .keepAlways
            add(attachment)
        }
    }
}

// MARK: - Helpers

private extension ProjectScreenTests {
    /// The app that hosts the tests may still be starting.
    func windowScene() async throws -> UIWindowScene {
        func find() -> UIWindowScene? {
            UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        }
        for _ in 0..<100 where find() == nil {
            try await Task.sleep(for: .milliseconds(100))
        }
        return try XCTUnwrap(find())
    }

    func picture(of view: some View, in scene: UIWindowScene) async throws -> UIImage {
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(rootView: view)
        window.isHidden = false
        defer { window.isHidden = true }
        // What a screen loads or moves when it appears is over by then.
        try await Task.sleep(for: .milliseconds(700))
        return UIGraphicsImageRenderer(bounds: window.bounds).image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
    }
}
