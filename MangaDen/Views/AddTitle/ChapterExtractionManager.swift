//
//  ChapterExtractionManager.swift
//  MangaDen
//
//  Created by Brody Wells on 10/7/25.
//

import UIKit
import WebKit

class ChapterExtractionManager {
    
    // MARK: - Chapter Extraction
    
    // Function to find chapter links with enhanced pattern matching and table date detection
    static func findChapterLinks(in webView: WKWebView, completion: @escaping ([String: [String: String]]?) -> Void) {
        findChapterLinksWithRetry(in: webView, retryCount: 0, completion: completion)
    }

    public static func findChapterLinksWithRetry(in webView: WKWebView, retryCount: Int, completion: @escaping ([String: [String: String]]?) -> Void) {
        
        let maxRetries = 3
        let javascript = ChapterExtractionJavaScript.getChapterExtractionScript()
        
        webView.evaluateJavaScript(javascript) { result, error in
            DispatchQueue.main.async {
                if let error = error {
                    print("Error finding chapter links (attempt \(retryCount + 1)/\(maxRetries + 1)): \(error.localizedDescription)")
                    
                    if retryCount < maxRetries {
                        let delay = Double(retryCount + 1) * 2.0 // Exponential backoff
                        DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                            findChapterLinksWithRetry(in: webView, retryCount: retryCount + 1, completion: completion)
                        }
                        return
                    }
                    completion(nil)
                    return
                }
                
                // Handle different result types
                if result == nil {
                    print("JavaScript returned nil result (attempt \(retryCount + 1)/\(maxRetries + 1))")
                    
                    if retryCount < maxRetries {
                        let delay = Double(retryCount + 1) * 2.0
                        DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                            findChapterLinksWithRetry(in: webView, retryCount: retryCount + 1, completion: completion)
                        }
                        return
                    }
                    completion(nil)
                    return
                }
                
                if let chapterDict = result as? [String: [String: String]] {
                    print("Successfully extracted \(chapterDict.count) chapters")
                    self.processAndSaveChapters(chapterDict, completion: completion)
                } else {
                    print("JavaScript returned unexpected type: \(type(of: result))")
                    completion(nil)
                }
            }
        }
    }
    
    // Process found chapters and save to JSON
    private static func processAndSaveChapters(_ chapterDict: [String: [String: String]], completion: @escaping ([String: [String: String]]?) -> Void) {
        // Convert string keys to doubles for sorting
        let sortedChapters = chapterDict
            .compactMap { key, value -> (Double, String, [String: String])? in
                guard let number = Double(chapterKey: key) else { return nil }
                return (number, key, value)
            }
            .sorted { $0.0 > $1.0 } // Changed to descending order
            .map { ($0.1, $0.2) } // Convert back to original string keys
        
        // Create final dictionary with sorted chapters
        var sortedDict: [String: [String: String]] = [:]
        for (key, value) in sortedChapters {
            sortedDict[key] = value
        }
        
        // Save to JSON file
        saveChaptersToJSON(sortedDict)
        completion(sortedDict)
    }
    
    // Save chapters to JSON file with proper ordering
    static func saveChaptersToJSON(_ chapters: [String: [String: String]]) {
        do {
            // Convert to array of objects with chapter number for proper ordering
            let sortedChapters = chapters
                .compactMap { key, value -> (Double, [String: Any])? in
                    guard let number = Double(chapterKey: key) else { return nil }
                    // Convert [String: String] to [String: Any] to allow mixed types
                    var chapterDict: [String: Any] = [:]
                    for (k, v) in value {
                        chapterDict[k] = v
                    }
                    chapterDict["chapter_number"] = number
                    return (number, chapterDict)
                }
                .sorted { $0.0 > $1.0 } // Sort in descending order
                .map { $0.1 } // Extract the chapter dictionary
            
            let jsonData = try JSONSerialization.safeData(withJSONObject: sortedChapters, options: [.prettyPrinted])
            
            // Get documents directory
            if let documentsDirectory = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first {
                let fileURL = documentsDirectory.appendingPathComponent("chapters.json")
                
                // Save chapters to JSON
                try jsonData.write(to: fileURL)
            }
        } catch {
            print("Error saving chapters to JSON: \(error.localizedDescription)")
        }
    }
    
    // Add a helper function to extract just URLs for backward compatibility
    static func extractURLs(from chapterDict: [String: [String: String]]) -> [String: String] {
        var urlDict: [String: String] = [:]
        for (key, value) in chapterDict {
            if let url = value["url"] {
                urlDict[key] = url
            }
        }
        return urlDict
    }
}

