//
//  ImageExtractionCoordinator.swift
//  MangaDen
//
//  Created by Brody Wells on 10/7/25.
//

import WebKit
import UIKit

// MARK: - Data Structures
struct EnhancedImageInfo {
    let src: String
    let width: Int
    let height: Int
    let position: Double
    let alt: String
    let className: String
    let id: String
}

struct PositionedImageInfo: Codable {
    let src: String
    let width: Int
    let height: Int
    let position: Double
}

struct ExtractionResult {
    let strategy: Int
    let images: [EnhancedImageInfo]
}


@MainActor
class ImageExtractionCoordinator: ObservableObject {
    @Published var images: [UIImage] = []
    private var extractionResults: [ExtractionResult] = []
    private let extractionStrategies = ImageExtractionStrategies()
    @Published var extractionProgress: String = ""
    
    // MARK: - Cancellation & State Tracking
    var isCancelled = false
    var isExtracting = false
    /// True while the page is a "verify you are human" check (set by the last site extraction)
    private(set) var blockedBySecurityCheck = false
    /// The site whose check blocked the last extraction, e.g. "batcave.biz"
    private(set) var blockedSiteHost: String?

    static func siteHost(of url: URL?) -> String? {
        guard let host = url?.host?.lowercased() else { return nil }
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }
    private var currentExtractionTask: Task<Void, Never>?
    private var currentDownloadTask: Task<Void, Never>?
    
    // MARK: - Image Cache (merged from ImageCacheManager)
    private var imageCache: [String: UIImage] = [:]

    /// Browser identity and cookies for image requests to sites behind a "verify you are human" check
    private struct BrowserSession {
        let siteHost: String
        let userAgent: String?
        let cookies: [HTTPCookie]

        func covers(_ url: URL) -> Bool {
            guard let host = url.host else { return false }
            return host == siteHost || host.hasSuffix("." + siteHost)
        }

        /// The Cookie header the web view itself would send to this URL
        func cookieHeader(for url: URL) -> String? {
            guard let host = url.host else { return nil }
            let matching = cookies.filter { cookie in
                let domain = cookie.domain.hasPrefix(".") ? String(cookie.domain.dropFirst()) : cookie.domain
                let domainMatches = host == domain || (cookie.domain.hasPrefix(".") && host.hasSuffix("." + domain))
                return domainMatches && url.path.hasPrefix(cookie.path)
            }
            return HTTPCookie.requestHeaderFields(with: matching)["Cookie"]
        }
    }
    private var browserSession: BrowserSession?
    
    private func getCachedImage(for key: String) -> UIImage? {
        return imageCache[key]
    }
    
    private func cacheImage(_ image: UIImage, for key: String) {
        imageCache[key] = image
    }
    
    func clearCache() {
        imageCache.removeAll()
        // The last chapter's pages, which otherwise stay in memory until the next chapter loads
        images = []
    }
    
    // MARK: - Progress Updates
    private func updateProgress(_ message: String) {
        Task { @MainActor in
            self.extractionProgress = message
            print("EXTRACTION PROGRESS: \(message)")
        }
    }
    
    // MARK: - Execute All Strategies
        
