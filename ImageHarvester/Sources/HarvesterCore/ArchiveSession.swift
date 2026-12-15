import Foundation
import ZIPFoundation

/// One file-backed archive per reader. Only requested entries enter memory.
public actor ArchiveSession {
    private var archive: Archive?
    public nonisolated let entries: [String]

    public init(url: URL) throws {
        let archive = try Archive(url: url, accessMode: .read)
        self.archive = archive
        let formats = Set(["jpg", "jpeg", "png", "gif", "webp", "heic", "heif", "avif", "tiff", "tif", "bmp"])
        entries = archive.filter {
            $0.type == .file && !$0.path.hasPrefix("__MACOSX/")
                && !$0.path.split(separator: "/").contains(where: { $0.hasPrefix(".") })
                && formats.contains(URL(fileURLWithPath: $0.path).pathExtension.lowercased())
        }.map(\.path).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        guard !entries.isEmpty else {
            throw HarvesterError.message("This archive has no supported image pages.")
        }
    }

    public func data(at index: Int) throws -> Data {
        try Task.checkCancellation()
        guard entries.indices.contains(index), let archive, let entry = archive[entries[index]] else {
            throw HarvesterError.message("The requested page is unavailable.")
        }
        guard entry.uncompressedSize <= ImageCodec.maximumBytes else {
            throw HarvesterError.message("This page exceeds the 32 MB safety limit.")
        }
        var data = Data()
        let checksum = try archive.extract(entry, bufferSize: 65_536) { chunk in
            try Task.checkCancellation()
            guard data.count + chunk.count <= ImageCodec.maximumBytes else {
                throw HarvesterError.message("This page exceeds the 32 MB safety limit.")
            }
            data.append(chunk)
        }
        guard checksum == entry.checksum else {
            throw HarvesterError.message("This archive page failed its integrity check.")
        }
        return data
    }

    public func close() { archive = nil }
}

public actor ArchiveWriter {
    private let url: URL
    private var archive: Archive?
    private var count = 0
    public init(url: URL, resume: Bool = false) throws {
        self.url = url
        if resume, FileManager.default.fileExists(atPath: url.path) {
            let opened = try Archive(url: url, accessMode: .update)
            archive = opened
            count =
                opened.filter {
                    $0.type == .file
                        && Int($0.path.split(separator: ".", maxSplits: 1).first ?? "") != nil
                }.count
        } else {
            let opened: Archive = try Archive(url: url, accessMode: .create)
            archive = opened
        }
    }

    /// Copy the last flushed central directory to an atomic recovery checkpoint.
    public func checkpoint(to destination: URL) throws {
        guard archive != nil else { throw HarvesterError.message("Archive writer is closed.") }
        let temporary = destination.appendingPathExtension("tmp")
        try? FileManager.default.removeItem(at: temporary)
        try FileManager.default.copyItem(at: url, to: temporary)
        try? FileManager.default.removeItem(at: destination)
        try FileManager.default.moveItem(at: temporary, to: destination)
    }

    @discardableResult
    public func append(_ data: Data, filter: ImageFilter, manualChoice: Bool? = nil) throws -> Bool {
        try Task.checkCancellation()
        // A manual choice overrides preferences, never image validation or safety limits.
        guard data.count <= ImageCodec.maximumBytes else {
            throw HarvesterError.message("This image exceeds the 32 MB safety limit.")
        }
        let metadata = try ImageCodec.metadata(data)
        guard ImageFilter.formats.contains(metadata.format) else {
            throw HarvesterError.message("This image format is not supported by the archive reader.")
        }
        guard filter.keeps(metadata, manualChoice: manualChoice) else { return false }
        guard let archive else { throw HarvesterError.message("Archive writer is closed.") }
        let name = String(format: "%04d", count + 1) + "." + metadata.format.lowercased()
        // Already-compressed image bytes are stored directly; no per-image temp files.
        try archive.addEntry(
            with: name, type: .file, uncompressedSize: Int64(data.count),
            compressionMethod: .none, bufferSize: 65_536
        ) { position, size in
            try Task.checkCancellation()
            return data.subdata(in: Int(position)..<(Int(position) + size))
        }
        count += 1
        return true
    }

    public func finish() -> Int {
        archive = nil
        return count
    }
}