// MARK: - Page Load Waiting

/// Navigation delegate that lets async code wait for a page load. WKWebView holds its delegate
/// weakly, so keep a reference to the waiter until `wait` returns.
@MainActor
final class PageLoadWaiter: NSObject, WKNavigationDelegate {
    private var result: Result<Void, Error>?
    private var continuation: CheckedContinuation<Void, Error>?
    
    /// Returns when the page finishes loading; throws if it fails or takes longer than `timeout`.
    func wait(timeout: TimeInterval = 30) async throws {
        if let result { return try result.get() }
        try await withCheckedThrowingContinuation { continuation in
            self.continuation = continuation
            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: UInt64(timeout * 1_000_000_000))
                self?.finish(.failure(URLError(.timedOut)))
            }
        }
    }
    
    private func finish(_ outcome: Result<Void, Error>) {
        guard result == nil else { return }
        result = outcome
        continuation?.resume(with: outcome)
        continuation = nil
    }
    
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        finish(.success(()))
    }
    
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        finish(.failure(error))
    }
    
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        finish(.failure(error))
    }
}

// MARK: - Site Title Import

/// When the title script last reported progress; its idle timeout counts from here.
final class ScriptActivity: @unchecked Sendable {
    var last = Date()
}

/// The result of scraping a title page on a `ScrapedSite`.
struct SiteTitleScrape {
    /// `title`, `author`, `status`, `title_image` and `source_url`, the keys the generic scraper uses.
    let metadata: [String: Any]
    /// Chapters as `[number: ["url", "title", "upload_date"]]`, the shape `findChapterLinks` produces.
    let chapters: [String: [String: String]]
}

enum SiteImportError: LocalizedError {
    case notATitlePage
    case alreadyInLibrary(String)
    case noChapters(ScrapedSite)
    case page(String)
    
    var errorDescription: String? {
        switch self {
        case .notATitlePage:
            return "Open a MangaFire, ReadComicsOnline, Weeb Central or BatCave title page to add it."
        case .alreadyInLibrary(let title):
            return "\(title) is already in your library."
        case .noChapters(let site):
            return site.noChaptersMessage
        case .page(let message):
            return message
        }
    }
}

/// Adds titles from sites with their own scrapers (see `ScrapedSite`) to the library. Each import
/// runs in its own hidden web view, so the user can keep browsing while it reads the whole
/// chapter list.
@MainActor
final class SiteTitleImporter: ObservableObject {
    static let shared = SiteTitleImporter()
    
    /// Status text for each title URL being imported, e.g. "Page 4 · 70 chapters".
    @Published private(set) var activeImports: [String: String] = [:]
    
    private init() {}
    
    func status(for url: URL?) -> String? {
        ScrapedSite.titleURL(for: url).flatMap { activeImports[$0.absoluteString] }
    }
    
    /// Starts an import in the background and reports the outcome with `.titleAddedSuccess` or
    /// `.titleAddFailed`. Does nothing if this title is already being imported.
    func startImport(from url: URL) {
        guard let titleURL = ScrapedSite.titleURL(for: url),
              activeImports[titleURL.absoluteString] == nil else { return }
        
        Task {
            do {
                let title = try await importTitle(from: titleURL)
                NotificationCenter.default.post(
                    name: .titleAddedSuccess,
                    object: nil,
                    userInfo: ["title": title.title, "author": title.author, "chapterCount": title.chapters.count]
                )
            } catch {
                NotificationCenter.default.post(
                    name: .titleAddFailed,
                    object: nil,
                    userInfo: ["error": error.localizedDescription]
                )
            }
        }
    }
    