    func executeAllExtractionStrategies(webView: WKWebView, allowSiteSpecific: Bool = true, onComplete: @escaping (Bool) -> Void) {
        // Reset cancellation state at start
        isCancelled = false
        isExtracting = true
        blockedBySecurityCheck = false
        blockedSiteHost = nil

        // Sites with a dedicated extractor skip the generic strategies
        if allowSiteSpecific, let site = ScrapedSite(url: webView.url), site.isChapterPage(webView.url) {
            executeSiteExtraction(site, webView: webView, onComplete: onComplete)
            return
        }

        let dispatchGroup = DispatchGroup()
        var strategyResults: [ExtractionResult] = []
        var completedStrategies = 0
        
        updateProgress("Starting extraction strategies...")
        print("EXTRACTION: Starting all extraction strategies")
        
        // Execute strategies 1-3 first
        let strategies = [
            extractionStrategies.attemptExtractionStrategy1,
            extractionStrategies.attemptExtractionStrategy2,
            extractionStrategies.attemptExtractionStrategy3
        ]
        
        for (index, strategy) in strategies.enumerated() {
            // Check for cancellation before starting each strategy
            if isCancelled {
                print("EXTRACTION: Cancellation detected - stopping strategy execution")
                self.isExtracting = false
                onComplete(false)
                return
            }
            
            dispatchGroup.enter()
            print("EXTRACTION: Starting Strategy \(index + 1)")
            
            strategy(webView) { images in
                // Check for cancellation before processing results
                if !self.isCancelled {
                    strategyResults.append(ExtractionResult(strategy: index + 1, images: images))
                    completedStrategies += 1
                    print("EXTRACTION: Strategy \(index + 1) completed with \(images.count) images (completed: \(completedStrategies)/3)")
                } else {
                    print("EXTRACTION: Strategy \(index + 1) results ignored due to cancellation")
                }
                dispatchGroup.leave()
            }
        }
        
        dispatchGroup.notify(queue: .main) { [weak self] in
            guard let self = self else {
                onComplete(false)
                return
            }
            
            // Check for cancellation before proceeding
            if self.isCancelled {
                print("EXTRACTION: Cancellation detected after strategies 1-3")
                self.isExtracting = false
                onComplete(false)
                return
            }
            
            print("EXTRACTION: ALL STRATEGIES 1-3 COMPLETED")
            let totalImages = strategyResults.reduce(0) { $0 + $1.images.count }
            let maxImagesFromSingleStrategy = strategyResults.map { $0.images.count }.max() ?? 0
            
            print("EXTRACTION: Strategies 1-3 found \(totalImages) total images")
            for result in strategyResults {
                print("EXTRACTION: Strategy \(result.strategy) found \(result.images.count) images")
            }
            
            // Only try Strategy 0 if no single strategy found more than 13 images
            let shouldTryStrategy0 = maxImagesFromSingleStrategy <= 13
            
            if shouldTryStrategy0 {
                self.updateProgress("Starting page extraction...")
                print("EXTRACTION: Strategy 0 TRIGGERED - No strategy found more than 13 images (max: \(maxImagesFromSingleStrategy))")
                print("EXTRACTION: STARTING Strategy 0 - Page Menu Extraction")
                
                // Store Strategy 0 task for cancellation
                self.currentExtractionTask = Task { [weak self] in
                    // Check for cancellation before starting Strategy 0
                    if Task.isCancelled || self?.isCancelled == true {
                        print("EXTRACTION: Strategy 0 cancelled before starting")
                        self?.isExtracting = false
                        onComplete(false)
                        return
                    }
                    
                    self?.extractionStrategies.attemptExtractionStrategy0(
                        webView: webView,
                        isCancelled: { [weak self] in
                            return self?.isCancelled == true
                        },
                        progressUpdate: { [weak self] progress in
                            // Forward progress updates to the coordinator's updateProgress method
                            self?.updateProgress(progress)
                        },
                        completion: { [weak self] strategy0Images in
                            guard let self = self else {
                                onComplete(false)
                                return
                            }
                            
                            // Check for cancellation before processing Strategy 0 results
                            if !self.isCancelled {
                                self.updateProgress("Extraction completed - found \(strategy0Images.count) images")
                                print("EXTRACTION: Strategy 0 COMPLETED - Found \(strategy0Images.count) images")
                                strategyResults.append(ExtractionResult(strategy: 0, images: strategy0Images))
                                
                                let allImages = strategyResults.flatMap { $0.images }
                                print("EXTRACTION: FINAL RESULTS - \(allImages.count) total images after Strategy 0")
                                
                                if allImages.isEmpty {
                                    self.updateProgress("No pages found yet...")
                                    print("EXTRACTION: No images found after all strategies")
                                    onComplete(false)
                                } else {
                                    self.updateProgress("Processing \(allImages.count) images...")
                                    print("EXTRACTION: Processing and downloading \(allImages.count) images")
                                    self.processAndDownloadImages(allImages, onComplete: onComplete)
                                }
                            } else {
                                print("EXTRACTION: Strategy 0 results ignored due to cancellation")
                                onComplete(false)
                            }
                            
                            self.isExtracting = false
                        }
                    )
                }
            } else {
                let allImages = strategyResults.flatMap { $0.images }
                self.updateProgress("Found \(allImages.count) images - processing...")
                print("EXTRACTION: Sufficient images found (max: \(maxImagesFromSingleStrategy) per strategy), skipping Strategy 0")
                
                if allImages.isEmpty {
                    self.updateProgress("No pages found yet...")
                    print("EXTRACTION: No images found in strategies 1-3")
                    self.isExtracting = false
                    onComplete(false)
                } else {
                    self.updateProgress("Processing \(allImages.count) images...")
                    print("EXTRACTION: Processing and downloading \(allImages.count) images from strategies 1-3")
                    self.processAndDownloadImages(allImages) { success in
                        onComplete(success)
                        self.isExtracting = false
                    }
                }
            }
        }
    }
    
