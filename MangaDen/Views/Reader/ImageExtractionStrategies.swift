//
//  ImageExtractionStrategies.swift
//  MangaDen
//
//  Created by Brody Wells on 10/7/25.
//

import WebKit

class ImageExtractionStrategies {
    
    // MARK: - Strategy 1 (Direct DOM inspection)
    func attemptExtractionStrategy1(webView: WKWebView, completion: @escaping ([EnhancedImageInfo]) -> Void) {
        let jsScript = """
        (function() {
            var images = [];
            var imgElements = document.querySelectorAll('img');
            
            for (var i = 0; i < imgElements.length; i++) {
                var img = imgElements[i];
                if (img.src && isImageUrl(img.src)) {
                    var rect = img.getBoundingClientRect();
                    images.push({
                        src: img.src,
                        width: rect.width,
                        height: rect.height,
                        position: i,
                        naturalWidth: img.naturalWidth,
                        naturalHeight: img.naturalHeight
                    });
                }
            }
            
            var lazyImages = document.querySelectorAll('img[data-src]');
            for (var i = 0; i < lazyImages.length; i++) {
                var img = lazyImages[i];
                if (img.dataset.src && isImageUrl(img.dataset.src)) {
                    var rect = img.getBoundingClientRect();
                    images.push({
                        src: img.dataset.src,
                        width: rect.width,
                        height: rect.height,
                        position: imgElements.length + i,
                        isLazy: true
                    });
                }
            }
            
            function isImageUrl(url) {
                // More permissive URL matching
                return url.match(/\\.(jpg|jpeg|png|gif|webp|bmp)(?:\\?|$)/i) &&
                       (url.includes('bp.blogspot.com') ||
                        url.includes('blogspot') ||
                        url.includes('mangafox') ||
                        url.includes('lowee.us') ||
                        url.includes('/chapter/') ||
                        url.includes('/Chapter/') ||
                        url.includes('page') ||
                        url.includes('Page') ||
                        url.match(/\\d/)); // Any URL containing numbers
            }
            
            return images;
        })();
        """
        
        webView.evaluateJavaScript(jsScript) { result, error in
            if let error = error {
                print("Strategy 1 failed: \(error)")
                completion([])
                return
            }
            
            guard let imageDicts = result as? [[String: Any]] else {
                completion([])
                return
            }
            
            let imageInfos = self.parseImageDicts(imageDicts)
            print("Strategy 1 parsed \(imageInfos.count) images")
            completion(imageInfos)
        }
    }
    
    // MARK: - Strategy 2 (HTML source regex)
    func attemptExtractionStrategy2(webView: WKWebView, completion: @escaping ([EnhancedImageInfo]) -> Void) {
        let jsScript = """
        (function() {
            var html = document.documentElement.outerHTML;
            var imageUrls = [];
            
            // Multiple regex patterns to catch different URL formats
            var patterns = [
                /https?:[^"']*\\.(?:jpg|jpeg|png|gif|webp|bmp)(?:\\?[^"']*)?/gi,
                /"([^"]*\\.(?:jpg|jpeg|png|gif|webp|bmp)[^"]*)"/gi,
                /'([^']*\\.(?:jpg|jpeg|png|gif|webp|bmp)[^']*)'/gi
            ];
            
            var allMatches = [];
            patterns.forEach(function(pattern) {
                var matches = html.match(pattern);
                if (matches) {
                    allMatches = allMatches.concat(matches);
                }
            });
            
            if (allMatches.length > 0) {
                var uniqueUrls = [...new Set(allMatches)];
                uniqueUrls.forEach(function(url, index) {
                    // Clean up URLs from quotes
                    var cleanUrl = url.replace(/^["']|["']$/g, '');
                    if (isRelevantImage(cleanUrl)) {
                        imageUrls.push({
                            src: cleanUrl,
                            width: 0,
                            height: 0,
                            position: index,
                            fromHtml: true
                        });
                    }
                });
            }
            
            function isRelevantImage(url) {
                // Less aggressive filtering
                if (url.includes('avatar') || url.includes('icon') || url.includes('logo') ||
                    url.includes('ads') || url.includes('banner') || url.length < 10) {
                    return false;
                }
                
                return url.includes('bp.blogspot.com') ||
                       url.includes('blogspot') ||
                       url.includes('mangafox') ||
                       url.includes('lowee.us') ||
                       url.includes('/chapter/') ||
                       url.includes('/Chapter/') ||
                       url.includes('page') ||
                       url.includes('Page') ||
                       /\\d/.test(url);
            }
            
            return imageUrls;
        })();
        """
        
        webView.evaluateJavaScript(jsScript) { result, error in
            if let error = error {
                print("Strategy 2 failed: \(error)")
                completion([])
                return
            }
            
            guard let imageDicts = result as? [[String: Any]] else {
                completion([])
                return
            }
            
            let imageInfos = self.parseImageDicts(imageDicts)
            print("Strategy 2 parsed \(imageInfos.count) images")
            completion(imageInfos)
        }
    }
    
