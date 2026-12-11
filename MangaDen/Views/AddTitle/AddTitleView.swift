//
//  AddTitleView.swift
//  MangaDen
//
//  Created by Brody Wells on 8/25/25.
//

import SwiftUI
import WebKit

struct AddTitleView: View {
    @State private var urlText: String = ""
    @State private var showBrowser = false
    @State private var showHelp = false
    @State private var isLoading = false
    @State private var showAlert = false
    @State private var alertMessage = ""
    @State private var alertTitle = ""
    @AppStorage("accentColor") private var accentColor: String = "systemBlue"
    @Environment(\.dismiss) private var dismiss
    
    // Get current accent color
    private var currentAccentColor: Color {
        Color.fromStorage(accentColor)
    }
    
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
            VStack(spacing: 20) {
                Text("Add Title to Library")
                    .font(.largeTitle)
                    .bold()
                    .multilineTextAlignment(.center)
                    .padding(.top, 30)
                
                Spacer()

                ZStack {
                    // Paste Title field
                    TextField("Paste Title URL", text: $urlText)
                        .frame(maxWidth: .infinity)
                        .textFieldStyle(RoundedBorderTextFieldStyle())
                        .padding(.trailing, 40)
                        .disabled(isLoading)
                        .autocapitalization(.none)
                        .keyboardType(.URL)

                    HStack {
                        Spacer()
                        Button(action: {
                            if let clipboard = UIPasteboard.general.string {
                                urlText = clipboard
                            }
                        }) {
                            Image(systemName: "doc.on.clipboard")
                                .foregroundStyle(currentAccentColor)
                                .font(.title2)
                        }
                        .disabled(isLoading)
                    }
                }
                .padding(.horizontal)
                .padding(.bottom, 20)
                
                // Add from URL paste
                if isLoading {
                    ProgressView("Processing URL...")
                        .padding()
                } else {
                    Button("Add") {
                        processURL()
                    }
                    .font(.title)
                    .tracking(2.0)
                    .foregroundStyle(.white)
                    .frame(width: 120, height: 47)
                    .background(urlText.isEmpty ? Color.gray : Color.blue)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .padding(.horizontal)
                    .disabled(urlText.isEmpty)
                }
                
                Spacer()

                // OR divider
                Text("OR")
                    .font(.title)
                    .foregroundStyle(.primary)
                    .tracking(3.0)
                
                Spacer()

                // In App Browser Button
                Button(action: {
                    showBrowser = true
                }) {
                    Label("Open In-App Browser", systemImage: "safari")
                        .font(.title2)
                        .frame(maxWidth: .infinity)
                        .padding()
                        .background(currentAccentColor)
                        .foregroundStyle(.white)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                        .padding(.horizontal)
                }
                .disabled(isLoading)
                
                Spacer()

            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                // Help button in the top bar, like Downloads and Settings (the close button has the right side)
                ToolbarItem(placement: .navigationBarLeading) {
                    HelpButton { showHelp = true }
                        .disabled(isLoading)
                }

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
        // Browser sheet
        .sheet(isPresented: $showBrowser) {
            if isiPad {
                BrowserView()
                    .presentationSizing(.page)
            } else {
                BrowserView()
            }
        }
        // Help sheet
        .sheet(isPresented: $showHelp) {
            // Opens on top of the Add Title sheet, so on iPad let it grow
            // to the same height as the other help screens instead of
            // being capped at this sheet's height
            AddTitleHelpView()
                .presentationSizing(.form.fitted(horizontal: false, vertical: true))
        }
        .alert(alertTitle, isPresented: $showAlert) {
            Button("OK", role: .cancel) { }
        } message: {
            Text(alertMessage)
        }
    }
    
    
    
    // MARK: - URL Processing Logic
    
    private func processURL() {
        guard !urlText.isEmpty else {
            showAlert(title: "Error", message: "Please enter a URL")
            return
        }
        
        guard let url = URL(string: urlText) else {
            showAlert(title: "Invalid URL", message: "Please enter a valid URL")
            return
        }
        
        isLoading = true
        
        // Process the URL in the background
        Task {
            await processTitleFromURL(url)
        }
    }
    