    // MARK: - Sites With Their Own Chapter Scripts

    private func executeSiteExtraction(_ site: ScrapedSite, webView: WKWebView, onComplete: @escaping (Bool) -> Void) {
        updateProgress("Finding pages...")
        print("EXTRACTION: Using \(site.name) page extraction")

        extractionStrategies.attemptSiteExtraction(site: site, webView: webView) { [weak self] pages, blockedByCheck in
            guard let self else {
                onComplete(false)
                return
            }
            if self.isCancelled {
                self.isExtracting = false
                onComplete(false)
                return
            }
            if blockedByCheck {
                // A "verify you are human" page: the generic strategies can't find anything on it
                // either. When the check clears the page reloads and the reader extracts again.
                self.blockedSiteHost = Self.siteHost(of: webView.url)
                self.updateProgress("Waiting for \(self.blockedSiteHost ?? "the site")'s security check...")
                self.blockedBySecurityCheck = true
                self.isExtracting = false
                onComplete(false)
                return
            }
            if pages.isEmpty {
                // Layout changed or the reader didn't render: fall back to the generic strategies
                print("EXTRACTION: \(site.name) extraction found nothing, falling back to generic strategies")
                self.executeAllExtractionStrategies(webView: webView, allowSiteSpecific: false, onComplete: onComplete)
                return
            }
            self.captureBrowserSession(from: webView) {
                self.downloadImagesInOrder(pages) { success in
                    self.isExtracting = false
                    onComplete(success)
                }
            }
        }
    }

    /// On sites behind a "verify you are human" check the page images sit behind the same check,
    /// so image requests must carry the reader's own browser identity and its verification cookie
    private func captureBrowserSession(from webView: WKWebView, then next: @escaping () -> Void) {
        guard let url = webView.url, let host = url.host,
              WebViewUserAgentManager.needsDefaultUserAgent(url) else {
            browserSession = nil
            next()
            return
        }
        webView.evaluateJavaScript("navigator.userAgent") { [weak self] result, _ in
            webView.configuration.websiteDataStore.httpCookieStore.getAllCookies { cookies in
                DispatchQueue.main.async {
                    guard let self else { return }
                    // Page images can come from a subdomain (cdn.<site>), so keep the site's root host
                    let siteHost = host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
                    self.browserSession = BrowserSession(
                        siteHost: siteHost,
                        userAgent: result as? String,
                        cookies: cookies
                    )
                    next()
                }
            }
        }
    }

