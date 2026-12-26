import Foundation
import OhbeeStage2Core
import XCTest

final class FolderNavigationTests: XCTestCase {
    func testDiscoveryFilteringNaturalSortMatchingAndBoundaries() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("ohbee-navigation-\(UUID().uuidString)")
        try FileManager.default.createDirectory(
            at: root,
            withIntermediateDirectories: true
        )
        defer { try? FileManager.default.removeItem(at: root) }

        let selected = root.appendingPathComponent("image2.JPG")
        for name in ["image10.jpg", "image1.png", "image2.JPG"] {
            try Data([0]).write(to: root.appendingPathComponent(name))
        }
        try Data([0]).write(to: root.appendingPathComponent(".hidden.jpg"))
        try Data([0]).write(to: root.appendingPathComponent("notes.txt"))

        let child = root.appendingPathComponent("child")
        try FileManager.default.createDirectory(at: child, withIntermediateDirectories: false)
        try Data([0]).write(to: child.appendingPathComponent("nested.jpg"))
        try FileManager.default.createSymbolicLink(
            at: root.appendingPathComponent("duplicate.jpg"),
            withDestinationURL: selected
        )

        let result = try await FolderNavigationService.discover(
            folderURL: root,
            selectedURL: selected
        )

        XCTAssertEqual(result.eligibleImageCount, 3)
        var snapshot = try XCTUnwrap(result.snapshot)
        XCTAssertEqual(
            snapshot.entries.map(\.filename),
            ["image1.png", "image2.JPG", "image10.jpg"]
        )
        XCTAssertEqual(snapshot.current.url, selected.standardizedFileURL)
        XCTAssertEqual(snapshot.position, 2)

        XCTAssertEqual(snapshot.selectPrevious()?.filename, "image1.png")
        XCTAssertFalse(snapshot.canNavigatePrevious)
        XCTAssertNil(snapshot.selectPrevious())

        _ = snapshot.selectNext()
        XCTAssertEqual(snapshot.selectNext()?.filename, "image10.jpg")
        XCTAssertFalse(snapshot.canNavigateNext)
        XCTAssertNil(snapshot.selectNext())

        XCTAssertEqual(snapshot.select(url: selected)?.url, selected.standardizedFileURL)
        XCTAssertEqual(snapshot.position, 2)
        XCTAssertNil(snapshot.select(url: root.appendingPathComponent("missing.jpg")))
    }

    func testCancelledDiscoveryThrowsCancellation() async throws {
        let folder = FileManager.default.temporaryDirectory
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await FolderNavigationService.discover(
                folderURL: folder,
                selectedURL: folder.appendingPathComponent("image.jpg")
            )
        }
        do {
            _ = try await task.value
            XCTFail("Cancelled folder discovery returned a result")
        } catch is CancellationError {}
    }

    func testUnmatchedSelectionDoesNotCreateFolderSession() {
        let entries = [
            NavigationEntry(
                url: URL(fileURLWithPath: "/tmp/image1.jpg"),
                filename: "image1.jpg"
            )
        ]
        XCTAssertNil(
            NavigationSnapshot(
                entries: entries,
                selectedURL: URL(fileURLWithPath: "/tmp/missing.jpg")
            )
        )
    }

    func testExactURLTakesPrecedenceOverSharedIdentity() throws {
        let identity = Data([1])
        let entries = ["original.jpg", "linked.jpg"].map {
            NavigationEntry(
                url: URL(fileURLWithPath: "/tmp/\($0)"),
                filename: $0,
                fileIdentity: identity
            )
        }
        let snapshot = try XCTUnwrap(
            NavigationSnapshot(entries: entries, selectedURL: entries[1].url, selectedIdentity: identity)
        )
        XCTAssertEqual(snapshot.current, entries[1])
        let removal = try XCTUnwrap(snapshot.removing(url: entries[1].url, fileIdentity: identity))
        XCTAssertTrue(removal.removedWasCurrent)
        XCTAssertEqual(removal.remainingEntries, [entries[0]])
        let renamedURL = URL(fileURLWithPath: "/tmp/renamed.jpg")
        let fallback = NavigationSnapshot(entries: [entries[0]], selectedURL: renamedURL, selectedIdentity: identity)
        XCTAssertEqual(fallback?.current, entries[0])
    }

    func testRemovalUsesNextThenPreviousAndKeepsNoncurrentSelection() throws {
        let entries = ["1.jpg", "2.jpg", "3.jpg"].map {
            NavigationEntry(
                url: URL(fileURLWithPath: "/tmp/\($0)"),
                filename: $0
            )
        }
        let middle = try XCTUnwrap(
            NavigationSnapshot(entries: entries, selectedURL: entries[1].url)
        )
        let middleRemoval = try XCTUnwrap(middle.removing(url: entries[1].url))
        XCTAssertTrue(middleRemoval.removedWasCurrent)
        XCTAssertEqual(middleRemoval.selectedEntry?.url, entries[2].url)

        let last = try XCTUnwrap(
            NavigationSnapshot(entries: entries, selectedURL: entries[2].url)
        )
        XCTAssertEqual(last.removing(url: entries[2].url)?.selectedEntry?.url, entries[1].url)

        let noncurrent = try XCTUnwrap(
            NavigationSnapshot(entries: entries, selectedURL: entries[1].url)
        )
        let noncurrentRemoval = try XCTUnwrap(noncurrent.removing(url: entries[0].url))
        XCTAssertFalse(noncurrentRemoval.removedWasCurrent)
        XCTAssertEqual(noncurrentRemoval.selectedEntry?.url, entries[1].url)
    }

    func testRemovingOnlyEntryProducesEmptySelection() throws {
        let entry = NavigationEntry(
            url: URL(fileURLWithPath: "/tmp/only.jpg"),
            filename: "only.jpg"
        )
        let snapshot = try XCTUnwrap(
            NavigationSnapshot(entries: [entry], selectedURL: entry.url)
        )
        let removal = try XCTUnwrap(snapshot.removing(url: entry.url))
        XCTAssertTrue(removal.removedWasCurrent)
        XCTAssertNil(removal.selectedEntry)
        XCTAssertTrue(removal.remainingEntries.isEmpty)
    }
}
