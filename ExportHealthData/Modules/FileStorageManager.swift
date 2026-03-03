//
//  FileStorageManager.swift
//  ExportHealthData
//

import Foundation

protocol FileSystemProtocol {
    func write(_ data: Data, to url: URL) throws
    func setAttributes(_ attributes: [FileAttributeKey: Any], ofItemAtPath path: String) throws
    func removeItem(at url: URL) throws
}

struct DefaultFileSystem: FileSystemProtocol {
    private let fileManager: FileManager

    init(fileManager: FileManager = .default) {
        self.fileManager = fileManager
    }

    func write(_ data: Data, to url: URL) throws {
        try data.write(to: url, options: [.atomic, .completeFileProtection])
    }

    func setAttributes(_ attributes: [FileAttributeKey: Any], ofItemAtPath path: String) throws {
        try fileManager.setAttributes(attributes, ofItemAtPath: path)
    }

    func removeItem(at url: URL) throws {
        try fileManager.removeItem(at: url)
    }
}

final class FileStorageManager {
    private let directoryURL: URL
    private let fileSystem: FileSystemProtocol

    init(directoryURL: URL, fileSystem: FileSystemProtocol = DefaultFileSystem()) {
        self.directoryURL = directoryURL
        self.fileSystem = fileSystem
    }

    @discardableResult
    func save(data: String, filename: String) throws -> URL {
        let url = directoryURL.appendingPathComponent(filename)
        let rawData = Data(data.utf8)

        do {
            try fileSystem.write(rawData, to: url)
            try fileSystem.setAttributes([.protectionKey: FileProtectionType.complete], ofItemAtPath: url.path)
            return url
        } catch {
            try? fileSystem.removeItem(at: url)
            throw mapFileError(error)
        }
    }

    private func mapFileError(_ error: Error) -> AppError {
        let nsError = error as NSError
        if nsError.domain == NSCocoaErrorDomain,
           nsError.code == NSFileWriteOutOfSpaceError {
            return .diskFull
        }

        return .fileWriteFailed
    }
}
