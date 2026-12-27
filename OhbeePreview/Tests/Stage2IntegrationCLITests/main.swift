import AppKit
import Darwin
import Foundation
import ImageIO
import OhbeeStage2Core
import UniformTypeIdentifiers

enum IntegrationTestFailure: Error {
    case expectation(String)
}

private func expect(_ condition: @autoclosure () -> Bool, _ message: String) throws {
    guard condition() else { throw IntegrationTestFailure.expectation(message) }
}

private func makeImage(
    at url: URL,
    type: NSBitmapImageRep.FileType
) throws {
    guard let bitmap = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: 4,
        pixelsHigh: 4,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    ) else {
        throw IntegrationTestFailure.expectation("Could not create image fixture")
    }
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
    NSColor.systemOrange.setFill()
    NSRect(x: 0, y: 0, width: 4, height: 4).fill()
    NSGraphicsContext.restoreGraphicsState()

    guard let data = bitmap.representation(using: type, properties: [:]) else {
        throw IntegrationTestFailure.expectation(
            "Could not encode \(url.pathExtension) fixture"
        )
    }
    try data.write(to: url)
}

private func makeHEIC(at url: URL) -> Bool {
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    guard
        let context = CGContext(
            data: nil,
            width: 4,
            height: 4,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ),
        let image = context.makeImage(),
        let destination = CGImageDestinationCreateWithURL(
            url as CFURL,
            UTType.heic.identifier as CFString,
            1,
            nil
        )
    else {
        return false
    }
    CGImageDestinationAddImage(destination, image, nil)
    let succeeded = CGImageDestinationFinalize(destination)
    if !succeeded {
        try? FileManager.default.removeItem(at: url)
    }
    return succeeded
}

private func makeOversizedPNG(at url: URL) throws {
    let width = StaticImageResourcePolicy.maximumDimension + 1
    let rowBytes = width * 4
    guard
        let provider = CGDataProvider(data: Data(count: rowBytes) as CFData),
        let image = CGImage(
            width: width, height: 1,
            bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: rowBytes,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
            provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent
        ),
        let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)
    else { throw IntegrationTestFailure.expectation("Could not create wide PNG fixture") }
    CGImageDestinationAddImage(destination, image, nil)
    try expect(CGImageDestinationFinalize(destination), "Could not encode wide PNG fixture")
}

private actor DisplayRecorder {
    private(set) var displayedURL: URL?
    private(set) var cancellationCount = 0
    private(set) var staleRejectionCount = 0

    func display(_ url: URL) {
        displayedURL = url
    }

    func cancelled() {
        cancellationCount += 1
    }

    func stale() {
        staleRejectionCount += 1
    }
}

private func loadAfterDelay(
    url: URL,
    delay: Duration,
    request: OpenRequest,
    coordinator: OpenRequestCoordinator,
    recorder: DisplayRecorder
) async {
    do {
        try await Task.sleep(for: delay)
        _ = try await SelectedImageLoader.load(url: url)
        if await coordinator.isCurrent(request), !Task.isCancelled {
            await recorder.display(url)
        } else {
            await recorder.stale()
        }
    } catch is CancellationError {
        await recorder.cancelled()
    } catch {
        await recorder.stale()
    }
}

private func expectLoadError(
    _ expected: SelectedImageLoadError,
    url: URL
) async throws {
    do {
        _ = try await SelectedImageLoader.load(url: url)
        throw IntegrationTestFailure.expectation(
            "Expected \(expected) for \(url.pathExtension)"
        )
    } catch let error as SelectedImageLoadError {
        try expect(error == expected, "Received \(error), expected \(expected)")
    }
}

private func testDecodeCanPassBlockedRequest() async throws {
    let queue = SelectedImageDecodeQueue()
    let (started, signalStarted) = AsyncStream<Void>.makeStream()
    let releaseBlockedDecode = DispatchSemaphore(value: 0)
    let blocked = Task {
        try await queue.run { checkCancellation in
            signalStarted.yield(())
            signalStarted.finish()
            guard releaseBlockedDecode.wait(timeout: .now() + 5) == .success else {
                throw IntegrationTestFailure.expectation("Latest decode waited for a blocked request")
            }
            try checkCancellation()
        }
    }
    for await _ in started { break }
    blocked.cancel()
    do {
        let latest = try await queue.run { _ in 42 }
        try expect(latest == 42, "The latest decode did not complete")
    } catch {
        releaseBlockedDecode.signal()
        throw error
    }
    releaseBlockedDecode.signal()
    do {
        try await blocked.value
        throw IntegrationTestFailure.expectation("Cancelled decode published a result")
    } catch is CancellationError {}
}