    /// Downloads pages whose order is already known, a few at a time, retrying each page.
    /// Publishes the pages that downloaded, in their original order.
    private func downloadImagesInOrder(_ pages: [EnhancedImageInfo], onComplete: @escaping (Bool) -> Void) {
        let total = pages.count
        updateProgress("Downloading \(total) pages...")

        currentDownloadTask = Task { [weak self] in
            guard let self else {
                onComplete(false)
                return
            }

            var images = [UIImage?](repeating: nil, count: total)
            var finished = 0

            // Two rounds: the second retries pages that failed every attempt in the first
            for round in 0..<2 {
                let pending = images.indices.filter { images[$0] == nil }
                if pending.isEmpty || self.isCancelled || Task.isCancelled { break }
                if round > 0 {
                    print("DOWNLOAD: Retrying \(pending.count) failed pages")
                    try? await Task.sleep(nanoseconds: 3_000_000_000)
                }

                await withTaskGroup(of: (Int, UIImage?).self) { group in
                    let maxConcurrent = 4
                    var queue = pending[...]

                    func enqueueNext() {
                        guard let index = queue.popFirst() else { return }
                        group.addTask { (index, await self.downloadPage(pages[index])) }
                    }

                    for _ in 0..<maxConcurrent { enqueueNext() }
                    for await (index, image) in group {
                        if let image {
                            images[index] = image
                            finished += 1
                            self.updateProgress("Downloading page \(finished) of \(total)...")
                        }
                        if self.isCancelled || Task.isCancelled {
                            group.cancelAll()
                            break
                        }
                        enqueueNext()
                    }
                }
            }

            if self.isCancelled || Task.isCancelled {
                onComplete(false)
                return
            }

            let downloaded = images.compactMap { $0 }
            if downloaded.count < total {
                let missing = images.indices.filter { images[$0] == nil }.map { Int(pages[$0].position) }
                print("DOWNLOAD: Pages that could not be downloaded: \(missing)")
            }
            if downloaded.isEmpty {
                self.updateProgress("Download failed - no images")
                onComplete(false)
            } else {
                self.updateProgress("Download completed - \(downloaded.count) of \(total) pages ready")
                self.images = downloaded
                onComplete(true)
            }
        }
    }

    private func downloadPage(_ page: EnhancedImageInfo) async -> UIImage? {
        if let cached = getCachedImage(for: page.src) {
            return cached
        }
        for attempt in 0..<3 {
            if isCancelled || Task.isCancelled { return nil }
            if attempt > 0 {
                try? await Task.sleep(nanoseconds: UInt64(attempt) * 1_000_000_000)
            }
            if let image = await attemptImageDownload(imageInfo: page, useAlternativeHeaders: attempt == 2) {
                return image
            }
        }
        return nil
    }

    // MARK: - Image Processing

    private func processAndDownloadImages(_ imageInfos: [EnhancedImageInfo], onComplete: ((Bool) -> Void)? = nil) {
        // Check for cancellation before starting
        if isCancelled {
            print("Image processing cancelled before starting")
            onComplete?(false)
            return
        }
        
        print("Processing \(imageInfos.count) images...")
        
        // ENHANCED FILTERING - remove GIFs and obviously broken images
        let filteredImages = imageInfos.filter { image in
            // Remove images with obviously invalid URLs
            guard !image.src.isEmpty,
                  image.src.hasPrefix("http"),
                  !image.src.contains("+Math.random()"),
                  !image.src.contains("javascript:"),
                  !image.src.contains("data:text/html") else {
                return false
            }
            
            // REMOVE GIFs - check file extension and Content-Type if available
            let lowercasedSrc = image.src.lowercased()
            if lowercasedSrc.hasSuffix(".gif") ||
               lowercasedSrc.contains(".gif?") ||
               lowercasedSrc.contains("content-type=image/gif") ||
               lowercasedSrc.contains("format=gif") {
                print("FILTERED OUT: GIF image - \(image.src)")
                return false
            }
            
            // Keep images that pass basic URL validation and are not GIFs
            return true
        }
        
        print("After filtering: \(filteredImages.count) images (GIFs removed)")
        
        if filteredImages.isEmpty {
            print("No images passed filtering, trying with non-GIF images only...")
            let nonGifImages = imageInfos.filter { !$0.src.lowercased().contains(".gif") }
            
            if nonGifImages.isEmpty {
                print("No non-GIF images available either")
                onComplete?(false)
                return
            }
            
            // Process non-GIF images directly
            let sortedNonGifImages = intelligentImageSorting(nonGifImages)
            downloadImagesWithRetry(from: sortedNonGifImages, onComplete: onComplete)
            return
        }
        
        let sortedImages = intelligentImageSorting(filteredImages)
        print("Final order: \(sortedImages.count) images")
        
        // Use new retry-based download system
        downloadImagesWithRetry(from: sortedImages, onComplete: onComplete)
    }
    
    // MARK: - Smart Download with Retry Logic
    
