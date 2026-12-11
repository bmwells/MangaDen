//
//  ReaderView.swift
//  MangaDen
//
//  Created by Brody Wells on 8/25/25.
//

import SwiftUI
import PhotosUI

struct ReaderView: View {
    let chapter: Chapter
    let readingDirection: ReadingDirection
    let titleID: UUID
    let wasOpenedFromAdjacentChapter: Bool
    let shouldStartFromLastPage: Bool
        
    @EnvironmentObject private var tabBarManager: TabBarManager
    @StateObject private var readerJava = ReaderViewJava()
    @AppStorage("accentColor") private var accentColor: String = "systemBlue"
    private var currentAccentColor: Color { Color.fromStorage(accentColor) }
    @Environment(\.dismiss) private var dismiss
    @State private var currentPageIndex: Int = 0
    @State private var showNavigationBars: Bool = true
    @State private var zoomScale: CGFloat = 1.0
    @State private var lastZoomScale: CGFloat = 1.0
    @State private var isZooming: Bool = false
    @State private var showDownloadAlert = false
    @State private var downloadAlertMessage = ""
    @State private var loadedImages: [UIImage] = []
    @State private var isLoadingFromStorage = false
    @State private var isChapterReady = false
    @State private var downloadProgress: String = ""
    @State private var originalImages: [UIImage] = []
    @State private var scrollProxy: ScrollViewProxy?
    @State private var hasRestoredFromBookmark = false
    @State private var zoomModeEnabled: Bool = false
    @State private var showChapterNavigationAlert = false
    @State private var chapterNavigationType: ChapterNavigationType = .next
    @State private var initialPageSetFromAdjacentChapter: Bool = false

    
    // Debouncer for progress updates
    @State private var progressDebounceTask: Task<Void, Never>?
    
    // Initialize with default value
    init(chapter: Chapter, readingDirection: ReadingDirection, titleID: UUID, wasOpenedFromAdjacentChapter: Bool = false, shouldStartFromLastPage: Bool = false) {
            self.chapter = chapter
            self.readingDirection = readingDirection
            self.titleID = titleID
            self.wasOpenedFromAdjacentChapter = wasOpenedFromAdjacentChapter
            self.shouldStartFromLastPage = shouldStartFromLastPage
        }
    
    // Computed property to get images in correct order based on reading direction
    private var displayImages: [UIImage] {
        if readingDirection == .rightToLeft {
            return originalImages.reversed()
        }
        return originalImages
    }
    
    // Scroll anchor that lines up `currentPageIndex` when the pages first appear. Every page is one
    // screen wide, so page i of n sits at x = i / (n - 1) of the scrollable range.
    private var initialScrollAnchor: UnitPoint {
        let count = displayImages.count
        guard count > 1 else { return .leading }
        let index = max(0, min(count - 1, currentPageIndex))
        return UnitPoint(x: CGFloat(index) / CGFloat(count - 1), y: 0.5)
    }

    // Computed property for displayed page number
    private var displayedPageNumber: Int {
        let totalPages = displayImages.count
        guard totalPages > 0 else { return 0 }
        
        if readingDirection == .rightToLeft {
            let pageNumber = totalPages - currentPageIndex
            return pageNumber
        } else {
            return currentPageIndex + 1
        }
    }
    
    // Computed property for scrollbar progress
    private var scrollbarProgress: CGFloat {
        guard displayImages.count > 1 else { return 0 }
        
        if readingDirection == .rightToLeft {
            return 1.0 - (CGFloat(currentPageIndex) / CGFloat(displayImages.count - 1))
        } else {
            return CGFloat(currentPageIndex) / CGFloat(displayImages.count - 1)
        }
    }
    
    var isDownloaded: Bool {
        chapter.safeIsDownloaded
    }
    
    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            
            // Main content - will automatically adjust based on navigation bar visibility
            mainContent
                .ignoresSafeArea(.all, edges: .bottom)
            
