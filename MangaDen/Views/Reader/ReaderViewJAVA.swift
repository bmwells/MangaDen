//
//  ReaderViewJAVA.swift
//  MangaDen
//
//  Created by Brody Wells on 9/2/25.
//

import SwiftUI
import WebKit
import Combine

@MainActor
class ReaderViewJava: NSObject, ObservableObject {
    @Published var images: [UIImage] = []
    @Published var isLoading: Bool = false
    @Published var error: String?
    @Published var downloadProgress: String = ""
    
    private let webViewManager = WebViewManager()
    private let extractionCoordinator = ImageExtractionCoordinator()
    
    // Cancellation support
    private var currentExtractionTask: Task<Void, Never>?
    private var isStopping = false
    private var isPaused = false
    private var hasExtractionStarted = false
    private var extractionFallbackTask: Task<Void, Never>?
    private var extractionRetryCount = 0
    private let maxExtractionRetries = 3

    /// Subscriptions for the reader's whole life. They hold the reader weakly, so it is freed (with
    /// its pages) once nothing else uses it, and they end with it.
    private var subscriptions = Set<AnyCancellable>()
    /// Subscriptions for the chapter being loaded, replaced by each `loadChapter`
    private var chapterSubscriptions = Set<AnyCancellable>()

    /// True while the chapter page is a "verify you are human" check
    var isBlockedBySecurityCheck: Bool { extractionCoordinator.blockedBySecurityCheck }
    var securityCheckMessage: String {
        "\(extractionCoordinator.blockedSiteHost ?? "The site") is asking to verify you are human. Open the issue in the Browser tab, complete the check, then try again."
    }
    
    override init() {
        super.init()
        // Set self as navigation delegate for webViewManager
        webViewManager.navigationDelegate = self
        
        // Set up progress observation from extraction coordinator
        setupProgressObservation()
        
        // Listen for pause/resume notifications
        setupPauseResumeObservers()
    }
    
    private func setupProgressObservation() {
        extractionCoordinator.$extractionProgress
            .receive(on: DispatchQueue.main)
            .sink { [weak self] progress in
                guard let self, !self.isStopping, !self.isPaused else { return }
                self.downloadProgress = progress
                print("ReaderViewJava: Progress update - \(progress)")
            }
            .store(in: &subscriptions)
    }
    
    private func setupPauseResumeObservers() {
        NotificationCenter.default.publisher(for: .downloadsPaused)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                print("ReaderViewJava: Received pause notification - stopping extraction")
                self?.pauseExtraction()
            }
            .store(in: &subscriptions)

