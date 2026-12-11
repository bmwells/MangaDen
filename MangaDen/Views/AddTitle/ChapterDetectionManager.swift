//
//  ChapterDetectionManager.swift
//  MangaDen
//
//  Created by Brody Wells on 10/7/25.
//

import WebKit

class ChapterDetectionManager {
    
    // MARK: - Chapter Detection
    
    // Function to check for chapter word and alternatives
    static func checkForChapterWord(in webView: WKWebView, completion: @escaping (Bool) -> Void) {
        let javascript = """
        (function() {
            if (!document.body || !document.body.innerText) return false;
            
            // First, check for the specific site structure (div.flex.items-center with x-data)
            const chapterContainers = document.querySelectorAll('div.flex.items-center');
            for (let container of chapterContainers) {
                const xData = container.getAttribute('x-data');
                if (xData && xData.includes('new_chapter') && xData.includes('checkNewChapter')) {
                    const link = container.querySelector('a[href*="/chapters/"]');
                    if (link) {
                        return true;
                    }
                }
            }
            
            // Then check for general chapter patterns in text
            const text = document.body.innerText.toLowerCase();
            const patterns = [
                'chapter', 'chp', 'ch', 'chap',
                'issue', 'iss', 'is',
                'volume', 'vol', 'v',
                'episode', 'ep', 'eps',
                'part', 'pt'
            ];
            
            // Check for text patterns
            for (const pattern of patterns) {
                if (text.includes(pattern)) return true;
            }
            
            // Check for hashtag numbers
            if (/#\\d+/.test(text)) return true;
            
            // Check for links with /chapters/ in URL (specific to this site)
            const chapterLinks = document.querySelectorAll('a[href*="/chapters/"]');
            if (chapterLinks.length > 0) {
                return true;
            }
            
            return false;
        })();
        """
        
        webView.evaluateJavaScript(javascript) { result, error in
            DispatchQueue.main.async {
                if let error = error {
                    print("Error checking for chapter: \(error.localizedDescription)")
                    completion(false)
                    return
                }
                
                if let containsChapter = result as? Bool {
                    completion(containsChapter)
                } else {
                    completion(false)
                }
            }
        }
    }
    
    // Alternative approach: Find all potential chapter numbers
    static func findChapterNumbersProgrammatically(in webView: WKWebView, completion: @escaping ([Double]?) -> Void) {
        let javascript = """
        (function() {
            const text = document.body.innerText || '';
            const numbers = new Set();
            
            // Pattern to find numbers near chapter-related words
            const pattern = /(?:chapter|chp|ch|chap|issue|iss|is|volume|vol|v|episode|ep|eps|part|pt)[\\s:]*([\\d\\.]+)|#\\s*([\\d\\.]+)/gi;
            
            let match;
            while ((match = pattern.exec(text)) !== null) {
                const num = match[1] || match[2];
                if (num) {
                    numbers.add(parseFloat(num));
                }
            }
            
            return Array.from(numbers).sort((a, b) => a - b);
        })();
        """
        
        webView.evaluateJavaScript(javascript) { result, error in
            DispatchQueue.main.async {
                if let error = error {
                    print("Error finding chapter numbers: \(error.localizedDescription)")
                    completion(nil)
                    return
                }
                
                if let numbers = result as? [Double] {
                    completion(numbers)
                } else {
                    completion(nil)
                }
            }
        }
    }
    
    // Function to generate expected chapter numbers for validation
    static func generateExpectedChapterNumbers() -> [Double] {
        var chapters: [Double] = []
        
        // Generate numbers from 0.01 to 0.1 with 0.01 increments
        var current: Double = 0.01
        while current <= 0.1 {
            chapters.append(current)
            current += 0.01
            current = round(current * 100) / 100 // Prevent floating point errors
        }
        
        // Generate numbers from 0.2 to 1.0 with 0.1 increments
        current = 0.2
        while current <= 1.0 {
            chapters.append(current)
            current += 0.1
            current = round(current * 10) / 10
        }
        
        // Generate numbers from 2 to 10000 with 1 increments
        current = 2.0
        while current <= 10000.0 {
            chapters.append(current)
            current += 1.0
        }
        
        return chapters
    }
    
    // Function to find missing chapters
    static func findMissingChapters(foundChapters: [Double], expectedChapters: [Double]) -> [Double] {
        let foundSet = Set(foundChapters)
        return expectedChapters.filter { !foundSet.contains($0) }
    }
}