            // Bottom Scrollbar - always overlayed
            if showNavigationBars && !displayImages.isEmpty && !isZooming && !zoomModeEnabled {
                VStack {
                    Spacer()
                    BottomScrollbar(
                        progress: scrollbarProgress,
                        readingDirection: readingDirection,
                        onTap: { location in
                            handleScrollbarTap(location: location)
                        },
                        onCenterTap: {
                            withAnimation(.easeInOut(duration: 0.2)) {
                                showNavigationBars.toggle()
                            }
                        },
                        onDrag: { progress in
                            handleScrollbarDrag(progress: progress)
                        }
                    )
                    .padding(.bottom, 8)
                }
            }
        }
        .navigationBarBackButtonHidden(true)
        .toolbar(content: toolbarContent)
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarHidden(!showNavigationBars)
        .onAppear {
            onAppearAction()
        }
        .onDisappear {
            // Clear cache when leaving reader for ANY reason if reading online
            if !isDownloaded {
                readerJava.clearCache()
            }
            
            ReaderCoordinator.onDisappearAction(
                isDownloaded: isDownloaded,
                stopLoading: { readerJava.stopLoading() },
                updateBookmark: updateBookmark,
                tabBarManager: tabBarManager
            )
        }
        .statusBar(hidden: !showNavigationBars)
        .animation(.easeInOut(duration: 0.2), value: currentPageIndex)
        .animation(.easeInOut(duration: 0.2), value: showNavigationBars)
        .alert("", isPresented: $showDownloadAlert) {
            Button("OK", role: .cancel) { }
        } message: {
            Text(downloadAlertMessage)
        }
        .alert(chapterNavigationAlertTitle, isPresented: $showChapterNavigationAlert) {
            Button("No", role: .cancel) { }
            Button("Yes") {
                navigateToAdjacentChapter()
            }
        }
        .onChange(of: readerJava.images) { oldValue, newValue in
            handleImagesChange(oldValue: oldValue, newValue: newValue)
        }
        .onChange(of: loadedImages) { oldValue, newValue in
            handleLoadedImagesChange(oldValue: oldValue, newValue: newValue)
        }
        .onChange(of: readerJava.downloadProgress) { oldValue, newValue in
            debounceProgressUpdate(progress: newValue)
        }
        .onChange(of: currentPageIndex) { oldValue, newValue in
            handlePageChange(oldValue: oldValue, newValue: newValue)
        }
    }
    
    // MARK: - Debounced Progress Update
    private func debounceProgressUpdate(progress: String) {
        progressDebounceTask?.cancel()
        
        progressDebounceTask = Task {
            try? await Task.sleep(nanoseconds: 100_000_000) // 0.1 seconds debounce
            guard !Task.isCancelled else { return }
            
            await MainActor.run {
                updateDownloadProgress(progress: progress)
            }
        }
    }
    
    // MARK: - Chapter Navigation Alert Properties
    
    private var chapterNavigationAlertTitle: String {
        switch chapterNavigationType {
        case .next:
            return "Open Next Chapter?"
        case .previous:
            return "Open Previous Chapter?"
        }
    }

    
    // MARK: - Chapter Navigation Logic
    
    private func checkForChapterNavigation() {
        guard !displayImages.isEmpty else { return }
        
        // Check if we're at the boundary and should navigate to adjacent chapter
        let isAtLastPage = currentPageIndex == displayImages.count - 1
        let isAtFirstPage = currentPageIndex == 0
        
        if isAtLastPage {
            // For RTL: last page (leftmost) should go to previous chapter
            // For LTR: last page (rightmost) should go to next chapter
            if readingDirection == .rightToLeft {
                // RTL - at last page (leftmost), check for previous chapter
                if hasPreviousChapter() {
                    chapterNavigationType = .previous
                    showChapterNavigationAlert = true
                }
            } else {
                // LTR - at last page (rightmost), check for next chapter
                if hasNextChapter() {
                    chapterNavigationType = .next
                    showChapterNavigationAlert = true
                }
            }
        } else if isAtFirstPage {
            // For RTL: first page (rightmost) should go to next chapter
            // For LTR: first page (leftmost) should go to previous chapter
            if readingDirection == .rightToLeft {
                // RTL - at first page (rightmost), check for next chapter
                if hasNextChapter() {
                    chapterNavigationType = .next
                    showChapterNavigationAlert = true
                }
            } else {
                // LTR - at first page (leftmost), check for previous chapter
                if hasPreviousChapter() {
                    chapterNavigationType = .previous
                    showChapterNavigationAlert = true
                }
            }
        }
    }
    
    private func hasNextChapter() -> Bool {
        // Get all chapters for the title
        guard let title = getTitle() else { return false }
        
        // Get current chapter index
        let allChapters = getSortedChapters(for: title)
        guard let currentIndex = allChapters.firstIndex(where: { $0.id == chapter.id }) else { return false }
        
        // Check if there's a next chapter that's not hidden
        let nextIndex = currentIndex + 1
        return nextIndex < allChapters.count
    }
    
    private func hasPreviousChapter() -> Bool {
        // Get all chapters for the title
        guard let title = getTitle() else { return false }
        
        // Get current chapter index
        let allChapters = getSortedChapters(for: title)
        guard let currentIndex = allChapters.firstIndex(where: { $0.id == chapter.id }) else { return false }
        
        // Check if there's a previous chapter that's not hidden
        let previousIndex = currentIndex - 1
        return previousIndex >= 0
    }
    
    private func getNextChapter() -> Chapter? {
        guard let title = getTitle() else { return nil }
        let allChapters = getSortedChapters(for: title)
        guard let currentIndex = allChapters.firstIndex(where: { $0.id == chapter.id }) else { return nil }
        
        let nextIndex = currentIndex + 1
        return nextIndex < allChapters.count ? allChapters[nextIndex] : nil
    }
    
    private func getPreviousChapter() -> Chapter? {
        guard let title = getTitle() else { return nil }
        let allChapters = getSortedChapters(for: title)
        guard let currentIndex = allChapters.firstIndex(where: { $0.id == chapter.id }) else { return nil }
        
        let previousIndex = currentIndex - 1
        return previousIndex >= 0 ? allChapters[previousIndex] : nil
    }
    
    private func getTitle() -> Title? {
        // Load title from storage
        do {
            let fileManager = FileManager.default
            guard let documentsDirectory = fileManager.urls(for: .documentDirectory, in: .userDomainMask).first else {
                return nil
            }
            
            let titlesDirectory = documentsDirectory.appendingPathComponent("Titles")
            let titleFile = titlesDirectory.appendingPathComponent("\(titleID.uuidString).json")
            
            guard fileManager.fileExists(atPath: titleFile.path) else {
                return nil
            }
            
            let titleData = try Data(contentsOf: titleFile)
            let title = try JSONDecoder().decode(Title.self, from: titleData)
            return title
        } catch {
            print("Error loading title: \(error)")
            return nil
        }
    }
    
    private func getSortedChapters(for title: Title) -> [Chapter] {
        // Get hidden chapters
        let hiddenKey = "hiddenChapters_\(title.id.uuidString)"
        let hiddenChapterURLs = UserDefaults.standard.array(forKey: hiddenKey) as? [String] ?? []
        let hiddenSet = Set(hiddenChapterURLs)
        
        // Filter out hidden chapters and sort
        let allChapters = title.chapters.filter { !hiddenSet.contains($0.url) }
        return allChapters.sorted { $0.chapterNumber < $1.chapterNumber }
    }
    
    private func resetReaderState(shouldStartFromLastPage: Bool = false) {
        hasRestoredFromBookmark = false
        zoomScale = 1.0
        lastZoomScale = 1.0
        isZooming = false
        zoomModeEnabled = false
    }

    private func navigateToAdjacentChapter() {
        let targetChapter: Chapter?
        
        switch chapterNavigationType {
        case .next:
            targetChapter = getNextChapter()
        case .previous:
            targetChapter = getPreviousChapter()
        }
        
        guard let nextChapter = targetChapter else { return }
        
        // Close current reader and open new one
        readerJava.stopLoading()
        readerJava.clearCache()
        
        // Reset ALL state for the new chapter
        resetReaderState(shouldStartFromLastPage: chapterNavigationType == .previous)
        
        // Post notification to open the new chapter
        NotificationCenter.default.post(
            name: .openChapterInReader,
            object: nil,
            userInfo: [
                "chapter": nextChapter,
                "titleID": titleID,
                "readingDirection": readingDirection.rawValue,
                "fromAdjacentChapter": true,
                "shouldStartFromLastPage": chapterNavigationType == .previous
            ]
        )
        
        // Dismiss current reader
        dismiss()
    }
    
    // MARK: - Scrollbar Handling
    
    private func handleScrollbarTap(location: CGFloat) {
        guard !displayImages.isEmpty else { return }
        
        let targetPageIndex = Int(round(location * CGFloat(displayImages.count - 1)))
        let clampedIndex = max(0, min(displayImages.count - 1, targetPageIndex))
        
        currentPageIndex = clampedIndex
        scrollToPage(currentPageIndex, animated: true)
    }
    
    private func handleScrollbarDrag(progress: CGFloat) {
        guard !displayImages.isEmpty else { return }
        
        let targetPageIndex = Int(round(progress * CGFloat(displayImages.count - 1)))
        let clampedIndex = max(0, min(displayImages.count - 1, targetPageIndex))
        
        currentPageIndex = clampedIndex
        scrollToPage(currentPageIndex, animated: false)
    }
    
    // MARK: - Main Content Views

    @ViewBuilder
    private var mainContent: some View {
        if !isChapterReady {
            loadingView
        } else {
            contentView
        }
    }

    private var loadingView: some View {
        VStack(spacing: 16) {
            ProgressView()
                .scaleEffect(1.5)
                .tint(.white)
            
            Text("Loading chapter...")
                .font(.headline)
                .foregroundStyle(.white)
            
            if !downloadProgress.isEmpty {
                Text(downloadProgress)
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.8))
                    .multilineTextAlignment(.center)
                    .lineLimit(3)
                    .minimumScaleFactor(0.8)
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.3), value: downloadProgress)
        .padding(.horizontal)
    }

    // MARK: - Loading Progress Text
    // Helper method to determine loading title based on progress
    private func getLoadingTitle() -> String {
        if downloadProgress.contains("Starting extraction") || downloadProgress.contains("Strategy") {
            return "Extracting Images..."
        } else if downloadProgress.contains("Processing") || downloadProgress.contains("Sorting") {
            return "Processing Images..."
        } else if downloadProgress.contains("DOWNLOAD") || downloadProgress.contains("Downloading") {
            return "Downloading Images..."
        } else if downloadProgress.contains("Attempt") || downloadProgress.contains("RETRY") {
            return "Loading Chapter..."
        } else {
            return "Loading Chapter..."
        }
    }
    
    @ViewBuilder
    private var contentView: some View {
        if isLoadingFromStorage && isDownloaded {
            storageLoadingView
        } else if readerJava.isLoading && !isDownloaded {
            onlineLoadingView
        } else if let error = readerJava.error, !isDownloaded {
            errorView(error: error)
        } else if displayImages.isEmpty {
            emptyContentView
        } else {
            readerContentView
        }
    }

    private var storageLoadingView: some View {
        ProgressView("Loading from storage...")
            .scaleEffect(1.5)
            .foregroundStyle(.white)
    }

    private var onlineLoadingView: some View {
        ProgressView("Loading chapter...")
            .scaleEffect(1.5)
            .foregroundStyle(.white)
    }

    private func errorView(error: String) -> some View {
        loadFailedView(
            title: "Couldn't Load Chapter",
            // The specific reason (no connection, a security check, a timeout) helps more than a generic line
            message: error
        )
    }

    private var emptyContentView: some View {
        loadFailedView(
            title: "No Pages Found",
            message: "This chapter didn't have any pages to show."
        )
    }

    /// Shared screen for a chapter that failed to load, with a way to try again without leaving
    private func loadFailedView(title: String, message: String) -> some View {
        VStack(spacing: 16) {
            Image(systemName: "exclamationmark.triangle")
                .font(.largeTitle)
                .foregroundStyle(.red)

            Text(title)
                .font(.title2)
                .bold()
                .foregroundStyle(.white)

            Text(message)
                .font(.body)
                .foregroundStyle(.white.opacity(0.8))
                .multilineTextAlignment(.center)
                .padding(.horizontal)

            Button(action: retryLoading) {
                Label("Try Again", systemImage: "arrow.clockwise")
                    .font(.headline)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 10)
            }
            .buttonStyle(.borderedProminent)
            .tint(currentAccentColor)
            .padding(.top, 8)
        }
        .padding()
    }

    /// Loads the chapter again from the same place it first loaded from
    private func retryLoading() {
        readerJava.error = nil
        isChapterReady = false
        if isDownloaded {
            loadFromStorage()
        } else {
            loadChapter()
        }
    }
    
    // MARK: - Reader Content View
    private var readerContentView: some View {
        ZStack {
            GeometryReader { geometry in
                ScrollViewReader { proxy in
                    ScrollView(.horizontal, showsIndicators: false) {
                        LazyHStack(spacing: 0) {
                            ForEach(Array(displayImages.enumerated()), id: \.offset) { index, image in
                                SinglePageView(
                                    image: image,
                                    zoomScale: $zoomScale,
                                    lastZoomScale: $lastZoomScale,
                                    isZooming: $isZooming,
                                    isActive: index == currentPageIndex,
                                    zoomModeEnabled: $zoomModeEnabled,
                                    onCenterTap: {
                                        withAnimation(.easeInOut(duration: 0.2)) {
                                            showNavigationBars.toggle()
                                        }
                                    },
                                    onExitZoomMode: {
                                        toggleZoomMode()
                                    }
                                )
                                .frame(width: geometry.size.width, height: geometry.size.height)
                                .id(index)
                            }
                        }
                    }
                    .scrollTargetBehavior(.paging)
                    // Open directly on the starting page. Right-to-left stores page 1 last, so
                    // without this the reader would flash the chapter's last page first.
                    .defaultScrollAnchor(initialScrollAnchor, for: .initialOffset)
                    .ignoresSafeArea(.all, edges: .bottom)
                    .onAppear {
                        scrollProxy = proxy
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                            scrollToPage(currentPageIndex, animated: false)
                        }
                    }
                    .onChange(of: currentPageIndex) { oldValue, newValue in
                        if oldValue != newValue {
                            scrollToPage(newValue, animated: true)
                        }
                    }
                }
            }
            
            // Navigation overlay - only show when not in zoom mode
            if !zoomModeEnabled {
                navigationOverlay
            }
        }
    }
    
    private var navigationOverlay: some View {
        ZStack {
            // Always have tap areas present for gestures
            HStack(spacing: 0) {
                // Left tap area (previous page) - 20% of screen width
                Color.clear
                    .contentShape(Rectangle())
                    .onTapGesture {
                        navigateToPreviousPage()
                    }
                    .frame(width: UIScreen.main.bounds.width * 0.2) // 20% width
                
                // Center tap area (toggle bars) - 60% of screen width
                Color.clear
                    .contentShape(Rectangle())
                    .onTapGesture {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            showNavigationBars.toggle()
                        }
                    }
                    .frame(maxWidth: .infinity) // Takes remaining space (60%)
                
                // Right tap area (next page) - 20% of screen width
                Color.clear
                    .contentShape(Rectangle())
                    .onTapGesture {
                        navigateToNextPage()
                    }
                    .frame(width: UIScreen.main.bounds.width * 0.2) // 20% width
            }
        }
        .gesture(
            DragGesture(minimumDistance: 20, coordinateSpace: .local)
                .onEnded { value in
                    handleSwipeGesture(value: value)
                }
        )
        .allowsHitTesting(true)
    }
    
    // MARK: - Toolbar Content
    
    @ToolbarContentBuilder
    private func toolbarContent() -> some ToolbarContent {
        ToolbarItem(placement: .navigationBarLeading) {
            if showNavigationBars {
                backButton
            }
        }
        
        ToolbarItem(placement: .principal) {
            if showNavigationBars {
                titleView
            }
        }
        
        ToolbarItemGroup(placement: .navigationBarTrailing) {
            if showNavigationBars {
                zoomButton
                downloadButton
            }
        }
    }
    
    private var backButton: some View {
        Button(action: {
            // Stop all loading processes and clear cache BEFORE dismissing
            readerJava.stopLoading()
            readerJava.clearCache()
            dismiss()
        }) {
            Image(systemName: "chevron.left")
                .font(.title2)
                .foregroundStyle(.white)
                .padding(8)
        }
    }
    
    private var titleView: some View {
        VStack {
            Text("Chapter \(chapter.formattedChapterNumber)")
                .font(.headline)
                .foregroundStyle(.white)
            Text("\(displayedPageNumber)/\(displayImages.count)")
                .font(.caption)
                .foregroundStyle(.white)
                .onAppear {
                }
        }
    }
    
    
    
    private var zoomButton: some View {
        Button(action: {
            toggleZoomMode()
        }) {
            Image(systemName: "plus.magnifyingglass")
                .font(.title2)
                .foregroundStyle(.white)
                .padding(8)
        }
    }
        
    private var downloadButton: some View {
        Button(action: {
            downloadCurrentImage()
        }) {
            Image(systemName: "square.and.arrow.down")
                .font(.title2)
                .foregroundStyle(.white)
                .padding(8)
                .padding(.trailing, 10)
        }
    }
    
    // MARK: - Actions
    
    private func markChapterAsRead() {
        ReaderCoordinator.markChapterAsRead(chapter: chapter, titleID: titleID)
    }
    
    private func toggleZoomMode() {
        withAnimation(.easeInOut(duration: 0.2)) {
            if zoomModeEnabled {
                // Exiting zoom mode - reset zoom and position with proper animation
                withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                    zoomScale = 1.0
                    lastZoomScale = 1.0
                    isZooming = false
                }
                // Ensure we wait for the zoom reset animation to complete
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                    zoomModeEnabled = false
                    showNavigationBars = true
                }
            } else {
                // Entering zoom mode
                zoomModeEnabled = true
                showNavigationBars = false
            }
        }
    }
    
    private func onAppearAction() {
        // Reset state if this chapter was opened from adjacent chapter navigation
        if wasOpenedFromAdjacentChapter {
            resetReaderState()
        }
        
        hasRestoredFromBookmark = false
        
        if isDownloaded {
            loadFromStorage()
        } else {
            loadChapter()
        }
        
        tabBarManager.isTabBarHidden = true
    }
    
    private func onDisappearAction() {
        // Stop ALL processes when leaving the reader - ONLY CALL stopLoading
        readerJava.stopLoading() // This will stop WebView, extraction, and clear content
        
        updateBookmark()
        
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
            tabBarManager.isTabBarHidden = true
        }
    }
    
    private func loadChapter() {
        ReaderCoordinator.loadChapter(
            chapter: chapter,
            readerJava: readerJava,
            isChapterReady: $isChapterReady
        )
    }
    
    private func loadFromStorage() {
        ReaderCoordinator.loadFromStorage(
            chapter: chapter,
            isLoadingFromStorage: $isLoadingFromStorage,
            originalImages: $originalImages,
            loadedImages: $loadedImages,
            isChapterReady: $isChapterReady
        ) {
            setInitialPageIndex()
        }
    }
    
    
    private func downloadCurrentImage() {
        ReaderCoordinator.downloadCurrentImage(
            displayImages: displayImages,
            currentPageIndex: currentPageIndex,
            downloadAlertMessage: $downloadAlertMessage,
            showDownloadAlert: $showDownloadAlert
        )
    }
    
    private func handleTapGesture(location: TapLocation) {
        ReaderCoordinator.handleTapGesture(
            location: location,
            showNavigationBars: $showNavigationBars,
            isZooming: isZooming,
            resetZoom: resetZoom,
            navigateToPreviousPage: navigateToPreviousPage,
            navigateToNextPage: navigateToNextPage
        )
    }
    
    private func handleSwipeGesture(value: DragGesture.Value) {
        ReaderCoordinator.handleSwipeGesture(
            value: value,
            isZooming: isZooming,
            navigateToPreviousPage: navigateToPreviousPage,
            navigateToNextPage: navigateToNextPage
        )
    }
    
    private func navigateToNextPage() {
        ReaderCoordinator.navigateToNextPage(
            currentPageIndex: $currentPageIndex,
            displayImages: displayImages,
            scrollToPage: scrollToPage,
            resetZoom: resetZoom,
            checkForChapterNavigation: checkForChapterNavigation
        )
    }
    
    private func navigateToPreviousPage() {
        ReaderCoordinator.navigateToPreviousPage(
            currentPageIndex: $currentPageIndex,
            displayImages: displayImages,
            scrollToPage: scrollToPage,
            resetZoom: resetZoom,
            checkForChapterNavigation: checkForChapterNavigation
        )
    }
    
    private func resetZoom() {
        withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
            zoomScale = 1.0
            lastZoomScale = 1.0
            isZooming = false
        }
    }
    
    private func updateDownloadProgress(progress: String) {
        ReaderCoordinator.updateDownloadProgress(
            progress: progress,
            downloadProgress: $downloadProgress
        )
    }
    
    private func scrollToPage(_ pageIndex: Int, animated: Bool) {
        ReaderCoordinator.scrollToPage(
            pageIndex,
            animated: animated,
            scrollProxy: scrollProxy
        )
    }
    
    private func handlePageChange(oldValue: Int, newValue: Int) {
        ReaderCoordinator.handlePageChange(
            oldValue: oldValue,
            newValue: newValue,
            scrollToPage: scrollToPage,
            updateBookmark: updateBookmark
        )
    }
    
    private func updateBookmark() {
        ReaderCoordinator.updateBookmark(
            displayImages: displayImages,
            currentPageIndex: currentPageIndex,
            readingDirection: readingDirection,
            chapter: chapter,
            titleID: titleID
        )
    }
    
    private func setInitialPageIndex() {
        ReaderCoordinator.setInitialPageIndex(
            displayImages: displayImages,
            readingDirection: readingDirection,
            isDownloaded: isDownloaded,
            hasRestoredFromBookmark: hasRestoredFromBookmark,
            currentPageIndex: $currentPageIndex,
            scrollToPage: scrollToPage,
            chapter: chapter,
            titleID: titleID,
            wasOpenedFromAdjacentChapter: wasOpenedFromAdjacentChapter,
            shouldStartFromLastPage: shouldStartFromLastPage
        )
    }
    
    private func handleImagesChange(oldValue: [UIImage], newValue: [UIImage]) {
        ReaderCoordinator.handleImagesChange(
            oldValue: oldValue,
            newValue: newValue,
            isDownloaded: isDownloaded,
            originalImages: $originalImages,
            setInitialPageIndex: setInitialPageIndex,
            isChapterReady: $isChapterReady,
            downloadProgress: $downloadProgress,
            readerJava: readerJava,
            markChapterAsRead: markChapterAsRead
        )
    }
    
    private func handleLoadedImagesChange(oldValue: [UIImage], newValue: [UIImage]) {
        ReaderCoordinator.handleLoadedImagesChange(
            oldValue: oldValue,
            newValue: newValue,
            isDownloaded: isDownloaded,
            originalImages: $originalImages,
            setInitialPageIndex: setInitialPageIndex,
            isChapterReady: $isChapterReady,
            markChapterAsRead: markChapterAsRead
        )
    }
}

