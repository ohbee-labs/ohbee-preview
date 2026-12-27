import AppKit
import Darwin
import Foundation
import ImageIO
import OhbeeStage2Core
import os

enum ImageSourcePolicy {
    static let gifType = "com.compuserve.gif"
    static let maximumGIFDimension = 16_384
    static let maximumGIFFrameCount = 10_000
    static let maximumGIFFrameCost = 64 * 1_024 * 1_024
    private static let supportedTypes: Set<String> = [
        "public.jpeg", "public.png", "public.heic", "public.heif", "public.heics",
        gifType, "public.tiff"
    ]

    static func isRegularLocalFile(_ url: URL) throws -> Bool {
        guard url.isFileURL else { return false }
        // Explicit opens may arrive through a symlink. Check the target's
        // current type without reusing metadata cached by folder discovery.
        var metadata = stat()
        guard stat(url.path, &metadata) == 0 else {
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
        }
        return metadata.st_mode & S_IFMT == S_IFREG
    }

    static func recognizedType(of source: CGImageSource) -> String? {
        CGImageSourceGetType(source) as String?
    }

    static func supports(type: String) -> Bool {
        supportedTypes.contains(type)
    }
}

struct ImageFileVersion: Sendable, Equatable {
    private let device: dev_t
    private let inode: ino_t
    private let size: off_t
    private let modifiedSeconds: Int
    private let modifiedNanoseconds: Int

    init(url: URL) throws {
        // Trash acts on the directory entry, which can be a symlink.
        var metadata = stat()
        guard lstat(url.path, &metadata) == 0 else {
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
        }
        device = metadata.st_dev
        inode = metadata.st_ino
        size = metadata.st_size
        // Metadata-only changes such as Finder tags update ctime.
        modifiedSeconds = metadata.st_mtimespec.tv_sec
        modifiedNanoseconds = metadata.st_mtimespec.tv_nsec
    }
}

struct LoadedSelectedImage: @unchecked Sendable {
    let image: NSImage
    let fileVersion: ImageFileVersion?
}

enum SelectedImageLoadError: Error, Equatable {
    case missing
    case unsupported
    case permissionDenied
    case unreadable
    case decodeFailed
    case resourceExcessive

    var userMessage: String {
        switch self {
        case .missing:
            "The image no longer exists."
        case .unsupported:
            "This file format is not supported."
        case .permissionDenied:
            "Ohbee Preview does not have permission to read this image."
        case .unreadable:
            "The image could not be read."
        case .decodeFailed:
            "The image data could not be decoded."
        case .resourceExcessive:
            "This image is too large to display safely."
        }
    }
}

struct StaticImageResourcePolicy {
    static let maximumDimension = 32_768
    static let maximumDecodedByteCost = 512 * 1_024 * 1_024

    private let dimensionLimit: Int
    private let byteLimit: Int
    private let supportsPackedComponents: Bool

    init(type: String) {
        let isGIF = type == ImageSourcePolicy.gifType
        dimensionLimit = isGIF ? ImageSourcePolicy.maximumGIFDimension : Self.maximumDimension
        byteLimit = isGIF ? ImageSourcePolicy.maximumGIFFrameCost : Self.maximumDecodedByteCost
        // Keep the conservative color estimate for formats that can expand
        // source components into a color pixel during decode.
        supportsPackedComponents = type == "public.tiff" || type == "public.png"
    }

    struct Header {
        let width: Int
        let height: Int
        let bitsPerComponent: Int
        let packedComponents: Int?