// MARK: - MangaFire

/// URL rules for mangafire.to. The site is a single-page app whose data comes from a signed,
/// encrypted API, so the app scrapes the page after the site's own code has rendered it.
///
/// Title page:   https://mangafire.to/title/2z2-soul-eaterr
/// Chapter page: https://mangafire.to/title/2z2-soul-eaterr/chapter/yd7od6
enum MangaFireSite {
    static let host = "mangafire.to"
    static let referer = "https://mangafire.to/"

    static func isMangaFire(_ url: URL?) -> Bool {
        guard let host = url?.host?.lowercased() else { return false }
        return host == Self.host || host.hasSuffix("." + Self.host)
    }

    static func isMangaFire(_ urlString: String?) -> Bool {
        isMangaFire(urlString.flatMap(URL.init(string:)))
    }

    /// True for `/title/<id>-<slug>` with nothing after it.
    static func isTitlePage(_ url: URL?) -> Bool {
        guard let url, isMangaFire(url) else { return false }
        let parts = url.pathComponents.filter { $0 != "/" }
        return parts.count == 2 && parts[0] == "title"
    }

    static func isTitlePage(_ urlString: String?) -> Bool {
        isTitlePage(urlString.flatMap(URL.init(string:)))
    }

    /// True for `/title/<id>-<slug>/chapter/<id>`.
    static func isChapterPage(_ url: URL?) -> Bool {
        guard let url, isMangaFire(url) else { return false }
        let parts = url.pathComponents.filter { $0 != "/" }
        return parts.count == 4 && parts[0] == "title" && parts[2] == "chapter"
    }

    /// The title page for a title or chapter URL, without query or fragment.
    static func titleURL(for url: URL?) -> URL? {
        guard let url, isMangaFire(url) else { return nil }
        let parts = url.pathComponents.filter { $0 != "/" }
        guard parts.count >= 2, parts[0] == "title" else { return nil }
        return URL(string: "https://\(host)/title/\(parts[1])")
    }

    /// Runs before the site's own scripts and makes the chapter list default to English.
    /// The site keeps the choice in `localStorage["mf24.ui-preferences"].state.chapter_language`.
    static let englishChapterListScript = WKUserScript(
        source: """
        (function () {
            try {
                var key = 'mf24.ui-preferences';
                var prefs = JSON.parse(localStorage.getItem(key) || '{}') || {};
                prefs.state = prefs.state || {};
                if (prefs.state.chapter_language !== 'en') {
                    prefs.state.chapter_language = 'en';
                    localStorage.setItem(key, JSON.stringify(prefs));
                }
            } catch (e) {}
        })();
        """,
        injectionTime: .atDocumentStart,
        forMainFrameOnly: true
    )
}

// MARK: - ReadComicsOnline (readcomicsonline.ru)

/// URL rules for readcomicsonline.ru: titles live at `/comic/<slug>` and issues at
/// `/comic/<slug>/<issue>`. Not to be confused with readcomiconline.li, which the generic
/// scraper handles.
enum ReadComicsOnlineSite {
    static let host = "readcomicsonline.ru"
    static let referer = "https://readcomicsonline.ru/"

    static func isReadComicsOnline(_ url: URL?) -> Bool {
        guard let host = url?.host?.lowercased() else { return false }
        return host == Self.host || host.hasSuffix("." + Self.host)
    }

    private static func pathParts(_ url: URL?) -> [String]? {
        guard let url, isReadComicsOnline(url) else { return nil }
        let parts = url.pathComponents.filter { $0 != "/" }
        return parts.first?.lowercased() == "comic" ? parts : nil
    }

    static func isTitlePage(_ url: URL?) -> Bool { pathParts(url)?.count == 2 }

    /// `/comic/<slug>/<issue>`, and `/comic/<slug>/<issue>/<page>` for a single page of it.
    static func isChapterPage(_ url: URL?) -> Bool {
        guard let count = pathParts(url)?.count else { return false }
        return count == 3 || count == 4
    }

    static func titleURL(for url: URL?) -> URL? {
        guard let parts = pathParts(url), parts.count >= 2 else { return nil }
        return URL(string: "https://\(host)/comic/\(parts[1])")
    }
}

// MARK: - Weeb Central (weebcentral.com)

