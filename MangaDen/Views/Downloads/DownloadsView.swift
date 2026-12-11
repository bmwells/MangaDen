//
//  DownloadsView.swift
//  MangaDen
//
//  Created by Brody Wells on 8/25/25.
//

import SwiftUI

struct DownloadsView: View {
    @StateObject private var downloadManager = DownloadManager.shared
    @Environment(\.colorScheme) private var colorScheme
    @State private var isClearingQueue = false
    @State private var showHelp = false

    // Measured heights of each section's rows, used to size the sections to their contents
    @State private var downloadingRowsHeight: CGFloat = 0
    @State private var completedRowsHeight: CGFloat = 0
    @State private var failedRowsHeight: CGFloat = 0
    @AppStorage("accentColor") private var accentColor: String = "systemBlue"
        
    // Get current accent color
    private var currentAccentColor: Color {
        Color.fromStorage(accentColor)
    }
    
    /// Height of the tab bar ContentView draws over the bottom of the page
    private static let tabBarHeight: CGFloat = 74

    /// Height of the first `rows` rows of a list whose rows measure `total` together, or all of them
    /// if there are fewer
    private func rowsHeight(_ total: CGFloat, count: Int, rows: Int, spacing: CGFloat) -> CGFloat {
        guard count > 0, total > 0 else { return 0 }
        guard count > rows else { return total }
        let rowHeight = (total - spacing * CGFloat(count - 1)) / CGFloat(count)
        return rowHeight * CGFloat(rows) + spacing * CGFloat(rows - 1)
    }

    var body: some View {
        NavigationStack {
            ZStack {
                VStack(spacing: 12) {
                    // Current Downloads Section
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("Downloading")
                                .font(.headline)
                                .foregroundStyle(.primary)
                                .padding(.top, 8)
                            
                            Spacer()
                            
                            // Pause/Resume button - only show when there are downloads in queue
                            if !downloadManager.downloadQueue.isEmpty {
                                Button(action: {
                                    downloadManager.toggleDownloads()
                                }) {
                                    Image(systemName: downloadManager.pauseResumeIcon)
                                        .font(.title)
                                        .foregroundStyle(.white)
                                        .padding(12)
                                        .background(downloadManager.pauseResumeColor)
                                        .clipShape(Circle())
                                }
                            }
                            
                            Spacer()
                            
                            if !downloadManager.downloadQueue.isEmpty {
                                Button("Clear All") {
                                    clearQueueWithLoading()
                                }
                                .font(.subheadline)
                                .foregroundStyle(.red)
                                .disabled(isClearingQueue)
                            }
                        }
                        
                        if downloadManager.downloadQueue.isEmpty {
                            Text("No active downloads")
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, alignment: .center)
                                .padding()
                        } else {
                            ScrollView {
                                VStack(spacing: 8) {
                                    ForEach(downloadManager.downloadQueue) { task in
                                        DownloadTaskRow(task: task, isPaused: downloadManager.isPaused)
                                    }
                                }
                                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { downloadingRowsHeight = $0 }
                            }
                            // As tall as its rows (at least one row), scrolling once it reaches its share of the screen
                            .frame(
                                minHeight: rowsHeight(downloadingRowsHeight, count: downloadManager.downloadQueue.count, rows: 1, spacing: 8),
                                maxHeight: downloadingRowsHeight
                            )
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color(.systemGray6))
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    // Gets its space first; Completed only keeps its minimum
                    .layoutPriority(2)
                    
                    // Completed Downloads Section
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("Completed")
                                .font(.headline)
                                .foregroundStyle(.primary)
                            
                            Spacer()
                            
                            if !downloadManager.completedDownloads.isEmpty {
                                Button("Clear All") {
                                    downloadManager.clearCompleted()
                                }
                                .font(.subheadline)
                                .foregroundStyle(.red)
                            }
                        }
                        
                        if downloadManager.completedDownloads.isEmpty {
                            Text("No completed downloads")
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, alignment: .center)
                                .padding()
                        } else {
                            ScrollView {
                                VStack(spacing: 6) {
                                    ForEach(downloadManager.completedDownloads) { task in
                                        CompletedDownloadRow(task: task)
                                    }
                                }
                                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { completedRowsHeight = $0 }
                            }
                            // Fills the space left, keeping room for about two rows however long Downloading gets
                            .frame(
                                minHeight: rowsHeight(completedRowsHeight, count: downloadManager.completedDownloads.count, rows: 2, spacing: 6),
                                maxHeight: completedRowsHeight
                            )
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color(.systemGray6))
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    
                    // Failed Downloads Section - Only show when there are failed downloads
                    if !downloadManager.failedDownloads.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Text("Failed")
                                    .font(.headline)
                                    .foregroundStyle(.primary)
                                