    // MARK: - Strategy 3 (Position-based DOM)
    func attemptExtractionStrategy3(webView: WKWebView, completion: @escaping ([EnhancedImageInfo]) -> Void) {
        let jsScript = """
        (function() {
            function getElementTop(element) {
                var rect = element.getBoundingClientRect();
                return rect.top + window.pageYOffset;
            }
            
            var images = [];
            var imgElements = Array.from(document.querySelectorAll('img'));
            
            // Much less restrictive filtering - only filter very small images
            var visibleImages = imgElements
                .filter(img => img.src && isRelevantImage(img.src) && img.naturalWidth > 50)
                .map(img => ({
                    src: img.src,
                    width: img.naturalWidth,
                    height: img.naturalHeight,
                    position: getElementTop(img)
                }));
            
            function isRelevantImage(url) {
                return url.includes('bp.blogspot.com') ||
                       url.includes('blogspot') ||
                       url.includes('mangafox') ||
                       url.includes('lowee.us') ||
                       url.includes('/chapter/') ||
                       url.includes('/Chapter/') ||
                       url.includes('page') ||
                       url.includes('Page') ||
                       /\\d/.test(url);
            }
            
            visibleImages.sort((a, b) => a.position - b.position);
            return JSON.stringify(visibleImages);
        })();
        """
        
        webView.evaluateJavaScript(jsScript) { result, error in
            if let error = error {
                print("Strategy 3 failed: \(error)")
                completion([])
                return
            }
            
            if let jsonString = result as? String,
               let jsonData = jsonString.data(using: .utf8) {
                do {
                    let positionedImages = try JSONDecoder().decode([PositionedImageInfo].self, from: jsonData)
                    let enhancedImages = positionedImages.map { positionedImage in
                        EnhancedImageInfo(
                            src: positionedImage.src,
                            width: positionedImage.width,
                            height: positionedImage.height,
                            position: positionedImage.position,
                            alt: "",
                            className: "",
                            id: ""
                        )
                    }
                    print("Strategy 3 parsed \(enhancedImages.count) images")
                    completion(enhancedImages)
                } catch {
                    print("Strategy 3 JSON decode failed: \(error)")
                    completion([])
                }
            } else {
                completion([])
            }
        }
    }
    