// MARK: - Chapter Navigation Type
enum ChapterNavigationType {
    case next
    case previous
}

// MARK: - Bottom Scrollbar Component
struct BottomScrollbar: View {
    let progress: CGFloat
    let readingDirection: ReadingDirection
    let onTap: (CGFloat) -> Void
    let onCenterTap: () -> Void
    let onDrag: (CGFloat) -> Void
    
    @State private var isDragging = false
    
    @AppStorage("accentColor") private var accentColor: String = "systemBlue"
        
    // Get current accent color
    private var currentAccentColor: Color {
        Color.fromStorage(accentColor)
    }
    
    var body: some View {
        GeometryReader { geometry in
            ZStack {
                if !isDragging {
                    Color.clear
                        .contentShape(Rectangle())
                        .onTapGesture {
                            onCenterTap()
                        }
                        .zIndex(0)
                }
                
                Capsule()
                    .fill(Color.white.opacity(0.3))
                    .frame(width: 300, height: 12)
                    .zIndex(1)
                
                if progress > 0 {
                    Capsule()
                        .fill(currentAccentColor)
                        .frame(
                            width: calculateProgressWidth(width: 300),
                            height: 12
                        )
                        .position(
                            x: calculateProgressPosition(width: 300),
                            y: geometry.size.height / 2
                        )
                        .zIndex(2)
                }
                
                Capsule()
                    .fill(Color.clear)
                    .frame(width: 300, height: 12)
                    .contentShape(Rectangle())
                    .onTapGesture { location in
                        let tapLocation = location.x
                        let tapProgress = calculateProgressFromPosition(position: tapLocation, width: 300)
                        onTap(tapProgress)
                    }
                    .zIndex(3)
                
                Circle()
                    .fill(currentAccentColor)
                    .frame(width: 30, height: 30)
                    .position(
                        x: calculateCirclePosition(width: 300),
                        y: geometry.size.height / 2
                    )
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { value in
                                isDragging = true
                                let dragLocation = value.location.x
                                let dragProgress = calculateProgressFromPosition(position: dragLocation, width: 300)
                                onDrag(dragProgress)
                            }
                            .onEnded { _ in
                                isDragging = false
                            }
                    )
                    .scaleEffect(isDragging ? 1.2 : 1.0)
                    .animation(.spring(response: 0.3), value: isDragging)
                    .zIndex(4)
            }
            .frame(width: 300)
            .position(x: geometry.size.width / 2, y: geometry.size.height / 2)
        }
        .frame(height: 30)
        .padding(.horizontal, 20)
    }
    
    private func calculateCirclePosition(width: CGFloat) -> CGFloat {
        let circlePosition: CGFloat
        
        if readingDirection == .rightToLeft {
            circlePosition = width - (progress * width)
        } else {
            circlePosition = progress * width
        }
        
        return max(15, min(width - 15, circlePosition))
    }
    
    private func calculateProgressWidth(width: CGFloat) -> CGFloat {
        return progress * width
    }
    
    private func calculateProgressPosition(width: CGFloat) -> CGFloat {
        if readingDirection == .rightToLeft {
            return width - (progress * width / 2)
        } else {
            return (progress * width) / 2
        }
    }
    
    private func calculateProgressFromPosition(position: CGFloat, width: CGFloat) -> CGFloat {
        let clampedPosition = max(15, min(width - 15, position))
        let progress: CGFloat
        
        if readingDirection == .rightToLeft {
            progress = clampedPosition / width
        } else {
            progress = clampedPosition / width
        }
        
        return max(0, min(1, progress))
    }
}

#Preview {
    ContentView()
}