    private func downloadImagesWithRetry(from imageInfos: [EnhancedImageInfo], onComplete: ((Bool) -> Void)? = nil) {
        updateProgress("Downloading \(imageInfos.count) images...")
        print("DOWNLOAD: Starting download of \(imageInfos.count) images")
        
        retryFailedDownloads(imageInfos: imageInfos) { [weak self] downloadedImages in
            guard let self = self else {
                onComplete?(false)
                return
            }
            
            Task { @MainActor in
                if downloadedImages.isEmpty {
                    self.updateProgress("Download failed - no images")
                    print("DOWNLOAD: No images could be downloaded after retries")
                    onComplete?(false)
                } else {
                    self.updateProgress("Download completed - \(downloadedImages.count) images ready")
                    print("DOWNLOAD: SUCCESS - Setting \(downloadedImages.count) images to display")
                    self.images = downloadedImages
                    onComplete?(true)
                }
                
                // RESET extracting flag when download completes
                self.isExtracting = false
                print("DOWNLOAD: Extraction flag reset - isExtracting = false")
            }
        }
    }
    
    private func retryFailedDownloads(imageInfos: [EnhancedImageInfo], attempt: Int = 1, maxAttempts: Int = 3, onComplete: @escaping ([UIImage]) -> Void) {
        guard attempt <= maxAttempts else {
            print("DOWNLOAD: Max retry attempts reached")
            onComplete([])
            return
        }
        
        print("DOWNLOAD: Retry attempt \(attempt)/\(maxAttempts)")
        
        // Try different approaches based on attempt number
        let useAlternativeHeaders = attempt > 1
        let delay = attempt == 1 ? 0.0 : Double(attempt) * 2.0
        
        // Store download task for cancellation
        currentDownloadTask = Task { [weak self] in
            if Task.isCancelled || self?.isCancelled == true {
                print("DOWNLOAD: Cancellation detected during retry")
                onComplete([])
                return
            }
            
            if delay > 0 {
                try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
                
                if Task.isCancelled || self?.isCancelled == true {
                    print("DOWNLOAD: Cancellation detected during retry delay")
                    onComplete([])
                    return
                }
            }
            
            var downloadedImages: [UIImage] = []
            let totalImages = imageInfos.count
            
            for (index, imageInfo) in imageInfos.enumerated() {
                if Task.isCancelled || self?.isCancelled == true {
                    print("DOWNLOAD: Cancellation detected during image download")
                    break
                }
                
                // Update progress
                self?.updateProgress("Downloading image \(index + 1) of \(totalImages)...")
                
                print("DOWNLOAD: [\(index + 1)/\(totalImages)] Attempting: \(imageInfo.src)")
                
                // Check cache first
                if let cachedImage = self?.getCachedImage(for: imageInfo.src) {
                    print("DOWNLOAD: [\(index + 1)] Using cached image")
                    downloadedImages.append(cachedImage)
                    continue
                }
                
                // Attempt download with appropriate headers
                if let image = await self?.attemptImageDownload(imageInfo: imageInfo, useAlternativeHeaders: useAlternativeHeaders) {
                    downloadedImages.append(image)
                }
            }
            
            if downloadedImages.isEmpty && attempt < maxAttempts {
                // Try again with different approach
                self?.retryFailedDownloads(imageInfos: imageInfos, attempt: attempt + 1, maxAttempts: maxAttempts, onComplete: onComplete)
            } else {
                onComplete(downloadedImages)
            }
        }
    }
    