    // MARK: - Strategy 0 (Page Navigation)
    func attemptExtractionStrategy0(webView: WKWebView,
                                  isCancelled: @escaping () -> Bool = { false },
                                  progressUpdate: ((String) -> Void)? = nil,
                                  completion: @escaping ([EnhancedImageInfo]) -> Void) {
        print("Strategy 0: Starting simplified page menu extraction")
        
        // Check for cancellation before starting
        if isCancelled() {
            print("Strategy 0: Cancellation detected before starting")
            completion([])
            return
        }
        
        // Simplified detection script
        let detectionScript = """
        (function() {
            // Look for obvious page navigation elements
            var pageElements = [];
            
            // Check for pagination containers
            var paginationSelectors = [
                '.pagination',
                '.page-nav',
                '.pages',
                '.page-numbers',
                '.pager',
                '[class*="page"]',
                '[id*="page"]'
            ];
            
            for (var i = 0; i < paginationSelectors.length; i++) {
                var elements = document.querySelectorAll(paginationSelectors[i]);
                elements.forEach(function(el) {
                    if (el.textContent && el.textContent.match(/\\d/)) {
                        pageElements.push({
                            type: 'container',
                            element: el.outerHTML.substring(0, 200),
                            text: el.textContent.trim().substring(0, 100)
                        });
                    }
                });
            }
            
            // Look for page links/buttons
            var allClickables = document.querySelectorAll('a, button, [onclick]');
            var pageLinks = [];
            
            for (var i = 0; i < allClickables.length; i++) {
                var el = allClickables[i];
                var text = (el.textContent || el.innerText || '').trim();
                
                if (text.match(/Page\\s*\\d+/i) ||
                    text.match(/\\d+\\s*\\/\\s*\\d+/) ||
                    text.match(/^\\d+$/) && text.length < 4) {
                    
                    pageLinks.push({
                        index: i,
                        text: text,
                        tag: el.tagName
                    });
                }
            }
            
            return {
                pageContainers: pageElements,
                pageLinks: pageLinks,
                summary: {
                    containers: pageElements.length,
                    links: pageLinks.length
                }
            };
        })();
        """
        
        webView.evaluateJavaScript(detectionScript) { [weak self] result, error in
            // Check for cancellation after detection
            if isCancelled() {
                print("Strategy 0: Cancellation detected after detection")
                completion([])
                return
            }
            
            if let error = error {
                print("Strategy 0 - Detection failed: \(error)")
                completion([])
                return
            }
                        
            guard let detectionData = result as? [String: Any],
                  let pageLinks = detectionData["pageLinks"] as? [[String: Any]] else {
                print("Strategy 0 - No page navigation detected")
                completion([])
                return
            }
            
            let linkCount = pageLinks.count
            
            if linkCount > 0 {
                // Instead of complex navigation, just extract from current page
                // and simulate multiple page loads by modifying the URL
                self?.extractWithSimulatedPagination(webView: webView,
                                                   pageLinks: pageLinks,
                                                   isCancelled: isCancelled,
                                                   progressUpdate: progressUpdate,
                                                   completion: completion)
            } else {
                completion([])
            }
        }
    }

    private func extractWithSimulatedPagination(webView: WKWebView,
                                              pageLinks: [[String: Any]],
                                              isCancelled: @escaping () -> Bool,
                                              progressUpdate: ((String) -> Void)? = nil,
                                              completion: @escaping ([EnhancedImageInfo]) -> Void) {
        
        var allImages: [EnhancedImageInfo] = []
        let maxPagesToExtract = min(60, pageLinks.count) // Max 60 pages to click
        var consecutiveSameImageCount = 0
        var lastImageCount = 0
        
        func extractPage(_ pageIndex: Int) {
            // Check for cancellation at the start of each page extraction
            if isCancelled() {
                let uniqueImages = self.removeDuplicateImages(allImages)
                let filteredImages = self.filterLogoImages(uniqueImages)
                completion(filteredImages)
                return
            }
            
            guard pageIndex < maxPagesToExtract else {
                // All pages processed
                let uniqueImages = self.removeDuplicateImages(allImages)
                let filteredImages = self.filterLogoImages(uniqueImages)
                completion(filteredImages)
                return
            }
            
            // Progress update for current page being processed - USE the callback
            progressUpdate?("Processing page \(pageIndex + 1) of \(maxPagesToExtract)...")
            
            let clickScript = """
            (function() {
                var pageLinks = \(self.convertToJSONString(pageLinks));
                if (pageLinks.length > \(pageIndex)) {
                    var linkInfo = pageLinks[\(pageIndex)];
                    var elements = document.querySelectorAll('a, button, [onclick]');
                    if (elements.length > linkInfo.index) {
                        elements[linkInfo.index].click();
                        return { success: true, page: \(pageIndex + 1) };
                    }
                }
                return { success: false };
            })();
            """
            
            webView.evaluateJavaScript(clickScript) { clickResult, error in
                // Check for cancellation after click
                if isCancelled() {
                    let uniqueImages = self.removeDuplicateImages(allImages)
                    let filteredImages = self.filterLogoImages(uniqueImages)
                    completion(filteredImages)
                    return
                }
                
                if let error = error {
                    print("Strategy 0 - Page \(pageIndex) click failed: \(error)")
                }
                
                // Wait for navigation
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { // Wait 0.5 seconds between page change
                    // Check for cancellation after delay
                    if isCancelled() {
                        let uniqueImages = self.removeDuplicateImages(allImages)
                        let filteredImages = self.filterLogoImages(uniqueImages)
                        completion(filteredImages)
                        return
                    }
                    
                    self.extractCurrentPageImages(webView: webView) { images in
                        // Check for cancellation after image extraction
                        if isCancelled() {
                            let uniqueImages = self.removeDuplicateImages(allImages)
                            let filteredImages = self.filterLogoImages(uniqueImages)
                            completion(filteredImages)
                            return
                        }
                        
                        let currentImageCount = images.count
                        
                        // Check if we're getting the same number of images consecutively
                        if currentImageCount == lastImageCount {
                            consecutiveSameImageCount += 1
                        } else {
                            consecutiveSameImageCount = 0
                        }
                        
                        lastImageCount = currentImageCount
                        allImages.append(contentsOf: images)
                        
                        // Stop early if last 4 pages had same image count
                        if consecutiveSameImageCount >= 4 {
                            let uniqueImages = self.removeDuplicateImages(allImages)
                            let filteredImages = self.filterLogoImages(uniqueImages)
                            completion(filteredImages)
                        } else {
                            // Continue to next page
                            extractPage(pageIndex + 1)
                        }
                    }
                }
            }
        }
        
        // Start extraction
        extractPage(0)
    }
    