@main
enum Stage2IntegrationCLITests {
    static func main() async throws {
        try await testDecodeCanPassBlockedRequest()
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("ohbee-milestone1-\(UUID().uuidString)")
        try FileManager.default.createDirectory(
            at: root,
            withIntermediateDirectories: true
        )
        defer { try? FileManager.default.removeItem(at: root) }

        let image1 = root.appendingPathComponent("image1.png")
        let image2 = root.appendingPathComponent("image2.jpg")
        let image10 = root.appendingPathComponent("image10.tiff")
        try makeImage(at: image1, type: .png)
        try makeImage(at: image2, type: .jpeg)
        try makeImage(at: image10, type: .tiff)
        try makeImage(at: root.appendingPathComponent("first.gif"), type: .gif)
        let heicFixtureAvailable = makeHEIC(
            at: root.appendingPathComponent("still.heic")
        )
        let heifFixtureAvailable = makeHEIC(
            at: root.appendingPathComponent("still.heif")
        )
        try Data("unsupported".utf8).write(to: root.appendingPathComponent("notes.txt"))

        let clock = ContinuousClock()
        let displayStart = clock.now
        let displayTask = Task {
            try await SelectedImageLoader.load(url: image2)
        }
        let discoveryTask = Task {
            try await Task.sleep(for: .milliseconds(100))
            return try await FolderNavigationService.discover(
                folderURL: root,
                selectedURL: image2
            )
        }

        let cancelledDecode = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await SelectedImageLoader.load(url: image2)
        }
        do {
            _ = try await cancelledDecode.value
            throw IntegrationTestFailure.expectation("Cancelled selected image still decoded")
        } catch is CancellationError {
            // Cancellation must reach the decoder itself.
        }

        let initiallyLoaded = try await displayTask.value
        let selectedImageDuration = displayStart.duration(to: clock.now)
        try expect(
            initiallyLoaded.image.tiffRepresentation != nil,
            "Selected image did not display independently of discovery"
        )
        let discovered = try await discoveryTask.value
        guard var snapshot = discovered.snapshot else {
            throw IntegrationTestFailure.expectation("Selected image was not matched")
        }
        try expect(
            snapshot.entries.map(\.filename).contains("notes.txt") == false,
            "Unsupported file entered navigation"
        )

        while snapshot.canNavigatePrevious {
            _ = snapshot.selectPrevious()
        }
        try expect(snapshot.selectPrevious() == nil, "Previous wrapped at boundary")
        while snapshot.canNavigateNext {
            _ = snapshot.selectNext()
        }
        try expect(snapshot.selectNext() == nil, "Next wrapped at boundary")

        for entry in snapshot.entries {
            let loaded = try await SelectedImageLoader.load(url: entry.url)
            try expect(
                loaded.image.tiffRepresentation != nil,
                "Supported fixture did not decode: \(entry.filename)"
            )
        }

        let disguisedBMP = root.appendingPathComponent("disguised.png")
        try makeImage(at: disguisedBMP, type: .bmp)
        try await expectLoadError(.unsupported, url: disguisedBMP)
        let linkedImage = root.appendingPathComponent("linked.png")
        try FileManager.default.createSymbolicLink(at: linkedImage, withDestinationURL: image1)
        _ = try await SelectedImageLoader.load(url: linkedImage)
        let pipe = root.appendingPathComponent("pipe.png")
        try expect(mkfifo(pipe.path, 0o600) == 0, "Could not create FIFO fixture")
        try await expectLoadError(.unreadable, url: pipe)
        if let remoteURL = URL(string: "https://example.invalid/image.png") {
            try await expectLoadError(.unsupported, url: remoteURL)
        }

        let corrupt = root.appendingPathComponent("corrupt.png")
        try Data("not image data".utf8).write(to: corrupt)
        try await expectLoadError(.decodeFailed, url: corrupt)
        try await expectLoadError(
            .missing,
            url: root.appendingPathComponent("missing.jpg")
        )
        try await expectLoadError(
            .unsupported,
            url: root.appendingPathComponent("unsupported.raw")
        )
        let denied = root.appendingPathComponent("denied.png")
        try makeImage(at: denied, type: .png)
        try FileManager.default.setAttributes(
            [.posixPermissions: 0],
            ofItemAtPath: denied.path
        )
        try await expectLoadError(.permissionDenied, url: denied)

        let oversized = root.appendingPathComponent("wide.png")
        try makeOversizedPNG(at: oversized)
        try await expectLoadError(.resourceExcessive, url: oversized)

        let fixtures = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Fixtures", isDirectory: true)
        // These solid synthetic images fit the budget without color padding.
        for name in ["gray16-9000.tiff", "rgb16-9000.tiff", "rgb16-9000.png"] {
            let loaded = try await SelectedImageLoader.load(url: fixtures.appendingPathComponent(name))
            try expect(
                loaded.image.size == NSSize(width: 9_000, height: 9_000),
                "Incorrect decoded size for \(name)"
            )
        }
        for name in ["rgb8.png", "rgb16-alpha.png"] {
            let url = fixtures.appendingPathComponent(name)
            guard
                let source = CGImageSourceCreateWithURL(url as CFURL, nil),
                let header = StaticImageResourcePolicy.Header(source: source)
            else { throw IntegrationTestFailure.expectation("Invalid PNG fixture \(name)") }
            try expect(header.packedComponents == nil, "Four-component budget was reduced for \(name)")
        }