    private func attemptImageDownload(imageInfo: EnhancedImageInfo, useAlternativeHeaders: Bool = false) async -> UIImage? {
        guard let url = URL(string: imageInfo.src) else {
            print("DOWNLOAD: Invalid URL: \(imageInfo.src)")
            return nil
        }
        
        do {
            var request = URLRequest(url: url)
            request.timeoutInterval = 30.0
            request.cachePolicy = .reloadIgnoringLocalCacheData
            
            if useAlternativeHeaders {
                // Alternative headers that might work better
                request.setValue("text/html,application/xhtml+xml,application/xml;q=0.9,image/webp,*/*;q=0.8", forHTTPHeaderField: "Accept")
                request.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36", forHTTPHeaderField: "User-Agent")
            } else {
                // Default iOS Safari headers
                request.setValue("image/webp,image/apng,image/*,*/*;q=0.8", forHTTPHeaderField: "Accept")
                request.setValue(WebViewUserAgentManager.mobileUserAgent, forHTTPHeaderField: "User-Agent")
            }
            
            // CRITICAL: Set referer to manga site to avoid 403 errors. Sites with their own
            // scraper serve images from their own domain; others keep the MangaFire referer.
            request.setValue(ScrapedSite(url: url)?.referer ?? "https://mangafire.to", forHTTPHeaderField: "Referer")
            request.setValue("en-US,en;q=0.9", forHTTPHeaderField: "Accept-Language")
            request.setValue("keep-alive", forHTTPHeaderField: "Connection")

            if let session = browserSession, session.covers(url) {
                // Same identity and cookies as the reader page, or the site's check blocks the image
                if let userAgent = session.userAgent {
                    request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
                }
                if let cookieHeader = session.cookieHeader(for: url) {
                    request.httpShouldHandleCookies = false
                    request.setValue(cookieHeader, forHTTPHeaderField: "Cookie")
                }
                request.setValue("image/webp,image/apng,image/*,*/*;q=0.8", forHTTPHeaderField: "Accept")
            }
            
            print("DOWNLOAD: Downloading from: \(url)")
            
            let (data, response) = try await URLSession.shared.data(for: request)
            
            // Check if we got a valid response
            if let httpResponse = response as? HTTPURLResponse {
                print("DOWNLOAD: HTTP Status: \(httpResponse.statusCode)")
                
                if httpResponse.statusCode == 200, let image = UIImage(data: data) {
                    // FINAL SIZE FILTER - check actual downloaded image size
                    if image.size.width <= 100.0 && image.size.height <= 100.0 {
                        print("DOWNLOAD: FILTERED OUT - Logo sized image: \(image.size)")
                        return nil // Skip this image
                    }
                    
                    // Cache the downloaded image
                    cacheImage(image, for: imageInfo.src)
                    print("DOWNLOAD: SUCCESS - Image size: \(image.size)")
                    return image
                } else if httpResponse.statusCode == 403 {
                    print("DOWNLOAD: 403 Forbidden - access denied")
                    // Try alternative approach on next retry
                    return nil
                } else {
                    print("DOWNLOAD: FAILED - Invalid status code")
                }
            } else {
                print("DOWNLOAD: FAILED - No HTTP response")
            }
        } catch {
            // Don't report cancellation as an error
            if error is CancellationError {
                print("DOWNLOAD: Cancelled")
                return nil
            }
            print("DOWNLOAD: ERROR: \(error.localizedDescription)")
        }
        
        return nil
    }
    