/// URL rules for weebcentral.com: titles live at `/series/<id>/<slug>` and chapters at
/// `/chapters/<id>`. A chapter URL doesn't name its series, so for a chapter `titleURL` is nil and
/// the title has to be added from its series page.
enum WeebCentralSite {
    static let host = "weebcentral.com"
    static let referer = "https://weebcentral.com/"

    static func isWeebCentral(_ url: URL?) -> Bool {
        guard let host = url?.host?.lowercased() else { return false }
        return host == Self.host || host.hasSuffix("." + Self.host)
    }

    private static func pathParts(_ url: URL?) -> [String]? {
        guard let url, isWeebCentral(url) else { return nil }
        return url.pathComponents.filter { $0 != "/" }
    }

    /// `/series/<id>` or `/series/<id>/<slug>`
    static func isTitlePage(_ url: URL?) -> Bool {
        guard let parts = pathParts(url), parts.first?.lowercased() == "series" else { return false }
        return parts.count == 2 || parts.count == 3
    }

    /// `/chapters/<id>`
    static func isChapterPage(_ url: URL?) -> Bool {
        guard let parts = pathParts(url) else { return false }
        return parts.count == 2 && parts[0].lowercased() == "chapters"
    }

    static func titleURL(for url: URL?) -> URL? {
        guard isTitlePage(url), let parts = pathParts(url) else { return nil }
        return URL(string: "https://\(host)/" + parts.joined(separator: "/"))
    }
}

// MARK: - BatCave (batcave.biz)

/// URL rules for batcave.biz: titles live at `/<id>-<slug>.html` and issues at
/// `/reader/<title id>/<issue id>`. An issue URL doesn't carry the title's slug, so for an issue
/// `titleURL` is nil and the title has to be added from its own page.
enum BatCaveSite {
    static let host = "batcave.biz"
    static let referer = "https://batcave.biz/"

    static func isBatCave(_ url: URL?) -> Bool {
        guard let host = url?.host?.lowercased() else { return false }
        return host == Self.host || host.hasSuffix("." + Self.host)
    }

    private static func pathParts(_ url: URL?) -> [String]? {
        guard let url, isBatCave(url) else { return nil }
        return url.pathComponents.filter { $0 != "/" }
    }

    /// `/33051-absolute-batman-2024.html`
    static func isTitlePage(_ url: URL?) -> Bool {
        guard let parts = pathParts(url), parts.count == 1 else { return false }
        return parts[0].range(of: #"^\d+-.+\.html$"#, options: [.regularExpression, .caseInsensitive]) != nil
    }

    /// `/reader/33051/234430`, or the site's browser check (`/_c?u=<that issue>`) that it can
    /// show first and that forwards to the issue by itself
    static func isChapterPage(_ url: URL?) -> Bool {
        guard let parts = pathParts(url) else { return false }
        if parts.count == 3, parts[0].lowercased() == "reader" {
            return Int(parts[1]) != nil && Int(parts[2]) != nil
        }
        return isCheckPage(url, forwardingTo: isChapterPage)
    }

    /// The browser check page, `/_c?t=…&u=<page it forwards to>`
    static func isCheckPage(_ url: URL?, forwardingTo matches: (URL?) -> Bool = { _ in true }) -> Bool {
        guard let url, let parts = pathParts(url), parts == ["_c"],
              let target = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                .queryItems?.first(where: { $0.name == "u" })?.value,
              let targetURL = URL(string: target), isBatCave(targetURL), pathParts(targetURL) != ["_c"] else { return false }
        return matches(targetURL)
    }

    static func titleURL(for url: URL?) -> URL? {
        guard isTitlePage(url), let parts = pathParts(url) else { return nil }
        return URL(string: "https://\(host)/" + parts[0])
    }
}

// MARK: - Sites With Their Own Scrapers

/// A site whose title and chapter pages have dedicated scrapers instead of the generic ones.
enum ScrapedSite: CaseIterable {
    case mangaFire
    case readComicsOnline
    case weebCentral
    case batCave

    /// The site a URL belongs to, if it has dedicated scrapers.
    init?(url: URL?) {
        guard let site = Self.allCases.first(where: { $0.contains(url) }) else { return nil }
        self = site
    }

    init?(urlString: String?) {
        self.init(url: urlString.flatMap(URL.init(string:)))
    }

    var name: String {
        switch self {
        case .mangaFire: return "MangaFire"
        case .readComicsOnline: return "ReadComicsOnline"
        case .weebCentral: return "Weeb Central"
        case .batCave: return "BatCave"
        }
    }

