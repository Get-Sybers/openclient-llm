//
//  StagedProjectFileTests.swift
//  openclient-llm-test
//
//  Created by Get-Sybers on 26/12/2026.
//  Copyright © 2026 Get-Sybers. AGPL-3.0, see LICENSE.
//

import UniformTypeIdentifiers
import XCTest
@testable import openclient_llm

@MainActor
final class StagedProjectFileTests: XCTestCase {
    // MARK: - Copy

    func test_copy_file_isTheAppsOwn() async throws {
        let original = try makeFile("Pläne.txt", "Beds")
        let sut = try await StagedProjectFile.copy(of: original, maximum: 4)
        XCTAssertEqual(sut.name, "Pläne.txt")
        XCTAssertEqual(sut.size, 4)
        XCTAssertNotEqual(sut.url, original)
        XCTAssertEqual(try String(contentsOf: sut.url, encoding: .utf8), "Beds")

        sut.remove()
        XCTAssertFalse(FileManager.default.fileExists(atPath: sut.url.deletingLastPathComponent().path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: original.path))
    }

    func test_copy_whatTheServerWouldNotTake_saysWhy() async throws {
        let folder = try makeFile("a.txt").deletingLastPathComponent()
        await assertCopy(of: try makeFile("Long.txt", "12345"), throws: .tooLarge(maximum: 4))
        await assertCopy(of: try makeFile("Empty.txt", ""), throws: .emptyFile)
        await assertCopy(of: folder, throws: .isFolder)
        await assertCopy(of: folder.appending(component: "missing.txt"), throws: .unreadableFile)
    }

    func test_isPicture_onlyWhatAModelCanSee() async throws {
        for (name, isPicture) in [
            ("a.png", true), ("a.JPG", true), ("a.heic", true), ("a.svg", false), ("a.pdf", false), ("a", false)
        ] {
            let sut = try await StagedProjectFile.copy(of: makeFile(name), maximum: 100)
            XCTAssertEqual(sut.isPicture, isPicture, name)
            sut.remove()
        }
    }

    // MARK: - Drop

    func test_dropped_file_isCopiedWithItsName() async throws {
        let provider = try XCTUnwrap(NSItemProvider(contentsOf: makeFile("Plan.txt", "Beds")))
        let source = try XCTUnwrap(StagedProjectFile.dropped(provider, maximum: 100))
        let sut = try await source()
        XCTAssertEqual(sut.name, "Plan.txt")
        XCTAssertEqual(try String(contentsOf: sut.url, encoding: .utf8), "Beds")
        sut.remove()
    }

    func test_dropped_fileThatIsTooLarge_saysSo() async throws {
        let provider = try XCTUnwrap(NSItemProvider(contentsOf: makeFile("Plan.txt", "12345")))
        let source = try XCTUnwrap(StagedProjectFile.dropped(provider, maximum: 4))
        do {
            _ = try await source()
            XCTFail("Took a file that is too large")
        } catch {
            XCTAssertEqual(error as? ProjectError, .tooLarge(maximum: 4))
        }
    }

    func test_dropped_pictureTextAndLink_areLeftToTheComposer() throws {
        let picture = NSItemProvider()
        register(.png, on: picture)
        picture.suggestedName = "Photo"
        XCTAssertNil(StagedProjectFile.dropped(picture, maximum: 100))

        let text = NSItemProvider()
        register(.utf8PlainText, on: text)
        XCTAssertNil(StagedProjectFile.dropped(text, maximum: 100))

        let link = NSItemProvider()
        register(.url, on: link)
        XCTAssertNil(StagedProjectFile.dropped(link, maximum: 100))
    }

    // MARK: - Private

    private func assertCopy(of url: URL, throws expected: ProjectError, line: UInt = #line) async {
        do {
            _ = try await StagedProjectFile.copy(of: url, maximum: 4)
            XCTFail("Copied \(url.lastPathComponent)", line: line)
        } catch {
            XCTAssertEqual(error as? ProjectError, expected, line: line)
        }
    }

    private func register(_ type: UTType, on provider: NSItemProvider) {
        provider.registerDataRepresentation(forTypeIdentifier: type.identifier, visibility: .all) { deliver in
            deliver(Data("content".utf8), nil)
            return nil
        }
    }
}