    private func intelligentImageSorting(_ images: [EnhancedImageInfo]) -> [EnhancedImageInfo] {
        var sortedImages = images
        
        // First, group by base image (remove size variants)
        let groupedImages = groupByBaseImage(images)
        
        // Use the highest quality version from each group
        let deduplicatedImages = selectBestQualityFromGroups(groupedImages)
        
        print("=== After deduplication: \(deduplicatedImages.count) unique images ===")
        
        // Patterns for extracting meaningful page numbers - EXCLUDE GIFs
        let patterns = [
            // Blogspot patterns - match the number before image extensions (excluding gif)
            try? NSRegularExpression(pattern: "/(\\d+)\\.(jpg|jpeg|png|webp)$", options: []),
            try? NSRegularExpression(pattern: "/(\\d+)\\.(jpg|jpeg|png|webp)\\?", options: []),
            try? NSRegularExpression(pattern: "/(\\d+)\\.(jpg|jpeg|png|webp)", options: []),
            
            // Other common patterns - exclude gif
            try? NSRegularExpression(pattern: "/(l\\d+)\\.(jpg|jpeg|png|webp)", options: []),
            try? NSRegularExpression(pattern: "l(\\d+)\\.(jpg|jpeg|png|webp)", options: []),
            try? NSRegularExpression(pattern: "_(\\d+)\\.(jpg|jpeg|png|webp)", options: []),
            try? NSRegularExpression(pattern: "page[_-]?(\\d+)", options: [.caseInsensitive]),
        ]
        
        var imageClassifications: [(image: EnhancedImageInfo, pageNumber: Int?, isMeaningful: Bool)] = []
        
        for image in deduplicatedImages {
            let pageNumber = extractPageNumber(from: image.src, using: patterns)
            let isMeaningful = isMeaningfulPageNumber(in: image.src, pageNumber: pageNumber)
            
            imageClassifications.append((image, pageNumber, isMeaningful))
            
            if let pageNumber = pageNumber, isMeaningful {
                print("Image: \(pageNumber) - MEANINGFUL - \(image.src)")
            } else if let pageNumber = pageNumber {
                print("Image: \(pageNumber) - RANDOM - \(image.src)")
            } else {
                print("Image: NO NUMBER - \(image.src)")
            }
        }
        
        // Sort with priority: meaningful page numbers > DOM position
        let sortedClassifications = imageClassifications.sorted { item1, item2 in
            let (image1, num1, meaningful1) = item1
            let (image2, num2, meaningful2) = item2
            
            // Both have meaningful page numbers
            if meaningful1 && meaningful2, let num1 = num1, let num2 = num2 {
                return num1 < num2
            }
            // Only image1 has meaningful page number
            else if meaningful1 {
                return true
            }
            // Only image2 has meaningful page number
            else if meaningful2 {
                return false
            }
            // Neither has meaningful page numbers, use DOM position
            else {
                return image1.position < image2.position
            }
        }
        
        // Extract just the images from the sorted classifications
        sortedImages = sortedClassifications.map { $0.image }
        
        print("=== Final order ===")
        for (index, classification) in sortedClassifications.enumerated() {
            if let pageNumber = classification.pageNumber, classification.isMeaningful {
                print("Sorted \(index): \(pageNumber) - \(classification.image.src)")
            } else {
                print("Sorted \(index): NO MEANINGFUL NUMBER - \(classification.image.src)")
            }
        }
        
        return sortedImages
    }

    private func isMeaningfulPageNumber(in url: String, pageNumber: Int?) -> Bool {
        guard let pageNumber = pageNumber else { return false }
        
        // For blogspot URLs, check if the number appears right before the extension
        if url.contains("blogger.googleusercontent.com") {
            let patterns = [
                "/\(pageNumber)\\.jpg",
                "/\(pageNumber)\\.webp",
                "/\(pageNumber)\\.png",
                "/\(String(format: "%02d", pageNumber))\\.jpg",
                "/\(String(format: "%02d", pageNumber))\\.webp",
                "/\(String(format: "%02d", pageNumber))\\.png"
            ]
            
            for pattern in patterns {
                if url.contains(pattern) {
                    return true
                }
            }
            
            // Also check if it's in the final path component
            if let lastPath = URL(string: url)?.lastPathComponent {
                let numberFormats = [
                    "\(pageNumber).jpg", "\(pageNumber).webp", "\(pageNumber).png",
                    "\(String(format: "%02d", pageNumber)).jpg", "\(String(format: "%02d", pageNumber)).webp", "\(String(format: "%02d", pageNumber)).png"
                ]
                for format in numberFormats {
                    if lastPath == format || lastPath.hasSuffix(format) {
                        return true
                    }
                }
            }
        }
        
        return false
    }

    private func extractPageNumber(from url: String, using patterns: [NSRegularExpression?]) -> Int? {
        // First, check if this is a GIF and return nil immediately
        let lowercasedUrl = url.lowercased()
        if lowercasedUrl.hasSuffix(".gif") || lowercasedUrl.contains(".gif?") {
            return nil
        }
        
        for pattern in patterns.compactMap({ $0 }) {
            let matches = pattern.matches(in: url, options: [], range: NSRange(location: 0, length: url.count))
            if let match = matches.last {
                let range = Range(match.range(at: 1), in: url)!
                let numberString = String(url[range])
                // Handle "l003" format by removing the 'l' prefix if present
                let cleanNumberString = numberString.replacingOccurrences(of: "^l", with: "", options: .regularExpression)
                if let number = Int(cleanNumberString) {
                    return number
                }
            }
        }
        return nil
    }
    
