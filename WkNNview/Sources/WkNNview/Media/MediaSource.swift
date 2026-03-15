import Foundation
import AppKit
import UniformTypeIdentifiers

/// Manages detachable media sources (USB, external drives, network volumes).
class MediaSource: ObservableObject {
    @Published private(set) var sources: [MediaVolume] = []
    @Published private(set) var isScanning = false

    private var observer: NSObjectProtocol?
    private let fileManager = FileManager.default

    /// Shared instance.
    static let shared = MediaSource()

    private init() {
        setupObservers()
        scan()
    }

    deinit {
        if let observer = observer {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    private func setupObservers() {
        // Listen for volume mount/unmount events
        observer = NotificationCenter.default.addObserver(
            forName: NSWorkspace.didMountNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.scan()
        }

        NotificationCenter.default.addObserver(
            forName: NSWorkspace.didUnmountNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.scan()
        }
    }

    /// Scan for available media sources.
    func scan() {
        isScanning = true

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self = self else { return }

            var volumes: [MediaVolume] = []

            // Get mounted volumes
            let mountedURLs = self.fileManager.mountedVolumeURLs(
                includingResourceValuesForKeys: [
                    .volumeNameKey,
                    .volumeTotalCapacityKey,
                    .volumeAvailableCapacityKey,
                    .isRemovableKey,
                    .isEjectableKey,
                    .volumeIsInternalKey
                ],
                options: [.skipHiddenVolumes]
            ) ?? []

            for url in mountedURLs {
                guard let resourceValues = try? url.resourceValues(forKeys: [
                    .volumeNameKey,
                    .volumeTotalCapacityKey,
                    .volumeAvailableCapacityKey,
                    .isRemovableKey,
                    .isEjectableKey,
                    .volumeIsInternalKey
                ]) else {
                    continue
                }

                let volume = MediaVolume(
                    name: resourceValues.volumeName ?? "Untitled",
                    path: url.path,
                    url: url,
                    totalCapacity: resourceValues.volumeTotalCapacity ?? 0,
                    availableCapacity: resourceValues.volumeAvailableCapacity ?? 0,
                    isRemovable: resourceValues.isRemovable ?? false,
                    isEjectable: resourceValues.isEjectable ?? false,
                    isInternal: resourceValues.volumeIsInternal ?? false
                )

                volumes.append(volume)
            }

            DispatchQueue.main.async {
                self.sources = volumes
                self.isScanning = false
            }
        }
    }

    /// Eject a volume.
    func eject(_ volume: MediaVolume) async throws {
        guard volume.isEjectable else {
            throw MediaError.notEjectable
        }

        try await withCheckedThrowingContinuation { continuation in
            NSWorkspace.shared.unmountAndEjectDevice(
                at: volume.url,
                completionHandler: { success, error in
                    if let error = error {
                        continuation.resume(throwing: error)
                    } else if success {
                        continuation.resume()
                        self.scan() // Refresh list
                    } else {
                        continuation.resume(throwing: MediaError.ejectFailed)
                    }
                }
            )
        }
    }

    /// Get files from a volume.
    func getFiles(in volume: MediaVolume, extensions: [String] = []) async throws -> [MediaFile] {
        let url = volume.url

        let enumerator = fileManager.enumerator(
            at: url,
            includingPropertiesForKeys: [
                .nameKey,
                .contentModificationDateKey,
                .fileSizeKey,
                .typeIdentifierKey,
                .isDirectoryKey
            ],
            options: [.skipsHiddenFiles, .skipsPackageDescendants]
        )

        var files: [MediaFile] = []

        while let fileURL = enumerator?.nextObject() as? URL {
            guard let resourceValues = try? fileURL.resourceValues(forKeys: [
                .nameKey,
                .contentModificationDateKey,
                .fileSizeKey,
                .typeIdentifierKey,
                .isDirectoryKey
            ]) else {
                continue
            }

            // Skip directories
            if resourceValues.isDirectory == true {
                continue
            }

            // Filter by extension if specified
            if !extensions.isEmpty {
                let fileExt = fileURL.pathExtension.lowercased()
                if !extensions.contains(fileExt) {
                    continue
                }
            }

            let file = MediaFile(
                name: resourceValues.name ?? fileURL.lastPathComponent,
                path: fileURL.path,
                url: fileURL,
                size: resourceValues.fileSize ?? 0,
                modifiedDate: resourceValues.contentModificationDate,
                typeIdentifier: resourceValues.typeIdentifier,
                volumeName: volume.name
            )

            files.append(file)
        }

        return files
    }

    /// Watch a folder for changes.
    func watchFolder(_ url: URL, handler: @escaping (URL) -> Void) throws -> FolderWatcher {
        return try FolderWatcher(url: url, handler: handler)
    }
}

/// Media volume representation.
struct MediaVolume: Identifiable, Hashable {
    let id = UUID()
    let name: String
    let path: String
    let url: URL
    let totalCapacity: Int
    let availableCapacity: Int
    let isRemovable: Bool
    let isEjectable: Bool
    let isInternal: Bool