        if (CGImageSourceCopyTypeIdentifiers() as? [String])?.contains("public.heics") == true {
            let sequenceURL = fixtures.appendingPathComponent("two-frame.heic")
            guard
                let source = CGImageSourceCreateWithURL(sequenceURL as CFURL, nil),
                CGImageSourceGetType(source) as String? == "public.heics",
                CGImageSourceGetCount(source) == 2
            else { throw IntegrationTestFailure.expectation("Invalid HEIC sequence fixture") }
            let sequence = try await SelectedImageLoader.load(url: sequenceURL)
            try expect(sequence.image.size == NSSize(width: 64, height: 64), "HEIC sequence failed to load")
        } else {
            print("SKIP: HEIC sequence fixture; system ImageIO decoder unavailable")
        }

        let policy = StaticImageResourcePolicy(type: "public.png")
        try expect(
            policy.accepts(width: 6_000, height: 4_000, bitsPerComponent: 8),
            "24-megapixel still exceeds the byte budget"
        )
        try expect(
            !policy.accepts(width: 50_000, height: 10, bitsPerComponent: 8),
            "Excessive image dimension was accepted"
        )
        let standardCosts = StaticImageResourcePolicy.decodedByteCost(width: 10_000, height: 10_000)
        let highDepthCosts = StaticImageResourcePolicy.decodedByteCost(
            width: 10_000, height: 10_000, bitsPerComponent: 16
        )
        try expect(
            standardCosts == 400_000_000 && highDepthCosts == 800_000_000,
            "High-bit-depth estimate did not account for wider components"
        )
        try expect(
            policy.accepts(width: 10_000, height: 10_000, bitsPerComponent: 8)
                && !policy.accepts(width: 10_000, height: 10_000, bitsPerComponent: 16)
                && StaticImageResourcePolicy.decodedByteCost(width: Int.max, height: 2) == nil,
            "Decoded cost accepted a budget overflow"
        )

        let coordinator = OpenRequestCoordinator()
        let recorder = DisplayRecorder()
        let older = await coordinator.begin(url: image1)
        let olderTask = Task {
            await loadAfterDelay(
                url: image1,
                delay: .milliseconds(200),
                request: older,
                coordinator: coordinator,
                recorder: recorder
            )
        }
        let newer = await coordinator.begin(url: image10)
        olderTask.cancel()
        let newerTask = Task {
            await loadAfterDelay(
                url: image10,
                delay: .milliseconds(10),
                request: newer,
                coordinator: coordinator,
                recorder: recorder
            )
        }
        await olderTask.value
        await newerTask.value
        let finalDisplayedURL = await recorder.displayedURL
        let cancelledCount = await recorder.cancellationCount
        try expect(finalDisplayedURL == image10, "Latest navigation did not win")
        try expect(cancelledCount == 1, "Obsolete decode was not cancelled")

        do {
            _ = try await FolderNavigationService.discover(
                folderURL: root.appendingPathComponent("unavailable"),
                selectedURL: image2
            )
            throw IntegrationTestFailure.expectation("Missing folder discovery succeeded")
        } catch let error as IntegrationTestFailure {
            throw error
        } catch {
            try expect(
                initiallyLoaded.image.tiffRepresentation != nil,
                "Folder failure discarded the opened image"
            )
        }

        let abandonedAssessment = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await ParentAccessAssessor.assess(selectedURL: image2)
        }
        do {
            _ = try await abandonedAssessment.value
            throw IntegrationTestFailure.expectation("Cancelled parent assessment enumerated the folder")
        } catch is CancellationError {}

        let permissionState = ImageSessionState(selectedURL: image2)
        try expect(
            permissionState.authorization == .notAssessed,
            "Image session began with unexpected authorization"
        )
        let granted = try await FolderNavigationService.discover(
            folderURL: root,
            selectedURL: image2
        )
        try expect(granted.snapshot != nil, "Granted folder did not enable navigation")

        if !heicFixtureAvailable || !heifFixtureAvailable {
            print("SKIP: HEIC/HEIF decode fixtures; system ImageIO encoder unavailable")
        }
        print(
            """
            METRIC: selectedDecode=\(selectedImageDuration) \
            enumeration=\(discovered.enumerationDuration) \
            sort=\(discovered.sortingDuration) \
            match=\(discovered.matchingDuration) \
            eligible=\(discovered.eligibleImageCount)
            """
        )
        print("PASS: Folder Navigation MVP and static-resource checks")
    }
}