                                Spacer()
                                
                                Button("Clear All") {
                                    downloadManager.clearFailed()
                                }
                                .font(.subheadline)
                                .foregroundStyle(.red)
                            }
                            
                            ScrollView {
                                VStack(spacing: 6) {
                                    ForEach(downloadManager.failedDownloads) { task in
                                        FailedDownloadRow(task: task)
                                    }
                                }
                                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { failedRowsHeight = $0 }
                            }
                            // Up to two rows, then scrolls
                            .frame(height: rowsHeight(failedRowsHeight, count: downloadManager.failedDownloads.count, rows: 2, spacing: 6))
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color(.systemGray6))
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                        .layoutPriority(1)
                    }
                }
                // Stop above the app's tab bar, which is drawn over the page from the screen's bottom edge
                .padding(.bottom, Self.tabBarHeight + 12)
                // Sections sit at the top; Completed takes the room Downloading doesn't use
                .frame(maxHeight: .infinity, alignment: .top)
                .ignoresSafeArea(.container, edges: .bottom)
                .animation(.easeInOut(duration: 0.25), value: downloadManager.downloadQueue.count)
                .animation(.easeInOut(duration: 0.25), value: downloadManager.completedDownloads.count)
                .animation(.easeInOut(duration: 0.25), value: downloadManager.failedDownloads.count)
                .padding(.horizontal, 8)
                .padding(.top, -30)
                .toolbar {
                    // Page title
                    ToolbarItem(placement: .principal) {
                        Text("Downloads")
                            .font(.largeTitle)
                            .bold()
                    }
                    
                    // Help button
                    ToolbarItem(placement: .navigationBarTrailing) {
                        HelpButton { showHelp = true }
                    }
                }
                .background(Color(.systemGroupedBackground))
                .blur(radius: isClearingQueue ? 3 : 0)
                .allowsHitTesting(!isClearingQueue)
                .onAppear {
                    // Downloads left queued when the app last closed start again here
                    downloadManager.resumePendingDownloads()
                }
                
                // Loading Popup
                if isClearingQueue {
                    Color.black.opacity(0.4)
                        .edgesIgnoringSafeArea(.all)
                        .transition(.opacity)
                    
                    VStack(spacing: 20) {
                        ProgressView()
                            .progressViewStyle(CircularProgressViewStyle(tint: .white))
                            .scaleEffect(1.5)
                        
                        Text("Clearing queue...")
                            .font(.headline)
                            .foregroundStyle(.white)
                    }
                    .padding(30)
                    .background(
                        RoundedRectangle(cornerRadius: 16)
                            .fill(Color(.systemGray2))
                    )
                    .transition(.scale.combined(with: .opacity))
                }
            }
        }
        .sheet(isPresented: $showHelp) {
            DownloadsHelpView()
        }
    }
    
    private func clearQueueWithLoading() {
        isClearingQueue = true
        
        // Use a small delay to ensure the UI updates before the clearing operation
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
            downloadManager.clearQueue()
            
            // Hide the loading popup after a brief delay to ensure the operation is complete
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                isClearingQueue = false
            }
        }
    }
}

