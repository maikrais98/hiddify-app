//
//  FilePath.swift
//  SingBoxPacketTunnel
//
//  Created by GFWFighter on 7/25/1402 AP.
//

import CoreFoundation
import Darwin
import Foundation

public enum FilePath {
    public static let packageName = {
        Bundle.main.infoDictionary?["BASE_BUNDLE_IDENTIFIER"] as? String ?? "unknown"
    }()
}

public extension FilePath {
    static let groupName = "group.\(packageName)"

    internal static let appGroupDirectory = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: FilePath.groupName)

    static let sharedDirectory = appGroupDirectory!

    static let cacheDirectory = sharedDirectory
        .appendingPathComponent("Library", isDirectory: true)
        .appendingPathComponent("Caches", isDirectory: true)

    /// In Library/Application Support, which iOS keeps: it empties Library/Caches when storage runs
    /// low, and the profiles' configs in here are their only copy. With them gone, no profile could
    /// connect until the app was installed again (#2548).
    static let workingDirectory = sharedDirectory
        .appendingPathComponent("Library", isDirectory: true)
        .appendingPathComponent("Application Support", isDirectory: true)
        .appendingPathComponent("Working", isDirectory: true)

    /// Where the working directory was before (#2548).
    private static let cachesWorkingDirectory = cacheDirectory.appendingPathComponent("Working", isDirectory: true)

    /// Creates the working directory, moving the old one out of Library/Caches the first time. The
    /// app and the packet tunnel both call it; whichever comes second finds the move done.
    static func prepareWorkingDirectory() {
        let fileManager = FileManager.default
        if fileManager.fileExists(atPath: cachesWorkingDirectory.path) {
            if !fileManager.fileExists(atPath: workingDirectory.path) {
                try? fileManager.createDirectory(
                    at: workingDirectory.deletingLastPathComponent(),
                    withIntermediateDirectories: true
                )
                try? fileManager.moveItem(at: cachesWorkingDirectory, to: workingDirectory)
            }
            // What is still in the old directory is moved item by item: the move above can fail
            // (the other process moving it at the same time, a file in use), and the new directory
            // made below then stopped any later move, leaving the profiles in Library/Caches.
            moveRemainingItems(from: cachesWorkingDirectory, to: workingDirectory, fileManager: fileManager)
        }
        try? fileManager.createDirectory(at: workingDirectory, withIntermediateDirectories: true)
        // as in Library/Caches, not part of a device backup: it holds rule sets and caches too
        var directory = workingDirectory
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? directory.setResourceValues(values)
    }

    /// Moves what [source] still holds into [destination], into its folders too, keeping what is
    /// there already, and removes [source] once it is empty.
    private static func moveRemainingItems(from source: URL, to destination: URL, fileManager: FileManager) {
        guard fileManager.fileExists(atPath: source.path) else { return }
        try? fileManager.createDirectory(at: destination, withIntermediateDirectories: true)
        let items = (try? fileManager.contentsOfDirectory(at: source, includingPropertiesForKeys: [.isDirectoryKey])) ?? []
        for item in items {
            let target = destination.appendingPathComponent(item.lastPathComponent)
            let isDirectory = (try? item.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
            if !fileManager.fileExists(atPath: target.path) {
                try? fileManager.moveItem(at: item, to: target)
            } else if isDirectory {
                moveRemainingItems(from: item, to: target, fileManager: fileManager)
            }
        }
        if ((try? fileManager.contentsOfDirectory(atPath: source.path)) ?? []).isEmpty {
            try? fileManager.removeItem(at: source)
        }
    }
}

enum SystemVPNStart {
    enum Failure: LocalizedError {
        case selectionUnavailable
        case configUnavailable
        case selectionBusy
        case lockUnavailable

        var errorDescription: String? {
            switch self {
            case .selectionUnavailable: return "Open Luma and select a VPN profile."
            case .configUnavailable: return "The selected VPN profile is unavailable. Open Luma to check it."
            case .selectionBusy: return "Luma is updating its VPN selection. Turn on VPN again."
            case .lockUnavailable: return "Luma's shared VPN storage is unavailable."
            }
        }
    }

    static func appPort(in options: [String: NSObject]?) -> Int? {
        guard let number = options?["GrpcServiceModePort"] as? NSNumber,
              CFGetTypeID(number) != CFBooleanGetTypeID(),
              let port = number as? Int, (1...65535).contains(port)
        else { return nil }
        return port
    }

    /// Dart takes an exclusive POSIX lock on this same file while changing the selection,
    /// the config and the settings. Keep the file in place, including after releasing the lock.
    static func acquireReadLock(in workingDirectory: URL) throws -> FileHandle {
        let url = workingDirectory.appendingPathComponent("system_vpn_selection.lock")
        guard let file = openRegularFile(at: url, create: true) else { throw Failure.lockUnavailable }
        var region = flock(l_start: 0, l_len: 0, l_pid: 0, l_type: Int16(F_RDLCK), l_whence: Int16(SEEK_SET))
        if fcntl(file.fileDescriptor, F_SETLK, &region) == -1 {
            let code = errno
            throw code == EACCES || code == EAGAIN ? Failure.selectionBusy : Failure.lockUnavailable
        }
        return file
    }

    static func selectedConfig(in workingDirectory: URL) throws -> URL {
        let selectionURL = workingDirectory.appendingPathComponent("system_vpn_selection.json")
        let idCharacters = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789_-")
        guard let record = openRegularFile(at: selectionURL, create: false),
              let data = try? record.read(upToCount: 1025), data.count <= 1024,
              let selection = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              selection.count == 1,
              let id = selection["profileId"] as? String, !id.isEmpty,
              id.rangeOfCharacter(from: idCharacters.inverted) == nil
        else { throw Failure.selectionUnavailable }

        let directory = workingDirectory.appendingPathComponent("configs", isDirectory: true)
        let configURL = directory.appendingPathComponent("\(id).json")
        guard let directoryValues = try? directory.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey]),
              directoryValues.isDirectory == true, directoryValues.isSymbolicLink == false,
              let configValues = try? configURL.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey]),
              configValues.isRegularFile == true, configValues.isSymbolicLink == false,
              FileManager.default.isReadableFile(atPath: configURL.path)
        else { throw Failure.configUnavailable }
        return configURL
    }

    private static func openRegularFile(at url: URL, create: Bool) -> FileHandle? {
        let flags = O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC | (create ? O_CREAT : 0)
        let descriptor = open(url.path, flags, mode_t(0o600))
        guard descriptor >= 0 else { return nil }
        let file = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        var info = stat()
        guard fstat(descriptor, &info) == 0, info.st_mode & S_IFMT == S_IFREG else { return nil }
        return file
    }
}

public extension URL {
    var fileName: String {
        var path = relativePath
        if let index = path.lastIndex(of: "/") {
            path = String(path[path.index(index, offsetBy: 1)...])
        }
        return path
    }
}