    private func extractCurrentPageImages(webView: WKWebView, completion: @escaping ([EnhancedImageInfo]) -> Void) {
        // Use Strategy 1 for current page extraction as it's the most reliable
        attemptExtractionStrategy1(webView: webView, completion: completion)
    }
    
    private func removeDuplicateImages(_ images: [EnhancedImageInfo]) -> [EnhancedImageInfo] {
        var seen = Set<String>()
        var result: [EnhancedImageInfo] = []
        
        for image in images {
            if !seen.contains(image.src) {
                seen.insert(image.src)
                result.append(image)
            }
        }
        
        return result
    }
    
    private func filterLogoImages(_ images: [EnhancedImageInfo]) -> [EnhancedImageInfo] {
        return images.filter { image in
            if image.width == 79 && image.height == 97 {
                print("Strategy 0 - Filtering out logo-sized image: \(image.src) - size: \(image.width)×\(image.height)")
                return false
            }
            return true
        }
    }
    
    private func convertToJSONString(_ object: Any) -> String {
        guard let data = try? JSONSerialization.safeData(withJSONObject: object),
              let jsonString = String(data: data, encoding: .utf8) else {
            return "[]"
        }
        return jsonString
    }
    
    // MARK: - Image Dict Parsing
    
    private func parseImageDicts(_ dicts: [[String: Any]]) -> [EnhancedImageInfo] {
        var imageInfos: [EnhancedImageInfo] = []
        
        for dict in dicts {
            if let src = dict["src"] as? String {
                let width = (dict["width"] as? NSNumber)?.intValue ?? (dict["width"] as? Int) ?? (dict["naturalWidth"] as? Int) ?? 0
                let height = (dict["height"] as? NSNumber)?.intValue ?? (dict["height"] as? Int) ?? (dict["naturalHeight"] as? Int) ?? 0
                let position = (dict["position"] as? NSNumber)?.doubleValue ?? (dict["position"] as? Double) ?? 0
                
                imageInfos.append(EnhancedImageInfo(
                    src: src,
                    width: width,
                    height: height,
                    position: position,
                    alt: "",
                    className: "",
                    id: ""
                ))
            }
        }

        return imageInfos
    }

    // MARK: - Sites With Their Own Chapter Scripts

