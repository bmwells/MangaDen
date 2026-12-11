//
//  SettingsView.swift
//  MangaDen
//
//  Created by Brody Wells on 8/25/25.
//

import SwiftUI

struct SettingsView: View {
    @AppStorage("isDarkMode") private var isDarkMode = false
    @AppStorage("defaultReadingDirection") private var defaultReadingDirection: ReadingDirection = .rightToLeft
    @AppStorage("defaultBrowserWebsite") private var defaultBrowserWebsite: String = "https://google.com/"
    @AppStorage("accentColor") private var accentColor: String = "systemBlue"
    @AppStorage("defaultRefreshPeriod") private var refreshPeriod: String = RefreshPeriod.sevenDays.rawValue
    @StateObject private var autoRefreshManager = AutoRefreshManager.shared
    @EnvironmentObject private var tabBarManager: TabBarManager
    @State private var showUninstallAllConfirmation = false
    @State private var showNoDownloadsAlert = false
    @State private var totalDownloadSize = "Calculating..."
    @State private var isUninstalling = false
    @State private var showHelp = false
    @State private var browserWebsiteInput: String = ""
    @State private var showInvalidURLError = false
    @State private var showAccentColorPicker = false
    @State private var selectedAccentColor: String = "systemBlue"
    @State private var showSavedAlert = false
    
    // Get current accent color
    private var currentAccentColor: Color {
        Color.fromStorage(accentColor)
    }
    
    var body: some View {
        NavigationStack {
            Form {
                // User Preferences
                Section(header: Text("User Preferences")) {
                    
                    // Dark Mode
                    Toggle("Dark Mode", isOn: $isDarkMode)
                    
                    // Reading Direction
                    HStack {
                        Text("Default Reading Direction")
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                        
                        Spacer()
                        
                        HStack(spacing: 0) {
                            Button(action: { defaultReadingDirection = .leftToRight }) {
                                Text("L to R")
                                    .font(.subheadline.weight(.medium))
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.7)
                                    .foregroundStyle(defaultReadingDirection == .leftToRight ? .white : currentAccentColor)
                                    .frame(width: 60, height: 32)
                                    .background(defaultReadingDirection == .leftToRight ? currentAccentColor : Color.clear)
                                    .clipShape(RoundedRectangle(cornerRadius: 6))
                            }
                            .buttonStyle(PlainButtonStyle())
                            
                            Button(action: { defaultReadingDirection = .rightToLeft }) {
                                Text("R to L")
                                    .font(.subheadline.weight(.medium))
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.7)
                                    .foregroundStyle(defaultReadingDirection == .rightToLeft ? .white : currentAccentColor)
                                    .frame(width: 60, height: 32)
                                    .background(defaultReadingDirection == .rightToLeft ? currentAccentColor : Color.clear)
                                    .clipShape(RoundedRectangle(cornerRadius: 6))
                                
                            }
                            .buttonStyle(PlainButtonStyle())
                        }
                        .background(currentAccentColor.opacity(0.1))
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                    }
                    
                    // Default Title Refresh Period
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Default Title Refresh Period")
                            .foregroundStyle(.primary)
                        
                        // Custom segmented control that properly reacts to accent color
                        HStack(spacing: 0) {
                            ForEach(RefreshPeriod.allCases, id: \.self) { period in
                                Button(action: {
                                    refreshPeriod = period.rawValue
                                }) {
                                    Text(period.displayName)
                                        .font(.caption.weight(.medium))
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.7)
                                        .foregroundStyle(RefreshPeriod(rawValue: refreshPeriod) == period ? .white : currentAccentColor)
                                        .frame(maxWidth: .infinity, minHeight: 32)
                                        .background(RefreshPeriod(rawValue: refreshPeriod) == period ? currentAccentColor : Color.clear)
                                        .clipShape(RoundedRectangle(cornerRadius: 6))
                                }
                                .buttonStyle(PlainButtonStyle())
                                
                                if period != RefreshPeriod.allCases.last {
                                    Spacer().frame(width: 4)
                                }
                            }
                        }
                        .background(currentAccentColor.opacity(0.1))
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                    }
                    .padding(.vertical, 4)
                    
                    // Default Browser Website
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Default Browser Website")
                            .foregroundStyle(.primary)
                        