    @MainActor
    private func processTitleFromURL(_ url: URL) async {
        defer { isLoading = false }

        // Title or chapter links on sites with their own scraper: read the whole chapter list
        if ScrapedSite.titleURL(for: url) != nil {
            do {
                let title = try await SiteTitleImporter.shared.importTitle(from: url)
                showAlert(title: "Success", message: "Title '\(title.title)' added to library with \(title.chapters.count) chapters")
            } catch {
                showAlert(title: "Error", message: error.localizedDescription)
            }
            return
        }

        do {
            // Use WebViewManager to handle the web view
            let webViewManager = WebViewManager()

            // Set up a navigation delegate to wait for page load
            let navigationDelegate = PageLoadWaiter()
            webViewManager.navigationDelegate = navigationDelegate

            // Load the URL and wait for completion
            webViewManager.loadChapter(url: url)

            // Wait for page to load
            try await navigationDelegate.wait(timeout: 45)
            
            guard let webView = webViewManager.webView else {
                throw NSError(domain: "TitleExtraction", code: 1, userInfo: [NSLocalizedDescriptionKey: "WebView failed to load"])
            }
                        
            // Extract metadata using MetadataExtractionManager
            let metadata = await withCheckedContinuation { continuation in
                MetadataExtractionManager.findMangaMetadata(in: webView) { metadata in
                    continuation.resume(returning: metadata ?? [:])
                }
            }
                        
            // Extract chapters using ChapterExtractionManager
            let chapters = await withCheckedContinuation { continuation in
                ChapterExtractionManager.findChapterLinks(in: webView) { chapters in
                    continuation.resume(returning: chapters ?? [:])
                }
            }
                        
            // Extract cover image using the title_image from metadata
            let coverImageData = await downloadCoverImage(from: metadata)
            
            // Create Title object
            let title = createTitle(from: metadata, chapters: chapters, url: url.absoluteString, coverImageData: coverImageData)
            
            // Save to library
            try title.saveToLibrary()
            NotificationCenter.default.post(name: .titleAdded, object: nil)

            // Show success message
            showAlert(title: "Success", message: "Title '\(title.title)' added to library with \(title.chapters.count) chapters")

        } catch {
            print("Error processing URL: \(error)")
            showAlert(title: "Error", message: "Failed to process URL: \(error.localizedDescription)")
        }
    }

    // MARK: - Cover Image Extraction

    private func downloadCoverImage(from metadata: [String: Any]) async -> Data? {
        return await withCheckedContinuation { continuation in
            // Get cover image URL from metadata (this is already extracted in your MetadataExtractionJavaScript)
            if let coverImageUrlString = metadata["title_image"] as? String,
               let coverImageUrl = URL(string: coverImageUrlString) {
                                
                let task = URLSession.shared.dataTask(with: coverImageUrl) { data, response, error in
                    if let error = error {
                        print("Error downloading cover image: \(error)")
                        continuation.resume(returning: nil)
                        return
                    }
                    
                    guard let data = data, !data.isEmpty else {
                        continuation.resume(returning: nil)
                        return
                    }
                    
                    // Verify it's actually image data
                    if UIImage(data: data) != nil {
                        continuation.resume(returning: data)
                    } else {
                        continuation.resume(returning: nil)
                    }
                }
                task.resume()
            } else {
                continuation.resume(returning: nil)
            }
        }
    }

    private func createTitle(from metadata: [String: Any], chapters: [String: [String: String]], url: String, coverImageData: Data?) -> Title {
        let titleName = metadata["title"] as? String ?? "Unknown Title"
        let author = metadata["author"] as? String ?? "Unknown Author"
        let status = metadata["status"] as? String ?? "releasing"
        
        return Title(
            title: titleName,
            author: author,
            status: status,
            coverImageData: coverImageData,
            chapters: Title.chapters(from: chapters), // newest first
            metadata: metadata,
            sourceURL: url
        )
    }
    
    private func showAlert(title: String, message: String) {
        alertTitle = title
        alertMessage = message
        showAlert = true
    }
}

// MARK: - Custom Sheet Sizing for iPad
struct CustomSheetSizing: PresentationSizing {
    func proposedSize(for root: PresentationSizingRoot, context: PresentationSizingContext) -> ProposedViewSize {
        .init(width: 700, height: 900)
    }
}

// MARK: - Navigation Delegate for Title Extraction

// MARK: - Help View
struct AddTitleHelpView: View {
    @State private var showCopiedAlert = false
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
                    HelpSheetTitle("How to Add Titles")
                    