// MARK: Downloads Help View
struct DownloadsHelpView: View {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.dismiss) private var dismiss
    
    // Check if device is iPad
    private var isiPad: Bool {
        UIDevice.current.userInterfaceIdiom == .pad
    }
    
    // Check if device is iPhone
    private var isiPhone: Bool {
        UIDevice.current.userInterfaceIdiom == .phone
    }
    
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    // Downloads Guide
                    HelpSheetTitle("Downloads Guide")
                    
                    Text("**Downloading Section**")
                        .font(.title2)
                        .underline()
                        .frame(maxWidth: .infinity, alignment: .center)
                    Text("Displays chapters currently being downloaded. Use the pause/resume button to temporarily stop or restart all active downloads. Cancel individual downloads with the 'Cancel' button, or remove the entire queue at once using 'Clear all'.")
                        .font(.body)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .tracking(1.0)
                    
                    //Divider
                    Rectangle()
                        .frame(height: 1)
                        .foregroundStyle(.gray.opacity(0.3))
                        .frame(maxWidth: 400) // Changed from fixed width to maxWidth
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                    
                    Text("**Completed Section**")
                        .font(.title2)
                        .underline()
                        .frame(maxWidth: .infinity, alignment: .center)
                    Text("Shows successfully downloaded chapters that are available for offline reading. Use the 'Clear all' button to clear the list of completed downloads.")
                        .font(.body)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .tracking(1.0)
                    
                    //Divider
                    Rectangle()
                        .frame(height: 1)
                        .foregroundStyle(.gray.opacity(0.3))
                        .frame(maxWidth: 400)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                    
                    Text("**Failed Section**")
                        .font(.title2)
                        .underline()
                        .frame(maxWidth: .infinity, alignment: .center)
                    Text("Shows chapters that failed to download. Click the 'Retry' button to rerun the failed downloads individually. Use the 'Clear all' button to clear the list of failed downloads.")
                        .font(.body)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .tracking(1.0)
                    
                    //Divider
                    Rectangle()
                        .frame(height: 1)
                        .foregroundStyle(.gray.opacity(0.3))
                        .frame(maxWidth: 400)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .padding(.bottom, 20)
                    
                    // Tips
                    Text("Tips:")
                        .padding(-4)
                        .font(.title2)
                        .bold()
                        .underline()
                        .tracking(1.5)
                    Text("• If recently downloaded chapter is uninstalled, it must be cleared from the completed section in order to be downloaded again")
                        .font(.body)
                        .tracking(1.0)
                }
                .padding()
                .frame(maxWidth: .infinity) // Ensure content uses available width
            }
            .padding(.horizontal, horizontalSizeClass == .regular ? 20 : 15) // Only horizontal padding
            .frame(maxWidth: horizontalSizeClass == .regular ? 800 : .infinity) // Wider on iPad
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                // Add X button only on iPhone
                if isiPhone {
                    ToolbarItem(placement: .navigationBarTrailing) {
                        Button(action: {
                            dismiss()
                        }) {
                            Image(systemName: "xmark.circle.fill")
                                .font(.title2)
                                .foregroundStyle(.gray)
                        }
                    }
                }
            }
        }
        .frame(height: isiPad ? 820 : nil) // Custom height for iPad
    }
}

// Load series title of chapter for view
private func loadSeriesTitle(for chapterId: UUID, completion: @escaping (String) -> Void) {
    Task {
        let seriesTitle = await findSeriesTitle(for: chapterId)
        DispatchQueue.main.async {
            completion(seriesTitle)
        }
    }
}

private func findSeriesTitle(for chapterId: UUID) async -> String {
    do {
        let fileManager = FileManager.default
        guard let documentsDirectory = fileManager.urls(for: .documentDirectory, in: .userDomainMask).first else {
            return ""
        }
        
        let titlesDirectory = documentsDirectory.appendingPathComponent("Titles")
        let titleFiles = try fileManager.contentsOfDirectory(at: titlesDirectory, includingPropertiesForKeys: nil)
        
        for file in titleFiles where file.pathExtension == "json" {
            do {
                let data = try Data(contentsOf: file)
                let title = try JSONDecoder().decode(Title.self, from: data)
                
                if title.chapters.contains(where: { $0.id == chapterId }) {
                    return title.title
                }
            } catch {
                print("Error loading title for chapter: \(error)")
            }
        }
    } catch {
        print("Error accessing title files: \(error)")
    }
    return ""
}


// Download Task Row Views
struct DownloadTaskRow: View {
    let task: DownloadTask
    let isPaused: Bool
    @Environment(\.colorScheme) private var colorScheme
    @State private var seriesTitle: String = ""
    @ObservedObject private var downloadManager = DownloadManager.shared
    
    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    if let title = task.chapter.title {
                        Text(title)
                            .font(.body)
                            .fontWeight(.medium)
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                    }
                    
                    if !seriesTitle.isEmpty {
                        Text(seriesTitle)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .italic()
                    }
                    
