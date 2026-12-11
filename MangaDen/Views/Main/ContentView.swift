//
//  ContentView.swift
//  MangaDen
//
//  Created by Brody Wells on 8/25/25.
//

import SwiftUI

struct ContentView: View {
    @State private var selectedTab = 0
    @AppStorage("isDarkMode") private var isDarkMode = false
    @StateObject private var tabBarManager = TabBarManager()
    @AppStorage("accentColor") private var accentColor: String = "systemBlue"
        
    // Get current accent color
    private var currentAccentColor: Color {
        Color.fromStorage(accentColor)
    }
    
    init() {
        customizeTabBar()
    }
    
    var body: some View {
        ZStack {
            // Main content - Use ZStack instead of TabView for proper layout
            Group {
                switch selectedTab {
                case 0:
                    LibraryView()
                        .environmentObject(tabBarManager)
                case 1:
                    DownloadsView()
                        .environmentObject(tabBarManager)
                case 2:
                    SettingsView()
                        .environmentObject(tabBarManager)
                default:
                    LibraryView()
                        .environmentObject(tabBarManager)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            
            // Custom tab bar at bottom
            if !tabBarManager.isTabBarHidden {
                VStack {
                    Spacer()
                    
                    HStack(spacing: 0) {
                        ForEach(0..<3) { index in
                            TabButton(
                                icon: tabIcon(for: index),
                                label: tabLabel(for: index),
                                isSelected: selectedTab == index,
                                isDarkMode: isDarkMode
                            ) {
                                // No animation: a fading-out tab still takes taps, and a tap that lands on
                                // a Library cover then opens a hidden title page, which hides this bar
                                selectedTab = index
                                tabBarManager.isTabBarHidden = false
                            }
                            
                            // Add divider except after last item
                            if index < 2 {
                                Rectangle()
                                    .fill(isDarkMode ? Color.white.opacity(0.3) : Color.white.opacity(0.4))
                                    .frame(width: 1, height: 74)
                            }
                        }
                    }
                    .frame(height: 74)
                    .background(isDarkMode ? currentAccentColor : currentAccentColor) // Background color for the bottom bar
                    .overlay(
                        RoundedRectangle(cornerRadius: 0)
                            .stroke(isDarkMode ? Color.white.opacity(0.2) : currentAccentColor.opacity(0.3), lineWidth: 1)
                    )
                }
                .edgesIgnoringSafeArea(.bottom)
            }
        }
        .ignoresSafeArea(.keyboard)
        .preferredColorScheme(isDarkMode ? .dark : .light)
        .environmentObject(tabBarManager)
    }
    
    private func tabIcon(for index: Int) -> String {
        switch index {
        case 0: return "books.vertical"
        case 1: return "square.and.arrow.down"
        case 2: return "gearshape"
        default: return "circle"
        }
    }
    
    private func tabLabel(for index: Int) -> String {
        switch index {
        case 0: return "Library"
        case 1: return "Downloads"
        case 2: return "Settings"
        default: return "Tab"
        }
    }
    
    private func customizeTabBar() {
        UITabBar.appearance().isHidden = true
    }
}

struct TabButton: View {
    let icon: String
    let label: String
    let isSelected: Bool
    let isDarkMode: Bool
    let action: () -> Void
    
    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.title2.weight(isSelected ? .bold : .medium))
                    .frame(height: 24)
                    .offset(y: -7)
                
                Text(label)
                    .font(.caption.weight(isSelected ? .bold : .medium))
                    .multilineTextAlignment(.center)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .offset(y: -7)
            }
            .foregroundStyle(isSelected ? .white : (isDarkMode ? .white.opacity(0.7) : .white.opacity(0.6)))
            .frame(maxWidth: .infinity)
            .frame(height: 69)
            .contentShape(Rectangle())
        }
        .buttonStyle(PlainButtonStyle())
        // Follows the iOS text size, up to what still fits in the bar's fixed height
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .accessibilityLabel(label)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

// MARK: - Shared help UI

/// The help button shown in the top bar of each screen that has a help sheet
struct HelpButton: View {
    let action: () -> Void
    @AppStorage("accentColor") private var accentColor: String = "systemBlue"

    var body: some View {
        Button(action: action) {
            Image(systemName: "questionmark")
                .font(.title3.weight(.semibold))
                .foregroundStyle(Color.fromStorage(accentColor))
        }
        .accessibilityLabel("Help")
    }
}

/// The title at the top of every help sheet
struct HelpSheetTitle: View {
    let text: String

    init(_ text: String) {
        self.text = text
    }

    var body: some View {
        Text(text)
            .font(.title)
            .bold()
            .foregroundStyle(.primary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.bottom, 20)
    }
}

#Preview {
    ContentView()
}