    /// Sent with image requests; both sites' image servers refuse requests without it.
    var referer: String {
        switch self {
        case .mangaFire: return MangaFireSite.referer
        case .readComicsOnline: return ReadComicsOnlineSite.referer
        case .weebCentral: return WeebCentralSite.referer
        case .batCave: return BatCaveSite.referer
        }
    }

    func contains(_ url: URL?) -> Bool {
        switch self {
        case .mangaFire: return MangaFireSite.isMangaFire(url)
        case .readComicsOnline: return ReadComicsOnlineSite.isReadComicsOnline(url)
        case .weebCentral: return WeebCentralSite.isWeebCentral(url)
        case .batCave: return BatCaveSite.isBatCave(url)
        }
    }

    func isTitlePage(_ url: URL?) -> Bool {
        switch self {
        case .mangaFire: return MangaFireSite.isTitlePage(url)
        case .readComicsOnline: return ReadComicsOnlineSite.isTitlePage(url)
        case .weebCentral: return WeebCentralSite.isTitlePage(url)
        case .batCave: return BatCaveSite.isTitlePage(url)
        }
    }

    func isChapterPage(_ url: URL?) -> Bool {
        switch self {
        case .mangaFire: return MangaFireSite.isChapterPage(url)
        case .readComicsOnline: return ReadComicsOnlineSite.isChapterPage(url)
        case .weebCentral: return WeebCentralSite.isChapterPage(url)
        case .batCave: return BatCaveSite.isChapterPage(url)
        }
    }

    /// The title page for a title or chapter URL on this site.
    func titleURL(for url: URL?) -> URL? {
        switch self {
        case .mangaFire: return MangaFireSite.titleURL(for: url)
        case .readComicsOnline: return ReadComicsOnlineSite.titleURL(for: url)
        case .weebCentral: return WeebCentralSite.titleURL(for: url)
        case .batCave: return BatCaveSite.titleURL(for: url)
        }
    }

    /// Async function body that returns `{metadata, chapters: [{key, url, title, upload_date}]}`
    /// or `{error}`, and may post `{page, chapters}` progress to `mangaDenProgress`.
    var titleScript: String {
        switch self {
        case .mangaFire: return ChapterExtractionJavaScript.mangaFireTitleScript
        case .readComicsOnline: return ChapterExtractionJavaScript.readComicsOnlineTitleScript
        case .weebCentral: return ChapterExtractionJavaScript.weebCentralTitleScript
        case .batCave: return ChapterExtractionJavaScript.batCaveTitleScript
        }
    }

    /// Async function body that returns `{total, pages: [{page, src, width, height}], missing}` or `{error}`.
    var chapterScript: String {
        switch self {
        case .mangaFire: return ImageExtractionStrategies.mangaFireChapterScript
        case .readComicsOnline: return ImageExtractionStrategies.readComicsOnlineChapterScript
        case .weebCentral: return ImageExtractionStrategies.weebCentralChapterScript
        case .batCave: return ImageExtractionStrategies.batCaveChapterScript
        }
    }

    /// Scripts to install before the title page loads.
    var titleUserScripts: [WKUserScript] {
        switch self {
        case .mangaFire: return [MangaFireSite.englishChapterListScript]
        case .readComicsOnline, .weebCentral, .batCave: return []
        }
    }

    /// True when the chapter list is split over several pages, so progress can say which page it's on.
    var hasPagedChapterList: Bool { self == .mangaFire }

    var noChaptersMessage: String {
        switch self {
        case .mangaFire: return "No English chapters were found for this title."
        case .readComicsOnline: return "No issues were found for this title."
        case .weebCentral: return "No chapters were found for this title."
        case .batCave: return "No issues were found for this title."
        }
    }

    // Convenience lookups by URL

    static func titleURL(for url: URL?) -> URL? { ScrapedSite(url: url)?.titleURL(for: url) }
    static func isTitlePage(_ url: URL?) -> Bool { ScrapedSite(url: url)?.isTitlePage(url) ?? false }
    static func isTitlePage(_ urlString: String?) -> Bool { isTitlePage(urlString.flatMap(URL.init(string:))) }
    static func isChapterPage(_ url: URL?) -> Bool { ScrapedSite(url: url)?.isChapterPage(url) ?? false }
}
