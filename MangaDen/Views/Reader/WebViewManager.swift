//
//  WebViewManager.swift
//  MangaDen
//
//  Created by Brody Wells on 10/7/25.
//

import SwiftUI
import WebKit

@MainActor
class WebViewManager: NSObject, ObservableObject {
    @Published var isLoading: Bool = false
    @Published var error: String?
    @Published var downloadProgress: String = ""

    var webView: WKWebView?
    var currentURL: URL?

    // MARK: - Navigation Delegate
    weak var navigationDelegate: WKNavigationDelegate? {
        didSet {
            webView?.navigationDelegate = navigationDelegate
        }
    }

    func loadChapter(url: URL) {
        isLoading = true
        error = nil
        currentURL = url

        let webConfiguration = WKWebViewConfiguration()
        // A fresh store per chapter, except on sites behind a "verify you are human" check: those
        // share the in-app browser's cookies so a check passed there also lets the reader in
        webConfiguration.websiteDataStore = WebViewUserAgentManager.needsDefaultUserAgent(url) ? .default() : .nonPersistent()

        // Replace any previous web view
        if let previous = self.webView {
            previous.stopLoading()
            previous.navigationDelegate = nil
            OffscreenWebView.detach(previous)
        }

        let webView: WKWebView
        if MangaFireSite.isMangaFire(url) || WebViewUserAgentManager.needsDefaultUserAgent(url) {
            // MangaFire's reader only mounts the pages near the viewport, so it needs a real one.
            // Sites behind Cloudflare need one too: its automatic "verify you are human" check runs on
            // timers that WebKit throttles in a web view outside any window, so it can stall there.
            webView = OffscreenWebView.make(configuration: webConfiguration)
        } else {
            webView = WKWebView(frame: .zero, configuration: webConfiguration)
        }

        // FORCE iPHONE USER AGENT ON iPAD
        if UIDevice.current.userInterfaceIdiom == .pad {
            webView.customUserAgent = WebViewUserAgentManager.userAgent(WebViewUserAgentManager.mobileUserAgent, for: url)
        }

        webView.navigationDelegate = self.navigationDelegate
        self.webView = webView

        let request = URLRequest(url: url)
        webView.load(request)
    }

    func stopLoading() {
        webView?.stopLoading()
        isLoading = false
        error = "Download cancelled by user"
    }

    func clearContent() {
        // Stop any ongoing loading
        webView?.stopLoading()

        // Clear the WebView content by loading a blank page
        webView?.load(URLRequest(url: URL(string: "about:blank")!))

        // Clear navigation delegate to prevent callbacks
        webView?.navigationDelegate = nil

        // Clear current URL
        currentURL = nil

        // Update state
        isLoading = false
        error = nil
        downloadProgress = ""
    }

    func clearCache() {
        webView?.stopLoading()
        if let webView {
            OffscreenWebView.detach(webView)
        }
        webView = nil
        currentURL = nil
        isLoading = false

        // Clear cached files only. The default store is shared with the in-app browser and holds
        // cookies such as Cloudflare's clearance: deleting those would sign the person out of sites
        // and make every chapter start over at the "verify you are human" check.
        WKWebsiteDataStore.default().removeData(
            ofTypes: [WKWebsiteDataTypeDiskCache, WKWebsiteDataTypeMemoryCache],
            modifiedSince: Date.distantPast,
            completionHandler: {}
        )
    }
}

// MARK: - Offscreen Web Views

/// Hidden web views with a phone-sized viewport, for pages that render lazily or virtualize their
/// content (a zero-sized web view outside any window renders nothing for those). The view sits
/// behind the app's own UI, nearly transparent and not interactive.
@MainActor
enum OffscreenWebView {
    static let viewportSize = CGSize(width: 390, height: 844)

    static func make(configuration: WKWebViewConfiguration) -> WKWebView {
        let webView = WKWebView(frame: CGRect(origin: .zero, size: viewportSize), configuration: configuration)
        webView.isUserInteractionEnabled = false
        webView.alpha = 0.01
        webView.accessibilityElementsHidden = true
        attach(webView)
        return webView
    }

    static func attach(_ webView: WKWebView) {
        guard webView.superview == nil, let window = hostWindow else { return }
        window.insertSubview(webView, at: 0)
    }

    static func detach(_ webView: WKWebView) {
        // Only views parked by `attach` sit directly on a window
        guard webView.superview is UIWindow else { return }
        webView.removeFromSuperview()
    }

    private static var hostWindow: UIWindow? {
        let windows = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
        return windows.first(where: \.isKeyWindow) ?? windows.first
    }
}