        init?(source: CGImageSource) {
            guard
                let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil)
                    as? [CFString: Any],
                let width = (properties[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue,
                let height = (properties[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue,
                width > 0,
                height > 0
            else { return nil }

            self.width = width
            self.height = height
            bitsPerComponent = (properties[kCGImagePropertyDepth] as? NSNumber)?.intValue ?? 8
            let colorModel = properties[kCGImagePropertyColorModel] as? String
            let hasAlpha = (properties[kCGImagePropertyHasAlpha] as? Bool) == true
            if colorModel == kCGImagePropertyColorModelGray as String {
                packedComponents = hasAlpha ? 2 : 1
            } else if colorModel == kCGImagePropertyColorModelRGB as String,
                      bitsPerComponent == 16, !hasAlpha {
                // ImageIO uses three 16-bit samples for opaque RGB TIFF and PNG.
                packedComponents = 3
            } else {
                packedComponents = nil
            }
        }
    }

    func accepts(width: Int, height: Int, bitsPerComponent: Int, components: Int = 4) -> Bool {
        guard width <= dimensionLimit, height <= dimensionLimit else { return false }
        guard let cost = Self.decodedByteCost(
            width: width,
            height: height,
            bitsPerComponent: bitsPerComponent,
            components: components
        ) else { return false }
        return cost <= byteLimit
    }

    func accepts(_ header: Header) -> Bool {
        let components = supportsPackedComponents ? header.packedComponents ?? 4 : 4
        return accepts(
            width: header.width,
            height: header.height,
            bitsPerComponent: header.bitsPerComponent,
            components: components
        )
    }

    func accepts(_ image: CGImage) -> Bool {
        guard
            image.width <= dimensionLimit,
            image.height <= dimensionLimit,
            let cost = Self.decodedByteCost(of: image)
        else { return false }
        return cost <= byteLimit
    }

    static func decodedByteCost(
        width: Int,
        height: Int,
        bitsPerComponent: Int = 8,
        components: Int = 4
    ) -> Int? {
        guard
            width > 0, height > 0,
            (1...32).contains(bitsPerComponent), (1...4).contains(components)
        else { return nil }
        let bytesPerPixel = ((bitsPerComponent + 7) / 8) * components
        let (pixels, pixelOverflow) = width.multipliedReportingOverflow(by: height)
        let (bytes, byteOverflow) = pixels.multipliedReportingOverflow(by: bytesPerPixel)
        guard !pixelOverflow, !byteOverflow else { return nil }
        return bytes
    }

    static func decodedByteCost(of image: CGImage) -> Int? {
        let (bytes, overflow) = image.bytesPerRow.multipliedReportingOverflow(by: image.height)
        return overflow || bytes <= 0 ? nil : bytes
    }
}

final class SelectedImageDecodeQueue: Sendable {
    private let workers: OperationQueue = {
        let queue = OperationQueue()
        queue.name = "com.ohbee.preview.selected-image"
        queue.qualityOfService = .userInitiated
        queue.maxConcurrentOperationCount = 2
        return queue
    }()

    // Blocking file I/O occupies one slot until it returns, even if cancelled.
    func run<Value: Sendable>(
        _ work: @escaping @Sendable (_ checkCancellation: () throws -> Void) throws -> Value
    ) async throws -> Value {
        try Task.checkCancellation()
        let result = OSAllocatedUnfairLock<Result<Value, Error>?>(initialState: nil)
        let operation = BlockOperation()
        operation.addExecutionBlock { [weak operation] in
            guard let operation else { return }
            let checkCancellation = {
                if operation.isCancelled { throw CancellationError() }
            }
            let outcome = Result {
                try checkCancellation()
                let value = try work(checkCancellation)
                try checkCancellation()
                return value
            }
            result.withLock { $0 = outcome }
        }

        let value: Value = try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                operation.completionBlock = {
                    let outcome = result.withLock { $0 } ?? .failure(CancellationError())
                    continuation.resume(with: outcome)
                }
                workers.addOperation(operation)
            }
        } onCancel: {
            operation.cancel()
        }
        try Task.checkCancellation()
        return value
    }
}

enum SelectedImageLoader {
    private static let decodeQueue = SelectedImageDecodeQueue()

    private static func hasNoReadPermissionBits(_ url: URL) -> Bool {
        guard
            let attributes = try? FileManager.default.attributesOfItem(
                atPath: url.path
            ),
            let permissions = attributes[.posixPermissions] as? NSNumber
        else {
            return false
        }
        return permissions.intValue & 0o444 == 0
    }

    static func load(url: URL) async throws -> LoadedSelectedImage {
        try await decodeQueue.run { checkCancellation in
            try decode(url: url, checkCancellation: checkCancellation)
        }
    }