    /// Collects every page of a chapter on a site with its own chapter script, in reading order.
    /// Results come back with `position` = page number.
    ///
    /// - MangaFire's reader mounts only the pages near the viewport, in either a long strip
    ///   (`.reader-page[data-index]`) or a paged carousel. Every page image has `alt="Page N"` and
    ///   every layout has "Page N of T" jump buttons, so the script jumps to each page it hasn't
    ///   seen yet and waits for that image.
    /// - ReadComicsOnline sends every page in the HTML with `alt="… page N"`, so the script reads
    ///   them directly.
    /// Runs the site's chapter script. `completion` gets the pages found and whether the page was a
    /// "verify you are human" check; it is called exactly once, at the latest after `timeout` seconds,
    /// because a script running when the page replaces itself (as when a check clears) never answers.
    func attemptSiteExtraction(site: ScrapedSite, webView: WKWebView, timeout: TimeInterval = 30,
                               completion: @escaping ([EnhancedImageInfo], _ blockedByCheck: Bool) -> Void) {
        let name = site.name
        final class Once { var done = false }
        let once = Once()
        let finish: ([EnhancedImageInfo], Bool) -> Void = { pages, blocked in
            guard !once.done else { return }
            once.done = true
            completion(pages, blocked)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + timeout) {
            if !once.done { print("\(name): page extraction timed out (the page probably reloaded)") }
            finish([], false)
        }
        webView.callAsyncJavaScript(site.chapterScript, arguments: [:], in: nil, in: .page) { result in
            switch result {
            case .success(let value):
                guard let info = value as? [String: Any] else {
                    print("\(name): unexpected result \(String(describing: value))")
                    finish([], false)
                    return
                }
                if let error = info["error"] as? String {
                    print("\(name): \(error)")
                }
                if (info["challenge"] as? Bool) == true {
                    finish([], true)
                    return
                }
                let missing = info["missing"] as? [Int] ?? []
                if !missing.isEmpty {
                    print("\(name): pages that never loaded: \(missing)")
                }
                let pages = (info["pages"] as? [[String: Any]] ?? []).compactMap { page -> EnhancedImageInfo? in
                    guard let src = page["src"] as? String,
                          let number = (page["page"] as? NSNumber)?.intValue else { return nil }
                    return EnhancedImageInfo(
                        src: src,
                        width: (page["width"] as? NSNumber)?.intValue ?? 0,
                        height: (page["height"] as? NSNumber)?.intValue ?? 0,
                        position: Double(number),
                        alt: "Page \(number)",
                        className: "reader-page__image",
                        id: ""
                    )
                }
                print("\(name): found \(pages.count) of \((info["total"] as? NSNumber)?.intValue ?? 0) pages")
                finish(pages, false)
            case .failure(let error):
                print("\(name) extraction failed: \(error)")
                finish([], false)
            }
        }
    }

    static let mangaFireChapterScript = #"""
        const sleep = ms => new Promise(r => setTimeout(r, ms));
        const waitFor = async (fn, timeout = 15000, step = 100) => {
            const start = Date.now();
            while (Date.now() - start < timeout) {
                const value = fn();
                if (value) return value;
                await sleep(step);
            }
            return null;
        };
        const press = el => {
            const o = { bubbles: true, cancelable: true, view: window, button: 0 };
            el.dispatchEvent(new PointerEvent('pointerdown', { ...o, pointerType: 'mouse' }));
            el.dispatchEvent(new MouseEvent('mousedown', o));
            el.dispatchEvent(new PointerEvent('pointerup', { ...o, pointerType: 'mouse' }));
            el.dispatchEvent(new MouseEvent('mouseup', o));
            el.dispatchEvent(new MouseEvent('click', o));
        };

        const PAGE_BUTTON = /^Page (\d+) of (\d+)$/;
        const pageButtons = () => {
            const buttons = new Map();
            for (const button of document.querySelectorAll('button[aria-label^="Page "]')) {
                const m = (button.getAttribute('aria-label') || '').match(PAGE_BUTTON);
                if (m) buttons.set(parseInt(m[1], 10), { button, total: parseInt(m[2], 10) });
            }
            return buttons;
        };
        const totalPages = () => {
            const first = pageButtons().values().next().value;
            return first ? first.total : document.querySelectorAll('.reader-page[data-index]').length;
        };

        if (!(await waitFor(() => totalPages() > 0 && document.querySelector('img.reader-page__image'), 30000))) {
            return { error: 'Reader did not load', pages: [], total: 0, missing: [] };
        }
        // The page count settles once the chapter data has arrived
        let total = 0;
        for (let i = 0; i < 10 && total !== totalPages(); i++) { total = totalPages(); await sleep(200); }

        const found = new Map();
        const collect = () => {
            for (const img of document.querySelectorAll('img.reader-page__image')) {
                const m = (img.getAttribute('alt') || '').match(/Page (\d+)/);
                let page = m ? parseInt(m[1], 10) : NaN;
                if (isNaN(page)) {
                    const index = img.closest('[data-index]')?.dataset.index;
                    if (index != null) page = parseInt(index, 10) + 1;
                }
                const src = img.currentSrc || img.getAttribute('src') || '';
                if (!isNaN(page) && src && !src.startsWith('data:') && !found.has(page)) {
                    found.set(page, { page, src, width: img.naturalWidth || 0, height: img.naturalHeight || 0 });
                }
            }
        };

        const swiper = document.querySelector('.swiper')?.swiper;
        let usedSwiper = false;
        const goTo = page => {
            const stripPage = document.querySelector(`.reader-page[data-index="${page - 1}"]`);
            if (stripPage) stripPage.scrollIntoView({ block: 'center' });
            const jump = pageButtons().get(page);
            if (jump) { press(jump.button); return; }
            if (!stripPage && swiper) {
                // No jump buttons: step through the carousel from the start
                if (!usedSwiper) { swiper.slideTo(0, 0); usedSwiper = true; } else { swiper.slideNext(0); }
            }
        };