                    if isPaused && task.status == .downloading {
                        Image(systemName: "pause.circle.fill")
                            .font(.caption)
                            .foregroundStyle(.orange)
                    }
                }
            
                
                // Progress bar
                if !isPaused || task.status != .downloading {
                    ProgressView(value: task.progress, total: 1.0)
                        .progressViewStyle(LinearProgressViewStyle())
                        .frame(height: 4)
                } else {
                    // Show paused progress bar
                    ProgressView(value: task.progress, total: 1.0)
                        .progressViewStyle(LinearProgressViewStyle(tint: .orange))
                        .frame(height: 4)
                }
                
                HStack {
                    if isPaused && task.status == .downloading {
                        Text("Paused")
                            .font(.caption2)
                            .foregroundStyle(.orange)
                    } else {
                        Text("\(Int(task.progress * 100))%")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    
                    Spacer()
                    
                    // Replace ETA time with download progress text
                    if task.status == .downloading && !isPaused {
                        Text(getProgressText())
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                }
            }
            
            Spacer()
            
            Button("Cancel") {
                DownloadManager.shared.cancelDownload(chapterId: task.chapter.id)
            }
            .font(.caption)
            .foregroundStyle(.red)
        }
        .padding()
        .background(Color(.systemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .shadow(color: .black.opacity(colorScheme == .dark ? 0.3 : 0.1), radius: 2, x: 0, y: 1)
        .onAppear {
            loadSeriesTitle(for: task.chapter.id) { title in
                seriesTitle = title
            }
        }
    }
    
    private func getProgressText() -> String {
        // Get the current download progress text from DownloadManager
        return downloadManager.getCurrentDownloadProgressText()
    }
}

struct CompletedDownloadRow: View {
    let task: DownloadTask
    @Environment(\.colorScheme) private var colorScheme
    @State private var seriesTitle: String = ""
    
    var body: some View {
        HStack {
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(.green)
                .font(.body)
            
            VStack(alignment: .leading, spacing: 2) {
                
                // CHAPTER TITLE
                if let chapterTitle = task.chapter.title, !chapterTitle.isEmpty {
                    Text(chapterTitle)
                        .font(.body)
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                }
                
                // SERIES TITLE AND FILE SIZE ON SAME LINE
                HStack(spacing: 4) {
                    if !seriesTitle.isEmpty {
                        Text(seriesTitle)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .italic()
                    }
                    
                    if !seriesTitle.isEmpty && (task.fileSize > 0 || task.chapter.fileSize ?? 0 > 0) {
                        Text(" - ")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    
                    if task.fileSize > 0 {
                        Text(formatFileSize(task.fileSize))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    } else if let chapterFileSize = task.chapter.fileSize, chapterFileSize > 0 {
                        Text(formatFileSize(chapterFileSize))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            
            Spacer()
        }
        .padding(.horizontal)
        .padding(.vertical, 16)
        .background(Color(.systemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .shadow(color: .black.opacity(colorScheme == .dark ? 0.3 : 0.1), radius: 2, x: 0, y: 1)
        .onAppear {
            loadSeriesTitle(for: task.chapter.id) { title in
                seriesTitle = title
            }
        }
    }
    
    private func formatFileSize(_ size: Int64) -> String {
        let formatter = ByteCountFormatter()
        formatter.allowedUnits = [.useMB, .useGB]
        formatter.countStyle = .file
        return formatter.string(fromByteCount: size)
    }
}


struct FailedDownloadRow: View {
    let task: DownloadTask
    @Environment(\.colorScheme) private var colorScheme
    @State private var seriesTitle: String = ""
    
    var body: some View {
        HStack {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.red)
                .font(.body)
            
            VStack(alignment: .leading, spacing: 4) {
                // First line: Chapter number and series title
                HStack(spacing: 4) {
                    Text("Chapter \(task.chapter.formattedChapterNumber)")
                        .font(.subheadline)
                        .foregroundStyle(.primary)
                    
                    Spacer()
                        .frame(width: 8)
                                        
                    if !seriesTitle.isEmpty {
                        Text(seriesTitle)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .italic()
                            .lineLimit(1)
                    }
                }
                
                // Second line: Error message
                if let error = task.error {
                    Text(error)
                        .font(.caption2)
                        .foregroundStyle(.red)
                        .lineLimit(2)
                }
            }
            
            
            Spacer()
            
            Button("Retry") {
                DownloadManager.shared.retryDownload(chapterId: task.chapter.id)
            }
            .font(.body)
            .bold()
            .buttonStyle(.bordered)
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
        .background(Color(.systemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .shadow(color: .black.opacity(colorScheme == .dark ? 0.3 : 0.1), radius: 2, x: 0, y: 1)
        .onAppear {
            loadSeriesTitle(for: task.chapter.id) { title in
                seriesTitle = title
            }
        }
        
    }
    
    
}



#Preview {
    ContentView()
}
