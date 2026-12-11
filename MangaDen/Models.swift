//
//  Models.swift
//  MangaDen
//
//  Created by Brody Wells on 9/26/25.
//

import Foundation

// MARK: - Chapter Model
struct Chapter: Identifiable, Codable, Equatable {
    let id: UUID
    let chapterNumber: Double
    let url: String
    let title: String?
    let uploadDate: String?
    var isDownloaded: Bool?
    var isRead: Bool?
    var isBookmarked: Bool?
    var bookmarkedPage: Int?
    var downloadProgress: Double?
    var downloadError: String?
    var totalImages: Int?
    var downloadedImages: Int?
    var fileSize: Int64?
    
    var formattedChapterNumber: String {
        if chapterNumber.truncatingRemainder(dividingBy: 1) == 0 {
            return String(format: "%.0f", chapterNumber)
        } else {
            return String(chapterNumber)
        }
    }
    
    // Provide computed properties with default values
    var safeIsDownloaded: Bool { isDownloaded ?? false }
    var safeIsRead: Bool { isRead ?? false }
    var safeIsBookmarked: Bool { isBookmarked ?? false }
    var safeDownloadProgress: Double { downloadProgress ?? 0.0 }
    var safeTotalImages: Int { totalImages ?? 0 }
    var safeDownloadedImages: Int { downloadedImages ?? 0 }

    
    init(id: UUID = UUID(), chapterNumber: Double, url: String, title: String? = nil,
         uploadDate: String? = nil, isDownloaded: Bool = false, isRead: Bool = false,
         isBookmarked: Bool = false, bookmarkedPage: Int? = nil,
         downloadProgress: Double = 0.0, downloadError: String? = nil,
         totalImages: Int = 0, downloadedImages: Int = 0, fileSize: Int64? = nil) {
        self.id = id
        self.chapterNumber = chapterNumber
        self.url = url
        self.title = title
        self.uploadDate = uploadDate
        self.isDownloaded = isDownloaded
        self.isRead = isRead
        self.isBookmarked = isBookmarked
        self.bookmarkedPage = bookmarkedPage
        self.downloadProgress = downloadProgress
        self.downloadError = downloadError
        self.totalImages = totalImages
        self.downloadedImages = downloadedImages
        self.fileSize = fileSize
    }
    
    init?(from dict: [String: Any]) {
        guard let chapterNumber = dict["chapter_number"] as? Double,
              let url = dict["url"] as? String else {
            return nil
        }
        
        self.id = UUID()
        self.chapterNumber = chapterNumber
        self.url = url
        self.title = dict["title"] as? String
        self.uploadDate = dict["upload_date"] as? String
        self.isDownloaded = false
        self.isRead = false
        self.isBookmarked = false
        self.bookmarkedPage = nil
        self.downloadProgress = 0.0
        self.downloadError = nil
        self.totalImages = 0
        self.downloadedImages = 0
        self.fileSize = nil
    }
}

// MARK: - Download Task Model
struct DownloadTask: Identifiable, Codable {
    let id: UUID
    let chapter: Chapter
    var status: DownloadStatus
    var progress: Double
    var error: String?
    var startTime: Date
    var estimatedTimeRemaining: TimeInterval?
    var fileSize: Int64
    
    init(chapter: Chapter) {
        self.id = UUID()
        self.chapter = chapter
        self.status = .queued
        self.progress = 0.0
        self.error = nil
        self.startTime = Date()
        self.estimatedTimeRemaining = nil
        self.fileSize = 0
    }
}

// MARK: - Download Status Model
enum DownloadStatus: String, Codable {
    case queued = "Queued"
    case downloading = "Downloading"
    case completed = "Completed"
    case failed = "Failed"
    case cancelled = "Cancelled"
}

// MARK: - Download State Model
struct DownloadState: Codable {
    let queue: [DownloadTask]
    let completed: [DownloadTask]
    let failed: [DownloadTask]
    /// Whether the queue was paused (missing in states saved by older versions)
    var paused: Bool? = nil
}

// MARK: - Title Model
struct Title: Identifiable, Codable {
    let id: UUID
    var title: String
    var author: String
    var status: String
    var coverImageData: Data?
    var chapters: [Chapter]
    let metadata: [String: Any]
    var isDownloaded: Bool
    var isArchived: Bool
    var sourceURL: String?
    
    var downloadedChapters: [Chapter] {
            chapters.filter { $0.safeIsDownloaded }
        }
    
    var totalDownloadedSize: Int64 {
        downloadedChapters.reduce(0) { $0 + ($1.fileSize ?? 0) }
    }
    
    var formattedDownloadSize: String {
        let bytes = totalDownloadedSize
        if bytes >= 1_000_000_000 {
            return String(format: "%.1f GB", Double(bytes) / 1_000_000_000.0)
        } else {
            return String(format: "%.0f MB", Double(bytes) / 1_000_000.0)
        }
    }
    
    // Coding keys to handle the metadata dictionary
    enum CodingKeys: String, CodingKey {
        case id, title, author, status, coverImageData, chapters, isDownloaded, isArchived, metadata, sourceURL
    }
    