    private func groupByBaseImage(_ images: [EnhancedImageInfo]) -> [String: [EnhancedImageInfo]] {
        var groups: [String: [EnhancedImageInfo]] = [:]
        
        for image in images {
            let baseUrl = getBaseImageUrl(image.src)
            if groups[baseUrl] == nil {
                groups[baseUrl] = []
            }
            groups[baseUrl]?.append(image)
        }
        
        return groups
    }

    private func getBaseImageUrl(_ url: String) -> String {
        // Remove size parameters from blogspot URLs
        // Example: /s1600/03.jpg -> /03.jpg, /s1190/03.jpg -> /03.jpg
        let pattern = "/s\\d+/"
        if let regex = try? NSRegularExpression(pattern: pattern) {
            let range = NSRange(location: 0, length: url.count)
            return regex.stringByReplacingMatches(in: url, options: [], range: range, withTemplate: "/")
        }
        return url
    }

    private func selectBestQualityFromGroups(_ groups: [String: [EnhancedImageInfo]]) -> [EnhancedImageInfo] {
        var bestImages: [EnhancedImageInfo] = []
        
        for (_, images) in groups {
            // Prefer larger images (s1600 > s1190 > s1200)
            if let bestImage = selectBestQualityImage(images) {
                bestImages.append(bestImage)
            }
        }
        
        return bestImages
    }

    private func selectBestQualityImage(_ images: [EnhancedImageInfo]) -> EnhancedImageInfo? {
        // Priority order: s1600 (largest) > s1200 > s1190 > others
        let qualityOrder = ["s1600", "s1200", "s1190"]
        
        for quality in qualityOrder {
            if let image = images.first(where: { $0.src.contains("/\(quality)/") }) {
                return image
            }
        }
        
        // If no size found, return the first one
        return images.first
    }
    
    // MARK: - Retry Logic
    
    func attemptImageExtraction(attempt: Int, maxAttempts: Int, webView: WKWebView, onComplete: ((Bool) -> Void)? = nil) {
        // Check for cancellation AND if extraction is already running
        if isCancelled || isExtracting {
            print("RETRY: Cancellation detected or extraction already in progress - stopping retry logic")
            onComplete?(false)
            return
        }
        
        // Site extractors wait for the page themselves, so only later attempts back off
        let hasSiteExtractor = ScrapedSite.isChapterPage(webView.url)
        let delay = hasSiteExtractor ? Double(attempt - 1) * 2.0 : Double(attempt) * 2.0

        print("RETRY: Attempt \(attempt) of \(maxAttempts) - waiting \(delay) seconds")
        
        updateProgress("Preparing extraction...")
        
        // Store the retry task for cancellation
        currentExtractionTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            
            // Check for cancellation after sleep
            if Task.isCancelled || self?.isCancelled == true || self?.isExtracting == true {
                print("RETRY: Cancellation detected or extraction in progress during retry delay")
                onComplete?(false)
                return
            }
            
            guard let self = self else {
                print("RETRY: Coordinator no longer available, stopping")
                onComplete?(false)
                return
            }
            
            print("RETRY: Starting extraction attempt \(attempt)")
            self.executeAllExtractionStrategies(webView: webView) { success in
                if success {
                    print("RETRY: SUCCESS on attempt \(attempt) - stopping retries")
                    onComplete?(true)
                } else if attempt >= maxAttempts {
                    print("RETRY: MAX ATTEMPTS REACHED (\(maxAttempts)) - giving up")
                    onComplete?(false)
                } else {
                    print("RETRY: Attempt \(attempt) failed, will retry")
                    self.attemptImageExtraction(attempt: attempt + 1, maxAttempts: maxAttempts, webView: webView, onComplete: onComplete)
                }
            }
        }
    }
    
    func cancelAllOperations() {
        isCancelled = true
        isExtracting = false
        currentExtractionTask?.cancel()
        currentDownloadTask?.cancel()
        print("ImageExtractionCoordinator: All operations cancelled")
    }

    func resetCancellation() {
        isCancelled = false
        isExtracting = false
        print("ImageExtractionCoordinator: Cancellation state reset")
    }
}