        NotificationCenter.default.publisher(for: .downloadsResumed)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                print("ReaderViewJava: Received resume notification")
                self?.isPaused = false
            }
            .store(in: &subscriptions)
    }
    
    private func pauseExtraction() {
        print("ReaderViewJava: Pausing all extraction operations")
        isPaused = true
        isStopping = true
        
        // Cancel any ongoing extraction task
        currentExtractionTask?.cancel()
        currentExtractionTask = nil
        
        // Cancel fallback timer
        extractionFallbackTask?.cancel()
        extractionFallbackTask = nil
        
        // Cancel the extraction coordinator operations
        extractionCoordinator.cancelAllOperations()
        
        // Stop the WebView
        webViewManager.stopLoading()
        
        // Reset state without setting an error
        isLoading = false
        error = nil
        downloadProgress = ""
        
        // Clear images to ensure UI updates
        images = []
        
        print("ReaderViewJava: All extraction operations paused")
    }
    
    func loadChapter(url: URL) {
        // Reset pause state when starting new load
        isPaused = false
        isStopping = false
        hasExtractionStarted = false
        extractionRetryCount = 0
        
        print("ReaderViewJava: Loading chapter from URL: \(url)")
        isLoading = true
        error = nil
        images = []
        downloadProgress = "Starting chapter load..." // Initial progress
        
        // Reset cancellation state before starting new load
        extractionCoordinator.resetCancellation()
        
        webViewManager.loadChapter(url: url)
        
        // Set up a fallback timer in case extraction doesn't start
        setupExtractionFallbackTimer()
        
        // Observe this chapter's images, loading state and errors (replacing the last chapter's observers)
        chapterSubscriptions.removeAll()

        extractionCoordinator.$images
            .receive(on: DispatchQueue.main)
            .sink { [weak self] newImages in
                guard let self else { return }
                // Check if we're paused or in the process of stopping
                guard !self.isStopping && !self.isPaused else {
                    print("ReaderViewJava: Ignoring images received during pause/stop process")
                    return
                }
                print("ReaderViewJava: Received \(newImages.count) images from extraction coordinator")

                // Only update images if we actually got some
                guard !newImages.isEmpty else { return }
                self.images = newImages

                // If we have images and are still loading, update the state
                if self.isLoading {
                    print("ReaderViewJava: Images received, updating loading state to false")
                    self.isLoading = false
                    self.downloadProgress = "Chapter ready (\(newImages.count) pages)!"
                    self.error = nil
                }
            }
            .store(in: &chapterSubscriptions)

        webViewManager.$isLoading
            .receive(on: DispatchQueue.main)
            .sink { [weak self] loadingState in
                guard let self else { return }
                print("ReaderViewJava: WebView loading state: \(loadingState)")
                // Only update if we don't have images yet and not stopping/paused
                guard self.images.isEmpty && !self.isStopping && !self.isPaused else { return }
                self.isLoading = loadingState
                if loadingState {
                    self.downloadProgress = "Loading webpage..."
                } else if !self.hasExtractionStarted && self.images.isEmpty && !self.isStopping {
                    // WebView finished loading but extraction hasn't started
                    self.downloadProgress = "Webpage loaded, preparing extraction..."
                    // Force extraction start if it hasn't happened
                    self.forceStartExtractionIfNeeded()
                }
            }
            .store(in: &chapterSubscriptions)

        webViewManager.$error
            .receive(on: DispatchQueue.main)
            .sink { [weak self] newError in
                guard let self else { return }
                print("ReaderViewJava: WebView error: \(newError ?? "nil")")
                guard !self.isStopping && !self.isPaused else { return }
                self.error = newError
                if newError != nil {
                    self.isLoading = false
                    self.downloadProgress = "Error loading chapter"
                }
            }
            .store(in: &chapterSubscriptions)
    }

    private func setupExtractionFallbackTimer() {
        // Cancel any existing fallback task first
        extractionFallbackTask?.cancel()
        
        // Start a timer that will trigger extraction if it doesn't start within 5 seconds
        extractionFallbackTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 5_000_000_000) // 5 seconds
            
            // Check if extraction still hasn't started and we're not stopped/paused
            if let self = self, !self.hasExtractionStarted && !self.isStopping && !self.isPaused && self.images.isEmpty {
                print("ReaderViewJava: Fallback timer triggered - forcing extraction start")
                await MainActor.run {
                    self.downloadProgress = "Starting image extraction..."
                }
                self.forceStartExtractionIfNeeded()
            }
        }
    }

    private func forceStartExtractionIfNeeded() {
        guard let webView = webViewManager.webView else {
            print("ReaderViewJava: Cannot force extraction - WebView is nil")
            return
        }
        
        // Check if we're already in the process of extraction or stopping
        if hasExtractionStarted || isStopping || isPaused {
            return
        }
        
        print("ReaderViewJava: Forcing extraction start")
        startExtractionProcess(webView: webView)
    }
    
    func stopLoading() {
        print("ReaderViewJava: Stopping all loading and extraction")
        isStopping = true
        isPaused = false
        hasExtractionStarted = false
        extractionRetryCount = 0
        
        // Cancel fallback timer FIRST
        extractionFallbackTask?.cancel()
        extractionFallbackTask = nil
        
        // Cancel any ongoing extraction task
        currentExtractionTask?.cancel()
        currentExtractionTask = nil
        
        // Cancel the extraction coordinator operations and reset state
        extractionCoordinator.cancelAllOperations()
        extractionCoordinator.resetCancellation()
        
        // Stop the WebView and clear its content
        webViewManager.stopLoading()
        webViewManager.clearContent()
        
        // Reset state without setting an error
        isLoading = false
        error = nil
        downloadProgress = ""
        
        // Clear images to ensure UI updates
        images = []
        
        print("ReaderViewJava: All operations stopped")
    }
    
    func clearCache() {
        isStopping = true
        isPaused = false
        hasExtractionStarted = false
        extractionRetryCount = 0
        
        // Cancel fallback timer
        extractionFallbackTask?.cancel()
        extractionFallbackTask = nil
        
        // Stop WebView and clear its content ONLY (temporary web data)
        webViewManager.stopLoading()
        webViewManager.clearContent()
        webViewManager.clearCache()
        
        // Clear extraction coordinator cache (temporary extraction images)
        extractionCoordinator.clearCache()
        extractionCoordinator.cancelAllOperations()
        extractionCoordinator.resetCancellation()
        
        // Clear local temporary state but DON'T clear downloaded chapter data
        images = [] // Clear only the in-memory images from online reading
        currentExtractionTask = nil
        isStopping = false
        
        print("ReaderViewJava: Temporary online reading cache cleared")
    }
    
    // MARK: - Enhanced Extraction with Retry Logic
    
    private func handleExtractionRetry(webView: WKWebView, reason: String) {
        extractionRetryCount += 1
        
        if extractionRetryCount > maxExtractionRetries {
            print("ReaderViewJava: Max extraction retries reached (\(maxExtractionRetries))")
            Task { @MainActor in
                self.isLoading = false
                self.downloadProgress = "Failed to extract images"
                self.error = self.isBlockedBySecurityCheck ? self.securityCheckMessage : "Could not load images after multiple attempts"
            }
            return
        }
        
        print("ReaderViewJava: Retry \(extractionRetryCount)/\(maxExtractionRetries) - \(reason)")
        
        Task { @MainActor in
            self.downloadProgress = "Retrying extraction (\(extractionRetryCount)/\(maxExtractionRetries))..."
        }
        
        // Wait before retrying (longer delay for later retries)
        let delay = Double(extractionRetryCount) * 3.0
        
        currentExtractionTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            
            if Task.isCancelled || self?.isStopping == true || self?.isPaused == true {
                return
            }
            
            self?.performExtraction(webView: webView, isRetry: true)
        }
    }
}