                        HStack {
                            TextField("Enter website URL", text: $browserWebsiteInput)
                                .textFieldStyle(RoundedBorderTextFieldStyle())
                                .keyboardType(.URL)
                                .autocapitalization(.none)
                                .disableAutocorrection(true)
                                .submitLabel(.done) // Change return key to "Done"
                                .onSubmit {
                                    // Handle Done button press
                                    saveBrowserWebsite()
                                }
                                .onAppear {
                                    // Initialize the input field with the stored value
                                    browserWebsiteInput = formatWebsiteForDisplay(defaultBrowserWebsite)
                                }
                            
                            Spacer()
                            
                            Button("Save") {
                                saveBrowserWebsite()
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(currentAccentColor)
                            .font(.headline.weight(.bold))
                            .padding(.leading, 10)
                            .padding(.vertical, 10)
                            .disabled(browserWebsiteInput.isEmpty)
                        }

                        // Supported sites: one tap fills the field and saves it
                        // Two per row, so each name stays readable
                        LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)], spacing: 6) {
                            ForEach(["mangafire.to", "batcave.biz", "weebcentral.com", "readcomicsonline.ru"], id: \.self) { site in
                                Button {
                                    browserWebsiteInput = site
                                    saveBrowserWebsite()
                                } label: {
                                    // Shrinks rather than truncating, so the full name shows on narrow phones
                                    Text(site)
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.6)
                                        .frame(maxWidth: .infinity)
                                }
                                .buttonStyle(.bordered) // a bordered style keeps each button's tap separate in the list row
                                .tint(currentAccentColor)
                                .controlSize(.small)
                                .font(.caption.weight(.semibold))
                            }
                        }

                        if showInvalidURLError {
                            Text("Please enter a valid website (e.g., google.com or https://website.com)")
                                .font(.caption)
                                .foregroundStyle(.red)
                        }
                    }
                    .padding(.vertical, 4)
                    
                    // Accent Color
                    HStack {
                        Text("Accent Color")
                            .foregroundStyle(.primary)
                        
                        Spacer()
                        
                        Button(action: {
                            selectedAccentColor = accentColor
                            showAccentColorPicker = true
                        }) {
                            RoundedRectangle(cornerRadius: 6)
                                .fill(currentAccentColor)
                                .frame(width: 40, height: 40)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 6)
                                        .stroke(Color.gray.opacity(0.3), lineWidth: 1)
                                )
                        }
                        .buttonStyle(PlainButtonStyle())
                    }
                    .padding(.vertical, 4)
                    
                    
                }
                
                
                // Manage Storage
                Section(header: Text("Manage Storage")) {
                    HStack(alignment: .center) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Uninstall ALL Downloads")
                                .foregroundStyle(.primary)
                            
                            // Storage size display
                            HStack {
                                Text("Total Download Size:")
                                    .font(.footnote)
                                    .foregroundStyle(.gray)
                                Text(totalDownloadSize)
                                    .font(.subheadline)
                                    .foregroundStyle(currentAccentColor)
                                    .fontWeight(.medium)
                            }
                        }
                        
                        Spacer()
                        
                        if isUninstalling {
                            ProgressView()
                                .scaleEffect(0.8)
                        } else {
                            Button(action: {
                                if totalDownloadSize == "0 MB" {
                                    showNoDownloadsAlert = true
                                } else {
                                    showUninstallAllConfirmation = true
                                }
                            }) {
                                Image(systemName: "trash")
                                    .font(.system(size: 25))
                                    .foregroundStyle(.red)
                                    .padding(8)
                                    .background(Color.red.opacity(0.1))
                                    .clipShape(RoundedRectangle(cornerRadius: 8))
                            }
                            .buttonStyle(PlainButtonStyle())
                        }
                    }
                    .padding(.vertical, 4)
                }
                
                // Help and version scroll with the settings, so nothing covers the last rows
                Section {
                    VStack(spacing: 16) {
                        //MARK: - Version
                        Text("Version 1.3.5")
                            .font(.title3)
                            .foregroundStyle(.primary)
                    }
                    .frame(maxWidth: .infinity)
                    .listRowBackground(Color.clear)
                }
            }
            .listSectionSpacing(.compact)
            .navigationBarTitleDisplayMode(.inline)
            // Keep the last row above the app's custom tab bar
            .contentMargins(.bottom, 60, for: .scrollContent)
            .toolbar {
                // Page title
                ToolbarItem(placement: .principal) {
                    Text("Settings")
                        .font(.largeTitle)
                        .bold()
                }

                // Help button, in the same place as on Downloads
                ToolbarItem(placement: .navigationBarTrailing) {
                    HelpButton { showHelp = true }
                }
            }
            .alert("Uninstall ALL Downloads", isPresented: $showUninstallAllConfirmation) {
                Button("Cancel", role: .cancel) { }
                Button("Uninstall All", role: .destructive) {
                    uninstallAllDownloads()
                }
            } message: {
                Text("Are you sure you want to uninstall ALL downloaded chapters? This will remove all downloaded content from the device and cannot be undone.")
            }
            .alert("No Downloads", isPresented: $showNoDownloadsAlert) {
                Button("OK", role: .cancel) { }
            } message: {
                Text("No chapters are currently downloaded to device.")
            }
            .alert("Default browser website saved successfully.", isPresented: $showSavedAlert) {
                Button("OK", role: .cancel) { }
            }
            .sheet(isPresented: $showHelp) {
                SettingsHelpView()
            }
            // Accent Color Picker Sheet
            .sheet(isPresented: $showAccentColorPicker) {
                AccentColorPickerView(
                    selectedColor: $selectedAccentColor,
                    currentColor: accentColor,
                    isPresented: $showAccentColorPicker,
                    onSave: {
                        accentColor = selectedAccentColor
                        // Update segmented control appearance
                        UISegmentedControl.appearance().selectedSegmentTintColor = UIColor(currentAccentColor)
                        UISegmentedControl.appearance().setTitleTextAttributes([.foregroundColor: UIColor(currentAccentColor)], for: .normal)
                    }
                )
            }
        }
        .onAppear {
            tabBarManager.isTabBarHidden = false
            totalDownloadSize = calculateTotalDownloadSize()
        }
    }
    
    private func uninstallAllDownloads() {
        isUninstalling = true
        
        // Perform the uninstall operation
        DispatchQueue.global(qos: .userInitiated).async {
            uninstallAllChaptersForAllTitles()
            
            DispatchQueue.main.async {
                isUninstalling = false
                totalDownloadSize = "0 MB"
                
                // Clear DownloadManager state
                DownloadManager.shared.clearCompleted()
                DownloadManager.shared.clearQueue()
                DownloadManager.shared.clearFailed()
                
                // Notify the app that titles have been updated
                NotificationCenter.default.post(name: .titleUpdated, object: nil)
            }
        }
    }
    
    private func uninstallAllChaptersForAllTitles() {
        do {
            let fileManager = FileManager.default
            guard let documentsDirectory = fileManager.urls(for: .documentDirectory, in: .userDomainMask).first else {
                print("Error: Could not access documents directory")
                return
            }
            
            // Remove the entire Downloads directory
            let downloadsDirectory = documentsDirectory.appendingPathComponent("Downloads")
            if fileManager.fileExists(atPath: downloadsDirectory.path) {
                try fileManager.removeItem(at: downloadsDirectory)
            }
            
            // Recreate empty Downloads directory
            try fileManager.createDirectory(at: downloadsDirectory, withIntermediateDirectories: true)
            
            // Update all title files to mark all chapters as not downloaded
            updateAllTitleFiles()
            
        } catch {
            print("Error uninstalling all downloads: \(error)")
        }
    }
    
    private func updateAllTitleFiles() {
        // Mark every chapter of every title as not downloaded
        TitleStore.updateAll { title in
            guard title.chapters.contains(where: { $0.isDownloaded == true || ($0.fileSize ?? 0) != 0 }) else { return false }
            for index in title.chapters.indices {
                title.chapters[index].isDownloaded = false
                title.chapters[index].fileSize = 0
            }
            return true
        }
    }
    
    private func calculateTotalDownloadSize() -> String {
        do {
            let fileManager = FileManager.default
            guard let documentsDirectory = fileManager.urls(for: .documentDirectory, in: .userDomainMask).first else {
                return "0 MB"
            }
            
            let downloadsDirectory = documentsDirectory.appendingPathComponent("Downloads")
            
            // Check if downloads directory exists
            if fileManager.fileExists(atPath: downloadsDirectory.path) {
                let chapterDirectories = try fileManager.contentsOfDirectory(at: downloadsDirectory, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles])
                
                // If directory exists but is empty, return "0 MB"
                if chapterDirectories.isEmpty {
                    return "0 MB"
                }
                
                var totalSize: Int64 = 0
                
                for chapterDir in chapterDirectories {
                    // Check if it's a directory (each chapter is in its own folder)
                    let resourceValues = try chapterDir.resourceValues(forKeys: [.isDirectoryKey])
                    if resourceValues.isDirectory == true {
                        // Calculate size of all files in this chapter directory
                        let chapterFiles = try fileManager.contentsOfDirectory(at: chapterDir, includingPropertiesForKeys: [.fileSizeKey, .totalFileAllocatedSizeKey])
                        
                        for file in chapterFiles {
                            let fileResourceValues = try file.resourceValues(forKeys: [.fileSizeKey, .totalFileAllocatedSizeKey])
                            totalSize += Int64(fileResourceValues.fileSize ?? fileResourceValues.totalFileAllocatedSize ?? 0)
                        }
                    }
                }
                
                // If total size is 0, return "0 MB"
                if totalSize == 0 {
                    return "0 MB"
                }
                
                // Format the size
                return formatFileSize(totalSize)
            }
        } catch {
            print("Error calculating download size: \(error)")
        }
        
        return "0 MB"
    }
    
    private func formatFileSize(_ size: Int64) -> String {
        let formatter = ByteCountFormatter()
        formatter.allowedUnits = [.useMB, .useGB]
        formatter.countStyle = .file
        return formatter.string(fromByteCount: size)
    }
    
    // MARK: - Browser Website Methods
    
    private func formatWebsiteForDisplay(_ website: String) -> String {
        // Remove https:// and trailing slash for display in text field
        var displayText = website
        if displayText.hasPrefix("https://") {
            displayText = String(displayText.dropFirst(8))
        }
        if displayText.hasSuffix("/") {
            displayText = String(displayText.dropLast())
        }
        return displayText
    }
    
    private func formatWebsiteForStorage(_ input: String) -> String {
        var formatted = input.trimmingCharacters(in: .whitespacesAndNewlines)
        
        // Remove any existing http:// or https://
        if formatted.hasPrefix("http://") {
            formatted = String(formatted.dropFirst(7))
        } else if formatted.hasPrefix("https://") {
            formatted = String(formatted.dropFirst(8))
        }
        
        // Remove trailing slash
        if formatted.hasSuffix("/") {
            formatted = String(formatted.dropLast())
        }
        
        // Add https:// and ensure it's a valid URL format
        return "https://\(formatted)"
    }
    
    private func saveBrowserWebsite() {
        let input = browserWebsiteInput.trimmingCharacters(in: .whitespacesAndNewlines)
        
        // Basic validation - should not be empty and should look like a domain
        guard !input.isEmpty else {
            showInvalidURLError = true
            return
        }
        
        // Check if it looks like a valid domain (contains a dot or is localhost)
        let isValidDomain = input.contains(".") || input == "localhost" || input.hasPrefix("localhost:")
        
        guard isValidDomain else {
            showInvalidURLError = true
            return
        }
        
        showInvalidURLError = false
        
        // Format and save the website
        let formattedWebsite = formatWebsiteForStorage(input)
        defaultBrowserWebsite = formattedWebsite
        
        // Show success feedback
        let feedback = UINotificationFeedbackGenerator()
        feedback.notificationOccurred(.success)
        
        // Reset the text field to display format
        browserWebsiteInput = formatWebsiteForDisplay(formattedWebsite)
        
        // Show saved confirmation alert
        DispatchQueue.main.async {
            showSavedAlert = true
        }
        
        // Dismiss keyboard
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }
    