                    HStack {
                        Spacer()
                        VStack(alignment: .center, spacing: 4) {
                            Text("Paste a valid title page's URL into text box")
                                .font(.body)
                            Text("OR")
                                .font(.title2)
                                .bold()
                            Text("Use the In-App Browser (**Recommended**)")
                                .padding(.bottom, 10)
                                .font(.body)
                        }
                        Spacer()
                    }
                    
                    Text("In-App Browser Guide")
                        .font(.title2)
                        .bold()
                        .underline()
                        .padding(.bottom, 5)

                    Text("• The **'Add Title'** button will turn ").font(.body) + Text("GREEN").foregroundStyle(.green).font(.body) + Text(" when there is a potential title that can be added to the library.")
                        .font(.body)

                    HStack(alignment: .top) {
                        Text("• Use the title view button to check for validity of current page's title.")
                            .font(.body)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        
                        Text("• Use the refresh button to recheck the page for title info.")
                            .font(.body)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(.horizontal)

                    HStack(spacing: UIDevice.current.userInterfaceIdiom == .pad ? 300 : 125) {
                        VStack {
                            Image(systemName: "list.bullet")
                                .font(.system(size: 44))
                                .foregroundStyle(.blue)
                        }
                        
                        VStack {
                            Image(systemName: "arrow.clockwise")
                                .font(.system(size: 44))
                                .foregroundStyle(.blue)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, -5)
                    
                    Text("Supported Sites")
                        .font(.title2)
                        .bold()
                        .underline()
                        .padding(.bottom, 20)

                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 16) {
                        // Same order as Settings: manga sites on the left, comic sites on the right
                        WebsiteButton(url: "https://mangafire.to/home/", name: "MangaFire")
                        WebsiteButton(url: "https://batcave.biz/", name: "BatCave")
                        WebsiteButton(url: "https://weebcentral.com/", name: "Weeb Central")
                        WebsiteButton(url: "https://readcomicsonline.ru/", name: "ReadComicsOnline")

                        //WebsiteButton(url: "https://comicbookplus.com/", name: "ComicBookPlus")
                        //WebsiteButton(url: "https://mangaberri.com/", name: "MangaBerri")
                    }
                    .padding(.horizontal)
                    .padding(.bottom)

                    Text("Tips:")
                        .padding(-4)
                        .font(.title2)
                        .bold()
                        .underline()
                        .tracking(1.5)
                    Text("• If you don't see a title you'd like to read on one of the supported sites, try Googling 'read [TITLE] online' as there are typically sites that exclusively host that title and are usually compatible with the app.")
                        .font(.body)
                        .tracking(0.8)
                    Text("• If you would like a site to become compatible, request it by copying the email below and sending a message to our team.")
                        .font(.body)
                        .tracking(0.8)
                    
                    HStack {
                        Spacer()
                        Button(action: {
                            UIPasteboard.general.string = "brwe47@gmail.com"
                            showCopiedAlert = true
                        }) {
                            Text("Copy Team Email Here")
                                .foregroundStyle(.blue)
                                .underline()
                                .font(.title)
                                .padding(.top, 4)
                        }
                        Spacer()
                    }
                    .alert("Copied to Clipboard", isPresented: $showCopiedAlert) {
                        Button("OK", role: .cancel) { }
                    } message: {
                        Text("Team email has been copied to your clipboard.")
                    }
                }
                .padding()
            }
            .padding(10)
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
        .frame(height: isiPad ? 820 : nil) // Same height as the other help screens on iPad
    }
}
    
    
struct WebsiteButton: View {
    let url: String
    let name: String
    @State private var showCopiedAlert = false
    
    var body: some View {
        Button(action: {
            UIPasteboard.general.string = url
            showCopiedAlert = true
        }) {
            Text(name)
                .font(.callout.weight(.medium))
                .foregroundStyle(.blue)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .background(Color.blue.opacity(0.1))
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .overlay(
                    RoundedRectangle(cornerRadius: 8)
                        .stroke(Color.blue.opacity(0.3), lineWidth: 1)
                )
        }
        .buttonStyle(PlainButtonStyle())
        .alert("Copied to Clipboard", isPresented: $showCopiedAlert) {
            Button("OK", role: .cancel) { }
        } message: {
            Text("\(url) has been copied to your clipboard.")
        }
    }
}
    

#Preview {
    ContentView()
}