    init(id: UUID = UUID(), title: String, author: String, status: String,
         coverImageData: Data?, chapters: [Chapter], metadata: [String: Any],
         isDownloaded: Bool = false, isArchived: Bool = false, sourceURL: String? = nil) {
        self.id = id
        self.title = title
        self.author = author
        self.status = status
        self.coverImageData = coverImageData
        self.chapters = chapters
        self.metadata = metadata
        self.isDownloaded = isDownloaded
        self.isArchived = isArchived
        self.sourceURL = sourceURL
    }
    
    // Custom encoding
    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(title, forKey: .title)
        try container.encode(author, forKey: .author)
        try container.encode(status, forKey: .status)
        try container.encode(coverImageData, forKey: .coverImageData)
        try container.encode(chapters, forKey: .chapters)
        try container.encode(isDownloaded, forKey: .isDownloaded)
        try container.encode(isArchived, forKey: .isArchived)
        try container.encode(sourceURL, forKey: .sourceURL)
        
        // Encode metadata as JSON data. JSONSerialization raises an Objective-C exception (a crash
        // Swift can't catch) on values JSON can't hold, so check first and fall back to empty.
        let safeMetadata = JSONSerialization.isValidJSONObject(metadata) ? metadata : [:]
        let metadataData = try JSONSerialization.data(withJSONObject: safeMetadata, options: [])
        try container.encode(metadataData, forKey: .metadata)
    }
    
    // Custom decoding. Only the id is required: anything else that is missing or malformed gets a
    // safe default, so a title saved with bad data still opens and can be fixed or deleted.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        let decodedTitle = (try? container.decodeIfPresent(String.self, forKey: .title)) ?? nil
        title = decodedTitle.flatMap { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : $0 } ?? "Untitled"
        author = (try? container.decodeIfPresent(String.self, forKey: .author)) ?? nil ?? ""
        status = (try? container.decodeIfPresent(String.self, forKey: .status)) ?? nil ?? "unknown"
        coverImageData = (try? container.decodeIfPresent(Data.self, forKey: .coverImageData)) ?? nil
        isDownloaded = (try? container.decodeIfPresent(Bool.self, forKey: .isDownloaded)) ?? nil ?? false
        isArchived = (try? container.decodeIfPresent(Bool.self, forKey: .isArchived)) ?? nil ?? false
        sourceURL = (try? container.decodeIfPresent(String.self, forKey: .sourceURL)) ?? nil
        
        // Skip chapters that can't be read, and give repeated ids a new one: SwiftUI lists
        // crash when two rows share an id.
        let decodedChapters = (try? container.decodeIfPresent([LossyChapter].self, forKey: .chapters)) ?? nil ?? []
        var seenIDs = Set<UUID>()
        chapters = decodedChapters.compactMap(\.chapter).map { chapter in
            seenIDs.insert(chapter.id).inserted ? chapter : chapter.withNewID()
        }
        
        // Decode metadata from JSON data
        if let metadataData = (try? container.decodeIfPresent(Data.self, forKey: .metadata)) ?? nil,
           let object = try? JSONSerialization.jsonObject(with: metadataData) as? [String: Any] {
            metadata = object
        } else {
            metadata = [:]
        }
    }
}

/// Decodes one chapter, or nil when that chapter's data is malformed.
private struct LossyChapter: Decodable {
    let chapter: Chapter?
    init(from decoder: Decoder) throws {
        chapter = try? Chapter(from: decoder)
    }
}

extension Chapter {
    /// The same chapter (same id and state) under a new number and name.
    func renumbered(_ number: Double, title newTitle: String?) -> Chapter {
        var copy = Chapter(id: id, chapterNumber: number, url: url, title: newTitle, uploadDate: uploadDate,
                           bookmarkedPage: bookmarkedPage, downloadError: downloadError, fileSize: fileSize)
        copy.isDownloaded = isDownloaded
        copy.isRead = isRead
        copy.isBookmarked = isBookmarked
        copy.downloadProgress = downloadProgress
        copy.totalImages = totalImages
        copy.downloadedImages = downloadedImages
        return copy
    }

    /// The same chapter under a fresh id.
    func withNewID() -> Chapter {
        var copy = Chapter(chapterNumber: chapterNumber, url: url, title: title, uploadDate: uploadDate,
                           bookmarkedPage: bookmarkedPage, downloadError: downloadError, fileSize: fileSize)
        copy.isDownloaded = isDownloaded
        copy.isRead = isRead
        copy.isBookmarked = isBookmarked
        copy.downloadProgress = downloadProgress
        copy.totalImages = totalImages
        copy.downloadedImages = downloadedImages
        return copy
    }
}

// MARK: - Safe Parsing and JSON

extension Double {
    /// Parses a scraped chapter number, rejecting "NaN" and "Infinity", which `Double(_:)` accepts
    /// but JSON can't store.
    init?(chapterKey: String) {
        guard let value = Double(chapterKey.trimmingCharacters(in: .whitespacesAndNewlines)), value.isFinite else {
            return nil
        }
        self = value
    }
}