// MARK: Settings Help View
struct SettingsHelpView: View {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.dismiss) private var dismiss
    @State private var showCopiedAlert = false
    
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
                    // Settings Guide
                    HelpSheetTitle("Settings Guide")
                    
                    Text("**User Preferences**")
                        .font(.title2)
                        .underline()
                        .frame(maxWidth: .infinity, alignment: .center)
                    
                    Text("**Dark Mode**").font(.title3).italic() + Text(": Toggle between light and dark app appearance.")
                        .font(.title3)
                    
                    Text("**Default Reading Direction**").font(.title3).italic() + Text(": Choose between Left to Right (L to R) or Right to Left (R to L) reading direction.")
                        .font(.title3)
                    
                    Text("**Default Title Refresh Period**").font(.title3).italic() + Text(": Set how frequently titles should automatically check for new chapters. Options range from everytime the title is opened to monthly updates.")
                        .font(.title3)
                    
                    Text("**Default Browser Website**").font(.title3).italic() + Text(": Set your preferred default website that will open when using the in-app browser. Enter any valid website URL.")
                        .font(.title3)
                    
                    Text("**Accent Color**").font(.title3).italic() + Text(": Customize the app's accent color to match your personal style. Choose from a variety of color options.")
                        .font(.title3)
                    
                    //Divider
                    Rectangle()
                        .frame(height: 1)
                        .foregroundStyle(.gray.opacity(0.3))
                        .frame(maxWidth: 400)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                    
                    Text("**Manage Storage**")
                        .font(.title2)
                        .underline()
                        .frame(maxWidth: .infinity, alignment: .center)
                    Text("**Uninstall All Downloads**").font(.title3).italic() + Text(": Remove all downloaded chapters from your device to free up storage space.")
                        .font(.title3)
                    
                    //Divider
                    Rectangle()
                        .frame(height: 1)
                        .foregroundStyle(.gray.opacity(0.3))
                        .frame(maxWidth: 400)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .padding(.bottom, 20)
                    
                    // Tip
                    Text("Tips:")
                        .padding(-4)
                        .font(.title3)
                        .bold()
                        .underline()
                        .tracking(1.5)
                    Text("• For any questions or concerns feel free to email our team by copying the email below")
                        .font(.body)
                        .tracking(1.0)
                    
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
                .frame(maxWidth: .infinity)
            }
            .padding(.horizontal, horizontalSizeClass == .regular ? 20 : 15)
            .frame(maxWidth: horizontalSizeClass == .regular ? 800 : .infinity)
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
        .frame(height: isiPad ? 920 : nil) // Help frame size on iPad
    }
}
    
    
    
}

#Preview {
    ContentView()
}