    private static func decode(
        url: URL,
        checkCancellation: () throws -> Void
    ) throws -> LoadedSelectedImage {
        try autoreleasepool {
            let didStart = url.startAccessingSecurityScopedResource()
            defer {
                if didStart {
                    url.stopAccessingSecurityScopedResource()
                }
            }

            try checkCancellation()
            guard SupportedImageFormat.supports(url) else {
                throw SelectedImageLoadError.unsupported
            }
            guard FileManager.default.fileExists(atPath: url.path) else {
                throw SelectedImageLoadError.missing
            }
            if Self.hasNoReadPermissionBits(url) {
                throw SelectedImageLoadError.permissionDenied
            }
            do {
                guard try ImageSourcePolicy.isRegularLocalFile(url) else {
                    throw SelectedImageLoadError.unreadable
                }
                let handle = try FileHandle(forReadingFrom: url)
                try? handle.close()
            } catch {
                let nsError = error as NSError
                let isPermissionError =
                    (nsError.domain == NSCocoaErrorDomain
                        && nsError.code == NSFileReadNoPermissionError)
                    || (nsError.domain == NSPOSIXErrorDomain
                        && (nsError.code == EACCES || nsError.code == EPERM))
                if isPermissionError {
                    throw SelectedImageLoadError.permissionDenied
                }
                throw SelectedImageLoadError.unreadable
            }
            try checkCancellation()
            let originalVersion = try? ImageFileVersion(url: url)
            guard
                let source = CGImageSourceCreateWithURL(url as CFURL, nil)
            else {
                throw SelectedImageLoadError.decodeFailed
            }
            guard let type = ImageSourcePolicy.recognizedType(of: source) else {
                throw SelectedImageLoadError.decodeFailed
            }
            guard ImageSourcePolicy.supports(type: type) else {
                throw SelectedImageLoadError.unsupported
            }
            guard let header = StaticImageResourcePolicy.Header(source: source) else {
                throw SelectedImageLoadError.decodeFailed
            }
            let resourcePolicy = StaticImageResourcePolicy(type: type)
            guard resourcePolicy.accepts(header) else {
                throw SelectedImageLoadError.resourceExcessive
            }
            let isGIF = type == ImageSourcePolicy.gifType
            if isGIF, CGImageSourceGetCount(source) > ImageSourcePolicy.maximumGIFFrameCount {
                throw SelectedImageLoadError.resourceExcessive
            }
            try checkCancellation()
            guard
                let cgImage = CGImageSourceCreateImageAtIndex(
                    source,
                    0,
                    [kCGImageSourceShouldCacheImmediately: true] as CFDictionary
                )
            else {
                throw SelectedImageLoadError.decodeFailed
            }
            guard resourcePolicy.accepts(cgImage) else {
                throw SelectedImageLoadError.resourceExcessive
            }
            let image = NSImage(
                cgImage: cgImage,
                size: NSSize(width: cgImage.width, height: cgImage.height)
            )
            let finalVersion = try? ImageFileVersion(url: url)
            try checkCancellation()
            return LoadedSelectedImage(
                image: image,
                fileVersion: originalVersion == finalVersion ? originalVersion : nil
            )
        }
    }
}

struct ParentAccessAssessment: Sendable {
    let parentURL: URL
    let canEnumerate: Bool
    let canReadRepresentativeSibling: Bool
    let failure: FolderAccessAssessmentFailure?
}

struct FolderAccessAssessmentFailure: Error, Sendable {
    let domain: String
    let code: Int
}

enum ParentAccessAssessor {
    static func assess(selectedURL: URL) async throws -> ParentAccessAssessment {
        try Task.checkCancellation()
        let probe = Task.detached(priority: .utility) {
            try Task.checkCancellation()
            let didStart = selectedURL.startAccessingSecurityScopedResource()
            defer {
                if didStart {
                    selectedURL.stopAccessingSecurityScopedResource()
                }
            }

            let parent = selectedURL.deletingLastPathComponent()
            let selection = selectedURL.standardizedFileURL
            var enumerationError: NSError?
            guard let enumerator = FileManager.default.enumerator(
                at: parent,
                includingPropertiesForKeys: [.isRegularFileKey],
                options: [.skipsSubdirectoryDescendants, .skipsHiddenFiles],
                errorHandler: { _, error in
                    enumerationError = error as NSError
                    return false
                }
            ) else {
                return ParentAccessAssessment(
                    parentURL: parent,
                    canEnumerate: false,
                    canReadRepresentativeSibling: false,
                    failure: FolderAccessAssessmentFailure(
                        domain: NSCocoaErrorDomain,
                        code: NSFileReadNoPermissionError
                    )
                )
            }

            var firstSiblingFailure: NSError?
            while true {
                try Task.checkCancellation()
                guard let candidate = autoreleasepool(invoking: { enumerator.nextObject() as? URL }) else { break }
                guard
                    SupportedImageFormat.supports(candidate),
                    candidate.standardizedFileURL != selection
                else { continue }
                do {
                    let values = try candidate.resourceValues(forKeys: [.isRegularFileKey])
                    guard values.isRegularFile == true else { continue }
                    let handle = try FileHandle(forReadingFrom: candidate)
                    defer { try? handle.close() }
                    _ = try handle.read(upToCount: 1)
                    return ParentAccessAssessment(
                        parentURL: parent,
                        canEnumerate: true,
                        canReadRepresentativeSibling: true,
                        failure: nil
                    )
                } catch {
                    if firstSiblingFailure == nil {
                        firstSiblingFailure = error as NSError
                    }
                }
            }

            if let enumerationError {
                return ParentAccessAssessment(
                    parentURL: parent,
                    canEnumerate: false,
                    canReadRepresentativeSibling: false,
                    failure: FolderAccessAssessmentFailure(
                        domain: enumerationError.domain,
                        code: enumerationError.code
                    )
                )
            }
            if let firstSiblingFailure {
                return ParentAccessAssessment(
                    parentURL: parent,
                    canEnumerate: true,
                    canReadRepresentativeSibling: false,
                    failure: FolderAccessAssessmentFailure(
                        domain: firstSiblingFailure.domain,
                        code: firstSiblingFailure.code
                    )
                )
            }
            return ParentAccessAssessment(
                parentURL: parent,
                canEnumerate: true,
                canReadRepresentativeSibling: true,
                failure: nil
            )
        }
        return try await withTaskCancellationHandler {
            try await probe.value
        } onCancel: {
            probe.cancel()
        }
    }
}