    /// Scrapes the title, downloads its cover and saves it to the library.
    func importTitle(from url: URL) async throws -> Title {
        guard let site = ScrapedSite(url: url), let titleURL = site.titleURL(for: url) else {
            throw SiteImportError.notATitlePage
        }
        let key = titleURL.absoluteString
        
        if let existing = Self.libraryTitle(withSourceURL: key) {
            throw SiteImportError.alreadyInLibrary(existing.title)
        }
        
        activeImports[key] = "Loading title…"
        defer { activeImports[key] = nil }
        
        let scrape = try await Self.scrapeTitle(at: titleURL) { [weak self] page, chapterCount in
            self?.activeImports[key] = site.hasPagedChapterList
                ? "Page \(page) · \(chapterCount) chapters"
                : "\(chapterCount) chapters"
        }
        
        activeImports[key] = "Saving…"
        let metadata = scrape.metadata
        let coverData = await Self.downloadCover(from: metadata["title_image"] as? String, referer: site.referer)
        
        let title = Title(
            title: (metadata["title"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "Unknown Title",
            author: (metadata["author"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "Unknown Author",
            status: metadata["status"] as? String ?? "unknown",
            coverImageData: coverData,
            chapters: Title.chapters(from: scrape.chapters),
            metadata: metadata,
            sourceURL: key
        )
        try title.saveToLibrary()
        NotificationCenter.default.post(name: .titleAdded, object: nil)
        return title
    }
    
    /// Loads a title page in a hidden web view and returns its metadata and chapters (on MangaFire,
    /// every English chapter). `progress` receives the list page just read and the chapters found so far.
    static func scrapeTitle(at url: URL, progress: ((Int, Int) -> Void)? = nil) async throws -> SiteTitleScrape {
        guard let site = ScrapedSite(url: url), let titleURL = site.titleURL(for: url) else {
            throw SiteImportError.notATitlePage
        }
        
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .default() // shares the in-app browser's cookies
        let contentController = configuration.userContentController
        site.titleUserScripts.forEach(contentController.addUserScript)
        let activity = ScriptActivity()
        contentController.add(ScriptMessageRelay { body in
            activity.last = Date()
            guard let info = body as? [String: Any] else { return }
            progress?((info["page"] as? NSNumber)?.intValue ?? 0, (info["chapters"] as? NSNumber)?.intValue ?? 0)
        }, name: progressHandlerName)
        
        let webView = OffscreenWebView.make(configuration: configuration)
        // Same agent as the in-app browser, so its verification cookies are valid here too
        webView.customUserAgent = WebViewUserAgentManager.userAgent(WebViewUserAgentManager.desktopUserAgent, for: titleURL)
        let loadWaiter = PageLoadWaiter()
        webView.navigationDelegate = loadWaiter
        defer {
            webView.stopLoading()
            webView.navigationDelegate = nil
            contentController.removeScriptMessageHandler(forName: progressHandlerName)
            OffscreenWebView.detach(webView)
        }
        
        webView.load(URLRequest(url: titleURL, timeoutInterval: 30))
        try await loadWaiter.wait(timeout: 45)
        try Task.checkCancellation()

        // If the caller cancels while the script walks the chapter pages, blank the page so the
        // script call ends right away instead of finishing every page
        let result = try await withTaskCancellationHandler {
            try await runTitleScript(site.titleScript, in: webView, titleURL: titleURL, activity: activity)
        } onCancel: {
            Task { @MainActor in webView.loadHTMLString("", baseURL: nil) }
        }
        try Task.checkCancellation()
        if let message = result["error"] as? String {
            throw SiteImportError.page(message)
        }
        
        var chapters: [String: [String: String]] = [:]
        for row in result["chapters"] as? [[String: Any]] ?? [] {
            guard let key = row["key"] as? String, let chapterURL = row["url"] as? String else { continue }
            chapters[key] = [
                "url": chapterURL,
                "title": row["title"] as? String ?? "Chapter \(key)",
                "upload_date": row["upload_date"] as? String ?? ""
            ]
        }
        guard !chapters.isEmpty else { throw SiteImportError.noChapters(site) }
        
        return SiteTitleScrape(metadata: result["metadata"] as? [String: Any] ?? [:], chapters: chapters)
    }
    
    // MARK: Helpers
    
    private static let progressHandlerName = "mangaDenProgress"
    
    /// Runs the title script, retrying in case the page replaced itself mid-run. A Cloudflare check
    /// that clears reloads the page, and the run that was waiting on the old page never answers, so
    /// an attempt gives up once the script has gone `idleTimeout` seconds without reporting progress.
    /// Long lists (One Piece is over a dozen MangaFire pages) keep reporting, so they are never cut
    /// short. Each retry reloads the title page, so it walks the list from the first page again.
    private static func runTitleScript(_ script: String, in webView: WKWebView, titleURL: URL,
                                       activity: ScriptActivity,
                                       idleTimeout: TimeInterval = 40) async throws -> [String: Any] {
        var lastError: Error = SiteImportError.page("The title page could not be read.")
        for attempt in 0..<3 {
            if attempt > 0 {
                try await Task.sleep(nanoseconds: 3_000_000_000)  // throws if cancelled
                let reloadWaiter = PageLoadWaiter()
                let previousDelegate = webView.navigationDelegate
                webView.navigationDelegate = reloadWaiter
                webView.load(URLRequest(url: titleURL, timeoutInterval: 30))
                try? await reloadWaiter.wait(timeout: 45)
                webView.navigationDelegate = previousDelegate
                try Task.checkCancellation()
            }
            activity.last = Date()
            do {
                let value = try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Any?, Error>) in
                    final class Once { var done = false }
                    let once = Once()
                    let finish: (Result<Any?, Error>) -> Void = { result in
                        guard !once.done else { return }
                        once.done = true
                        continuation.resume(with: result)
                    }
                    Task { @MainActor in
                        while !once.done {
                            try? await Task.sleep(nanoseconds: 1_000_000_000)
                            if Date().timeIntervalSince(activity.last) >= idleTimeout {
                                finish(.failure(SiteImportError.page("The title page took too long to respond.")))
                            }
                        }
                    }
                    webView.callAsyncJavaScript(
                        script,
                        arguments: [:],
                        in: nil,
                        in: .page
                    ) { result in
                        finish(result.map { Optional($0) })
                    }
                }
                if let dictionary = value as? [String: Any] { return dictionary }
            } catch {
                lastError = error
            }
        }
        throw lastError
    }
    
    private static func downloadCover(from urlString: String?, referer: String) async -> Data? {
        guard let urlString, let url = URL(string: urlString) else { return nil }
        var request = URLRequest(url: url, timeoutInterval: 15)
        request.setValue(referer, forHTTPHeaderField: "Referer")
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200,
              UIImage(data: data) != nil else {
            return nil
        }
        return data
    }
    
    private static func libraryTitle(withSourceURL sourceURL: String) -> Title? {
        guard let directory = try? Title.libraryDirectory,
              let files = try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) else {
            return nil
        }
        let decoder = JSONDecoder()
        for file in files where file.pathExtension == "json" {
            if let data = try? Data(contentsOf: file),
               let title = try? decoder.decode(Title.self, from: data),
               title.sourceURL == sourceURL {
                return title
            }
        }
        return nil
    }
}

/// Forwards script messages to a closure without the content controller retaining a larger object.
private final class ScriptMessageRelay: NSObject, WKScriptMessageHandler {
    private let onMessage: (Any) -> Void
    
    init(_ onMessage: @escaping (Any) -> Void) {
        self.onMessage = onMessage
    }
    
    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        onMessage(message.body)
    }
}