extension JSONSerialization {
    /// Like `data(withJSONObject:options:)`, but throws instead of raising the Objective-C exception
    /// (an uncatchable crash) that the original raises for values such as NaN.
    static func safeData(withJSONObject object: Any, options: WritingOptions = []) throws -> Data {
        guard isValidJSONObject(object) else {
            throw CocoaError(.propertyListWriteInvalid, userInfo: [NSLocalizedDescriptionKey: "Value can't be written as JSON"])
        }
        return try data(withJSONObject: object, options: options)
    }
}

// MARK: - Library Storage
extension Title {
    /// `Documents/Titles`, where each title is stored as `<id>.json`.
    static var libraryDirectory: URL {
        get throws {
            guard let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else {
                throw CocoaError(.fileNoSuchFile, userInfo: [NSLocalizedDescriptionKey: "Could not access documents directory"])
            }
            return documents.appendingPathComponent("Titles", isDirectory: true)
        }
    }

    /// Writes this title to `Documents/Titles/<id>.json`, creating the folder if needed.
    func saveToLibrary() throws {
        try TitleStore.save(self)
    }

    /// Removes this title's downloaded chapters and its library file.
    func deleteFromLibrary() throws {
        let fileManager = FileManager.default
        let directory = try Title.libraryDirectory
        let downloads = directory.deletingLastPathComponent().appendingPathComponent("Downloads", isDirectory: true)
        for chapter in chapters {
            let chapterDirectory = downloads.appendingPathComponent(chapter.id.uuidString)
            if fileManager.fileExists(atPath: chapterDirectory.path) {
                try? fileManager.removeItem(at: chapterDirectory)
            }
        }
        let file = directory.appendingPathComponent("\(id.uuidString).json")
        if fileManager.fileExists(atPath: file.path) {
            try fileManager.removeItem(at: file)
        }
    }

    /// Builds chapters from the `[number: ["url", "title", "upload_date"]]` dictionaries the
    /// chapter scrapers produce, newest first.
    static func chapters(from chapterDict: [String: [String: String]]) -> [Chapter] {
        chapterDict.compactMap { key, value -> Chapter? in
            guard let number = Double(chapterKey: key), let url = value["url"], !url.isEmpty else { return nil }
            return Chapter(
                chapterNumber: number,
                url: url,
                title: value["title"] ?? "Chapter \(key)",
                uploadDate: value["upload_date"]
            )
        }
        .sorted { $0.chapterNumber > $1.chapterNumber }
    }
}

// MARK: - Title Store

/// The one way to change a title's file. Saves run one at a time; each one reads the file as it is
/// now, applies only its own change and writes the result atomically. So a save never undoes
/// another one made meanwhile (a chapter downloaded during a refresh stays downloaded), and a
/// reader never finds a half-written file.
enum TitleStore {
    private static let queue = DispatchQueue(label: "bWells.MangaDen.TitleStore")

    static func fileURL(for id: UUID) throws -> URL {
        try Title.libraryDirectory.appendingPathComponent("\(id.uuidString).json")
    }

    /// Writes `title` as it is, replacing the stored copy. Use for a new title; to change a stored
    /// one, use `update` so changes made since it was loaded are kept.
    static func save(_ title: Title) throws {
        try queue.sync {
            let directory = try Title.libraryDirectory
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try write(title)
        }
    }

    /// Applies `change` to the stored title with `id` and saves it if `change` returns true.
    /// Returns the title as stored afterwards, or nil if it isn't in the library or can't be read.
    @discardableResult
    static func update(_ id: UUID, _ change: (inout Title) -> Bool) -> Title? {
        queue.sync {
            do {
                guard var title = try read(id) else { return nil }
                if change(&title) {
                    try write(title)
                }
                return title
            } catch {
                print("TitleStore: could not update title \(id): \(error)")
                return nil
            }
        }
    }

    /// Applies `change` to every stored title, saving those for which it returns true. Stops after
    /// the first title saved when `stopAfterFirstChange` is set.
    static func updateAll(stopAfterFirstChange: Bool = false, _ change: (inout Title) -> Bool) {
        queue.sync {
            guard let directory = try? Title.libraryDirectory,
                  let files = try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
            else { return }
            for file in files where file.pathExtension == "json" {
                guard let id = UUID(uuidString: file.deletingPathExtension().lastPathComponent) else { continue }
                do {
                    guard var title = try read(id), change(&title) else { continue }
                    try write(title)
                    if stopAfterFirstChange { return }
                } catch {
                    print("TitleStore: could not update \(file.lastPathComponent): \(error)")
                }
            }
        }
    }

    private static func read(_ id: UUID) throws -> Title? {
        let file = try fileURL(for: id)
        guard FileManager.default.fileExists(atPath: file.path) else { return nil }
        return try JSONDecoder().decode(Title.self, from: Data(contentsOf: file))
    }

    private static func write(_ title: Title) throws {
        let data = try JSONEncoder().encode(title)
        try data.write(to: try fileURL(for: title.id), options: .atomic)
    }
}
