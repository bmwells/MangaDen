//
//  TitleRefreshManager.swift
//  MangaDen
//
//  Created by Brody Wells on 10/7/25.
//

import WebKit

class TitleRefreshManager {
    // Keep WebView references alive during refresh operations
    private static var activeWebViews: [WKWebView] = []
    
    // MARK: - Refresh Title Logic
    
    enum RefreshResult {
        case success([Chapter])
        case failure(String)
    }
    
    /// Lets the caller cancel a refresh. Once cancelled, the refresh stops its web view, saves
    /// nothing and never calls its completion.
    final class Handle {
        private(set) var isCancelled = false
        /// The page being refreshed; cancelling stops it loading.
        var webView: WKWebView?
        fileprivate var task: Task<Void, Never>?
        
        init() {}
        
        func cancel() {
            guard !isCancelled else { return }
            isCancelled = true
            task?.cancel()
            if let webView {
                webView.stopLoading()
                TitleRefreshManager.activeWebViews.removeAll { $0 == webView }
            }
            webView = nil
        }
    }

    // Refresh Title
    static func refreshTitle(in webView: WKWebView, for title: Title, handle: Handle = Handle(), completion: @escaping (RefreshResult) -> Void) {
        guard !handle.isCancelled else { return }
        handle.webView = webView
        
        // Drop the result of a refresh that was cancelled along the way
        let completion: (RefreshResult) -> Void = { result in
            if !handle.isCancelled { completion(result) }
        }

        // Sites with their own title scraper (MangaFire, ReadComicsOnline, Weeb Central, BatCave)
        if ScrapedSite.isTitlePage(title.sourceURL), let sourceURL = title.sourceURL.flatMap(URL.init(string:)) {
            webView.stopLoading()
            handle.task = Task { @MainActor in
                do {
                    let scrape = try await SiteTitleImporter.scrapeTitle(at: sourceURL)
                    guard !handle.isCancelled else { return }
                    // readcomicsonline, Weeb Central and BatCave number specials by where the site lists them,
                    // so a chapter's number can change; its link is what identifies it
                    let byLink = [.readComicsOnline, .weebCentral, .batCave].contains(ScrapedSite(url: sourceURL))
                    let newChapters = processNewChapters(scrape.chapters, for: title,
                                                         matchByChapterNumber: !byLink, renumberByURL: byLink)
                    completion(.success(newChapters))
                } catch {
                    completion(.failure(error.localizedDescription))
                }
            }
            return
        }

        // CRITICAL: Keep WebView alive by storing reference to prevent GPU process termination
        activeWebViews.append(webView)
        
        // Clean up after completion to prevent memory leaks
        let cleanup = {
            if let index = activeWebViews.firstIndex(where: { $0 == webView }) {
                activeWebViews.remove(at: index)
            }
        }
        
        // Force desktop user agent BEFORE any loading for consistent scraping
        WebViewUserAgentManager.setDesktopUserAgent(for: webView)
        
        // First force desktop view for consistent scraping
        WebViewUserAgentManager.forceDesktopView(in: webView) { success in
            guard success else {
                cleanup()
                completion(.failure("Failed to load desktop view"))
                return
            }
                        
            // INCREASED WAIT TIME for cellular networks and ensure WebView stays active
            DispatchQueue.main.asyncAfter(deadline: .now() + 5.0) { // Increased to 5.0 seconds
                guard !handle.isCancelled else { return cleanup() }
                
                // Add readiness check before extraction to ensure page is fully loaded
                checkWebViewReadiness(in: webView) { isReady in
                    guard !handle.isCancelled else { return cleanup() }
                    guard isReady else {
                        cleanup()
                        completion(.failure("Page failed to load properly"))
                        return
                    }
                                        
                    // Use enhanced chapter extraction with retry capability
                    ChapterExtractionManager.findChapterLinksWithRetry(in: webView, retryCount: 3) { newChapterDict in
                        DispatchQueue.main.async {
                            cleanup() // Clean up after extraction is complete
                            guard !handle.isCancelled else { return }
                            
                            if let newChapterDict = newChapterDict {
                                let newChapters = processNewChapters(newChapterDict, for: title)
                                completion(.success(newChapters))
                            } else {
                                completion(.failure("No new chapters found"))
                            }
                        }
                    }
                }
            }
        }
    }
    