        for (let page = 1; page <= total; page++) {
            collect();
            if (found.has(page)) continue;
            goTo(page);
            await waitFor(() => { collect(); return found.has(page); }, 8000, 80);
        }
        collect();

        const missing = [];
        for (let page = 1; page <= total; page++) if (!found.has(page)) missing.push(page);
        const pages = [...found.values()].filter(p => p.page <= total).sort((a, b) => a.page - b.page);
        return { total, pages, missing };
        """#

    /// ReadComicsOnline issue pages list every page image in the HTML with `alt="… page N"`
    /// (the first page also appears once more as a preview). The page selector gives the total.
    /// If the page shows fewer images than that, the script reads the issue's HTML again.
    static let readComicsOnlineChapterScript = #"""
    const sleep = ms => new Promise(r => setTimeout(r, ms));
    const text = el => (el ? el.textContent.replace(/\s+/g, ' ').trim() : '');
    const isChallenge = () => /just a moment|security verification|attention required/i.test(document.title + ' ' + text(document.querySelector('h1, h2')));

    const collect = (root, found) => {
        for (const img of root.querySelectorAll('img')) {
            const m = (img.getAttribute('alt') || '').match(/\bpage\s+(\d+)\s*$/i);
            const src = (root === document && img.currentSrc) || img.getAttribute('src') || img.getAttribute('data-src') || '';
            if (!m || !src || src.startsWith('data:') || !/\/chapters\//.test(src)) continue;
            const page = parseInt(m[1], 10);
            if (!found.has(page)) {
                found.set(page, {
                    page,
                    src: new URL(src, location.href).href,
                    width: (root === document && img.naturalWidth) || 0,
                    height: (root === document && img.naturalHeight) || 0
                });
            }
        }
    };
    const totalPages = () => document.getElementById('page-list')?.options.length || 0;

    const found = new Map();
    for (let i = 0; i < 100 && !isChallenge(); i++) {
        collect(document, found);
        if (found.size && found.size >= totalPages()) break;
        await sleep(100);
    }
    if (isChallenge()) {
        // Report it at once: when the check clears it reloads the page, and the reader extracts again
        return { error: 'readcomicsonline.ru is asking to verify you are human. Open the issue in the Browser tab, complete the check, then try again.', challenge: true, pages: [], total: 0, missing: [] };
    }

    // The server always sends every page; if the reader has hidden some, read the HTML again
    let total = totalPages() || found.size;
    if (found.size < total) {
        try {
            const issueURL = location.href.split(/[?#]/)[0].replace(/^(.*\/comic\/[^/]+\/[^/]+).*$/, '$1');
            const html = await fetch(issueURL, { credentials: 'include' }).then(r => r.text());
            collect(new DOMParser().parseFromString(html, 'text/html'), found);
        } catch (e) {}
    }
    total = Math.max(total, ...found.keys(), 0);

    const missing = [];
    for (let page = 1; page <= total; page++) if (!found.has(page)) missing.push(page);
    const pages = [...found.values()].sort((a, b) => a.page - b.page);
    return { total, pages, missing };
    """#

    /// Weeb Central chapter pages list every page as `<img alt="Page N">`, loaded from
    /// `/chapters/<id>/images`. The script asks that endpoint for the long-strip view, which
    /// lists every page whatever reading mode is saved, and falls back to the page's own images.
    static let weebCentralChapterScript = #"""
    const sleep = ms => new Promise(r => setTimeout(r, ms));

    // Pages are <img alt="Page N">. The reader loads them from /chapters/<id>/images; ask for the
    // long-strip view, which lists every page whatever reading mode the site has saved.
    const collect = (root, found) => {
        for (const img of root.querySelectorAll('img')) {
            const m = (img.getAttribute('alt') || '').match(/^\s*page\s+(\d+)\s*$/i);
            const src = img.getAttribute('src') || img.getAttribute('data-src') || '';
            if (!m || !src || src.startsWith('data:')) continue;
            const page = parseInt(m[1], 10);
            if (!found.has(page)) {
                found.set(page, {
                    page,
                    src: new URL(src, location.href).href,
                    width: (root === document && img.naturalWidth) || 0,
                    height: (root === document && img.naturalHeight) || 0
                });
            }
        }
    };

    const found = new Map();
    const chapterPath = location.pathname.match(/^\/chapters\/[^/]+/);
    if (chapterPath) {
        try {
            const url = location.origin + chapterPath[0] + '/images?is_prev=False&current_page=1&reading_style=long_strip';
            const response = await fetch(url, { headers: { 'HX-Request': 'true' }, credentials: 'include' });
            if (response.ok) collect(new DOMParser().parseFromString(await response.text(), 'text/html'), found);
        } catch (e) {}
    }
    // Fall back to what the page itself shows
    for (let i = 0; i < 100 && !found.size; i++) {
        collect(document, found);
        if (!found.size) await sleep(100);
    }

    const total = Math.max(0, ...found.keys());
    const missing = [];
    for (let page = 1; page <= total; page++) if (!found.has(page)) missing.push(page);
    const pages = [...found.values()].sort((a, b) => a.page - b.page);
    return { total, pages, missing };
"""#

    /// batcave.biz readers list every page image, in order, in `window.__DATA__.images`
    /// (the `<img>` tags are lazy-loaded). Only the first `pages` images are shown, like the site.
    static let batCaveChapterScript = #"""
    const sleep = ms => new Promise(r => setTimeout(r, ms));

    // batcave.biz may first show its own browser check (/_c), which forwards to the issue by itself.
    // Report it at once: when the issue loads, the reader extracts again.
    if (location.pathname === '/_c') {
        return { error: 'batcave.biz is checking the browser before showing the issue.', challenge: true, pages: [], total: 0, missing: [] };
    }

    // The reader lists every page image, in order, in window.__DATA__.images (the <img> tags are
    // lazy-loaded, so most have no src until scrolled to). The site may first pass the visit
    // through its own check page, which forwards here by itself.
    // Like the site's reader, show only the first `pages` images (the list can carry an extra one)
    const fromData = data => {
        if (!data || !Array.isArray(data.images)) return [];
        const images = data.images.filter(u => typeof u === 'string' && u);
        const count = parseInt(data.pages || '0', 10);
        return count > 0 ? images.slice(0, count) : images;
    };
    // window.__DATA__ = {...} in the page's HTML, read as one balanced JSON object
    const readData = html => {
        const at = html.search(/window\.__DATA__\s*=\s*\{/);
        if (at < 0) return null;
        const open = html.indexOf('{', at);
        let depth = 0, inString = false, escaped = false;
        for (let i = open; i < html.length; i++) {
            const ch = html[i];
            if (inString) {
                if (escaped) escaped = false;
                else if (ch === '\\') escaped = true;
                else if (ch === '"') inString = false;
            } else if (ch === '"') inString = true;
            else if (ch === '{') depth++;
            else if (ch === '}' && --depth === 0) {
                try { return JSON.parse(html.slice(open, i + 1)); } catch (e) { return null; }
            }
        }
        return null;
    };
    let images = [];
    for (let i = 0; i < 150 && !images.length; i++) {
        images = fromData(window.__DATA__);
        if (!images.length) await sleep(100);
    }
    if (!images.length && /^\/reader\//.test(location.pathname)) {
        // Read the reader's HTML directly as a fallback
        try {
            const html = await fetch(location.href.split('#')[0], { credentials: 'include' }).then(r => r.text());
            images = fromData(readData(html));
        } catch (e) {}
    }
    if (!images.length) {
        // Last resort: the page's own <img alt="Page: N"> tags
        const found = new Map();
        for (const img of document.querySelectorAll('img')) {
            const m = (img.getAttribute('alt') || '').match(/^\s*page:?\s*(\d+)\s*$/i);
            const src = img.getAttribute('src') || img.getAttribute('data-src') || '';
            if (m && src && !src.startsWith('data:') && !found.has(+m[1])) found.set(+m[1], src);
        }
        images = [...found.entries()].sort((a, b) => a[0] - b[0]).map(e => e[1]);
    }

    const pages = images.map((src, i) => ({ page: i + 1, src: new URL(src, location.href).href, width: 0, height: 0 }));
    const listed = parseInt((window.__DATA__ && window.__DATA__.pages) || '0', 10) || 0;
    const total = Math.max(listed, pages.length);
    const missing = [];
    for (let page = pages.length + 1; page <= total; page++) missing.push(page);
    return { total, pages, missing };
"""#
}