extension ReaderViewJava: WKNavigationDelegate {
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        // Check if we're paused or in the process of stopping before starting extraction
        if isStopping || isPaused {
            print("ReaderViewJava: Ignoring page load completion - paused or stopping in progress")
            return
        }
        
        print("ReaderViewJava: Page loaded successfully, waiting for content to render before extraction...")
        
        // Make sure we have a valid web view
        guard let webView = webViewManager.webView else {
            print("ReaderViewJava: ERROR: WebView is nil in didFinish navigation")
            self.error = "WebView failed to load properly"
            self.isLoading = false
            return
        }
        
        // Check if operation was cancelled or paused before starting extraction
        if extractionCoordinator.isCancelled || isStopping || isPaused {
            print("ReaderViewJava: Extraction cancelled/paused before starting")
            self.isLoading = false
            self.error = "Download was cancelled or paused"
            return
        }
        
        // Wait a bit longer before starting extraction to ensure DOM is fully populated
        // This gives time for JavaScript to execute and lazy-loaded images to appear
        DispatchQueue.main.asyncAfter(deadline: .now() + renderDelay(for: webView)) { [weak self] in
            guard let self = self else { return }
            
            // Double-check cancellation state after delay
            if self.extractionCoordinator.isCancelled || self.isStopping || self.isPaused {
                print("ReaderViewJava: Extraction cancelled/paused after initial delay")
                return
            }
            
            print("ReaderViewJava: Starting multi-strategy image extraction after render delay...")
            self.startExtractionProcess(webView: webView)
        }
    }
    
    /// Seconds to let a page render before extracting. Site extractors (MangaFire, ReadComicsOnline) wait for the
    /// page themselves, so they start right away.
    private func renderDelay(for webView: WKWebView) -> Double {
        ScrapedSite.isChapterPage(webView.url) ? 0 : 2.0
    }

    private func startExtractionProcess(webView: WKWebView) {
        // Mark extraction as started
        hasExtractionStarted = true
        
        // Cancel fallback timer since extraction is starting
        extractionFallbackTask?.cancel()
        extractionFallbackTask = nil
        
        performExtraction(webView: webView, isRetry: false)
    }
    
    private func performExtraction(webView: WKWebView, isRetry: Bool) {
        // Store the extraction task for potential cancellation
        let delay = renderDelay(for: webView)
        currentExtractionTask = Task { [weak self] in
            // Add a small delay to ensure the page is fully rendered
            if delay > 0 {
                try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            }

            // Check for cancellation/pause after delay
            if Task.isCancelled || self?.extractionCoordinator.isCancelled == true ||
               self?.isStopping == true || self?.isPaused == true {
                print("ReaderViewJava: Extraction cancelled/paused during delay")
                await MainActor.run {
                    self?.isLoading = false
                    self?.error = "Download was cancelled or paused"
                }
                return
            }
            
            print("ReaderViewJava: Starting extraction coordinator process")
            
            self?.extractionCoordinator.attemptImageExtraction(attempt: 1, maxAttempts: 2, webView: webView) { [weak self] success in
                print("ReaderViewJava: Extraction completed with success: \(success)")
                
                Task { @MainActor in
                    // Only update state if not cancelled, stopping, or paused
                    if self?.extractionCoordinator.isCancelled != true &&
                       self?.isStopping != true &&
                       self?.isPaused != true {
                        
                        if success {
                            print("ReaderViewJava: Extraction successful, updating loading state")
                            self?.isLoading = false
                            self?.downloadProgress = ""
                            self?.error = nil
                        } else {
                            // Check if we have some images but extraction reported failure
                            if let images = self?.images, !images.isEmpty {
                                print("ReaderViewJava: Extraction reported failure but we have \(images.count) images - accepting partial success")
                                self?.isLoading = false
                                self?.downloadProgress = "Chapter ready (\(images.count) pages)!"
                                self?.error = nil
                            } else {
                                // No images at all - retry if we haven't exceeded max retries
                                let retryCount = self?.extractionRetryCount ?? 0
                                let maxRetries = self?.maxExtractionRetries ?? 3
                                
                                if retryCount < maxRetries {
                                    print("ReaderViewJava: No images found, scheduling retry")
                                    self?.handleExtractionRetry(webView: webView, reason: "No images extracted")
                                } else {
                                    print("ReaderViewJava: Failed to extract images after all retries")
                                    self?.error = self?.isBlockedBySecurityCheck == true
                                        ? self?.securityCheckMessage : "Failed to extract images after multiple attempts"
                                    self?.isLoading = false
                                }
                            }
                        }
                    } else {
                        print("ReaderViewJava: Extraction was cancelled, paused, or stopping, ignoring results")
                        self?.isLoading = false
                    }
                }
            }
        }
    }
    
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        print("ReaderViewJava: WebView navigation failed: \(error.localizedDescription)")
        Task { @MainActor in
            // Only set error if not cancelled or stopping
            if !self.extractionCoordinator.isCancelled && !self.isStopping {
                self.error = "Failed to load page: \(error.localizedDescription)"
            }
            self.isLoading = false
        }
    }
    
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        print("ReaderViewJava: WebView provisional navigation failed: \(error.localizedDescription)")
        Task { @MainActor in
            // Only set error if not cancelled or stopping
            if !self.extractionCoordinator.isCancelled && !self.isStopping {
                self.error = "Failed to load page: \(error.localizedDescription)"
            }
            self.isLoading = false
        }
    }
}