    // MARK: - WebView Readiness Check
    
    private static func checkWebViewReadiness(in webView: WKWebView, completion: @escaping (Bool) -> Void) {
        let readinessScript = """
        (function() {
            return {
                readyState: document.readyState,
                bodyExists: !!document.body,
                bodyTextLength: document.body ? document.body.textContent.length : 0,
                title: document.title,
                url: window.location.href,
                chapterLinks: document.querySelectorAll('a[href*="chapter"]').length,
                anyLinks: document.querySelectorAll('a').length,
                loaded: true
            };
        })();
        """
                
        webView.evaluateJavaScript(readinessScript) { result, error in
            if error != nil {
                completion(false)
                return
            }
            
            if let readinessInfo = result as? [String: Any] {
                let readyState = readinessInfo["readyState"] as? String
                let bodyExists = readinessInfo["bodyExists"] as? Bool
                let bodyTextLength = readinessInfo["bodyTextLength"] as? Int
                
                // More lenient criteria for readiness
                let isReady = readyState == "complete" && bodyExists == true && (bodyTextLength ?? 0) > 50
                
                completion(isReady)
            } else {
                completion(false)
            }
        }
    }
    
    // MARK: - Process New Chapters
    
    /// Adds chapters the title doesn't have yet and saves it. A chapter is new when no existing chapter
    /// has its URL, or, with `matchByChapterNumber`, its number. With `renumberByURL`, existing chapters
    /// also take the number and name the site now gives their URL, keeping their id, so downloads,
    /// bookmarks and read state stay with them.
    private static func processNewChapters(_ newChapterDict: [String: [String: String]], for existingTitle: Title,
                                           matchByChapterNumber: Bool = false, renumberByURL: Bool = false) -> [Chapter] {
        var newChapters: [Chapter] = []
        var renumbered = 0

        // Compare against the title as stored now, not the copy taken when the refresh started, so a
        // chapter downloaded or read while the site was being scraped keeps that change
        let stored = TitleStore.update(existingTitle.id) { title in
            var existingChapters = title.chapters

            for (chapterNumber, chapterData) in newChapterDict {
                // Skip chapters without a usable number, URL or title
                guard let number = Double(chapterKey: chapterNumber),
                      let url = chapterData["url"], !url.isEmpty,
                      let chapterTitle = chapterData["title"] else { continue }

                // Check if this chapter already exists by URL (or number)
                let existingIndex = existingChapters.firstIndex {
                    $0.url == url || (matchByChapterNumber && $0.chapterNumber == number)
                }

                if let existingIndex, renumberByURL {
                    let existing = existingChapters[existingIndex]
                    if existing.chapterNumber != number || existing.title != chapterTitle {
                        existingChapters[existingIndex] = existing.renumbered(number, title: chapterTitle)
                        renumbered += 1
                    }
                } else if existingIndex == nil {
                    newChapters.append(Chapter(
                        chapterNumber: number,
                        url: url,
                        title: chapterTitle,
                        uploadDate: chapterData["upload_date"],
                        isDownloaded: false,
                        isRead: false
                    ))
                }
            }

            guard !newChapters.isEmpty || renumbered > 0 else { return false }
            // Newest first
            title.chapters = (existingChapters + newChapters).sorted { $0.chapterNumber > $1.chapterNumber }
            return true
        }

        if stored == nil {
            print("Refresh: \(existingTitle.title) is no longer in the library, nothing saved")
            return []
        }
        if renumbered > 0 {
            print("Refresh: renumbered \(renumbered) chapters of \(existingTitle.title) to match the site")
        }
        return newChapters
    }
    
}