    var usedCapacity: Int {
        return totalCapacity - availableCapacity
    }

    var usagePercent: Double {
        guard totalCapacity > 0 else { return 0 }
        return Double(usedCapacity) / Double(totalCapacity) * 100
    }

    var formattedTotal: String {
        ByteCountFormatter.string(fromByteCount: Int64(totalCapacity), countStyle: .file)
    }

    var formattedAvailable: String {
        ByteCountFormatter.string(fromByteCount: Int64(availableCapacity), countStyle: .file)
    }

    var icon: String {
        if isInternal {
            return "internaldrive"
        } else if isRemovable {
            return "externaldrive"
        } else {
            return "network"
        }
    }
}

/// Media file representation.
struct MediaFile: Identifiable, Hashable {
    let id = UUID()
    let name: String
    let path: String
    let url: URL
    let size: Int
    let modifiedDate: Date?
    let typeIdentifier: String?
    let volumeName: String

    var formattedSize: String {
        ByteCountFormatter.string(fromByteCount: Int64(size), countStyle: .file)
    }

    var fileExtension: String {
        return (url.pathExtension as NSString).lowercased
    }

    var icon: String {
        // Map common UTI types to SF Symbols
        guard let uti = typeIdentifier else { return "doc" }

        if UTType(filenameExtension: fileExtension)?.conforms(to: .image) == true {
            return "photo"
        } else if UTType(filenameExtension: fileExtension)?.conforms(to: .movie) == true {
            return "film"
        } else if UTType(filenameExtension: fileExtension)?.conforms(to: .audio) == true {
            return "music.note"
        } else if UTType(filenameExtension: fileExtension)?.conforms(to: .pdf) == true {
            return "doc.richtext"
        } else if UTType(filenameExtension: fileExtension)?.conforms(to: .text) == true {
            return "doc.text"
        } else {
            return "doc"
        }
    }
}

/// Media errors.
enum MediaError: Error, LocalizedError {
    case notEjectable
    case ejectFailed
    case volumeNotFound
    case fileNotFound

    var errorDescription: String? {
        switch self {
        case .notEjectable:
            return "This volume cannot be ejected"
        case .ejectFailed:
            return "Failed to eject volume"
        case .volumeNotFound:
            return "Volume not found"
        case .fileNotFound:
            return "File not found"
        }
    }
}

/// Folder watcher using File System Events.
class FolderWatcher {
    private var stream: FSEventStreamRef?
    private let url: URL

    init(url: URL, handler: @escaping (URL) -> Void) throws {
        self.url = url

        var context = FSEventStreamContext(
            version: 0,
            info: Unmanaged.passUnretained(handler as AnyObject).toOpaque(),
            retain: { info in
                Unmanaged<AnyObject>.fromOpaque(info!).retain()
            },
            release: { info in
                Unmanaged<AnyObject>.fromOpaque(info!).release()
            },
            copyDescription: { info in
                Unmanaged<AnyObject>.fromOpaque(info!).takeUnretainedValue() as CFString
            }
        )

        let callback: FSEventStreamCallback = { _, clientCallbackInfo, _, eventPaths, _, _ in
            guard let clientCallbackInfo = clientCallbackInfo,
                  let paths = eventPaths?.load(as: NSArray.self) as? [String] else {
                return
            }

            let handler = Unmanaged<AnyObject>.fromOpaque(clientCallbackInfo).takeUnretainedValue() as? (URL) -> Void

            for path in paths {
                handler?(URL(fileURLWithPath: path))
            }
        }

        stream = FSEventStreamCreate(
            kCFAllocatorDefault,
            callback,
            &context,
            [url.path] as CFArray,
            FSEventStreamEventId(kFSEventStreamEventIdSinceNow),
            1.0,
            UInt32(kFSEventStreamCreateFlagFileEvents)
        )

        guard let stream = stream else {
            throw NSError(domain: "FolderWatcher", code: -1, userInfo: [NSLocalizedDescriptionKey: "Failed to create stream"])
        }

        FSEventStreamScheduleWithRunLoop(stream, CFRunLoopGetCurrent(), CFRunLoopMode.defaultMode.rawValue)
        FSEventStreamStart(stream)
    }

    deinit {
        if let stream = stream {
            FSEventStreamStop(stream)
            FSEventStreamInvalidate(stream)
            FSEventStreamRelease(stream)
        }
    }
}
