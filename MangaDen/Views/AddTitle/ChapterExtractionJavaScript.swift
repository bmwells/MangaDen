//
//  ChapterExtractionJavaScript.swift
//  MangaDen
//
//  Created by Brody Wells on 10/7/25.
//

import Foundation

class ChapterExtractionJavaScript {
    static func getChapterExtractionScript() -> String {
        return """
        (function() {
            const links = document.querySelectorAll('a');
            const chapterLinks = {};
            
            // Enhanced date patterns including M/DD/YYYY format
            const datePatterns = [
                /\\b\\d{1,2}\\/\\d{1,2}\\/\\d{4}\\b/, // M/DD/YYYY or MM/DD/YYYY
                /\\b\\d{1,2}\\/\\d{1,2}\\/\\d{2}\\b/, // M/DD/YY or MM/DD/YY
                /\\b\\d{1,2}[\\-]\\d{1,2}[\\-]\\d{4}\\b/, // MM-DD-YYYY, M-DD-YYYY
                /\\b\\d{4}[\\-]\\d{1,2}[\\-]\\d{1,2}\\b/, // YYYY-MM-DD
                /(?:Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec)[a-z]*\\s+\\d{1,2},?\\s+\\d{4}/i,
                /\\d{1,2}\\s+(?:Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec)[a-z]*\\s+\\d{4}/i,
                /(?:today|yesterday)\\b/i,
                /\\b(?:Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec)\\s+\\d{1,2},\\s+\\d{4}\\b/i // "Oct 7, 2025" format
            ];
        
        // Time-based patterns to remove from titles (hours ago, days ago, etc.)
                const timePatterns = [
                    /\\s*\\d+\\s+hours?\\s+ago\\s*/i,
                    /\\s*\\d+\\s+hrs?\\s+ago\\s*/i,
                    /\\s*\\d+\\s+days?\\s+ago\\s*/i,
                    /\\s*\\d+\\s+minutes?\\s+ago\\s*/i,
                    /\\s*\\d+\\s+mins?\\s+ago\\s*/i,
                    /\\s*\\d+\\s+seconds?\\s+ago\\s*/i,
                    /\\s*just\\s+now\\s*/i,
                    /\\s*\\d+[hdwm]\\s+ago\\s*/i, // 1h ago, 2d ago, etc.
                ];
                
                // Function to calculate actual date from relative time
                const calculateDateFromRelativeTime = (relativeTime) => {
                    const now = new Date();
                    const lowerTime = relativeTime.toLowerCase();
                    
                    // Extract number and unit
                    const timeMatch = lowerTime.match(/(\\d+)\\s*(hour|hr|minute|min|second|sec|day|week|month|year|h|d|w|m|y)s?\\s+ago/i);
                    if (!timeMatch) {
                        if (lowerTime.includes('just now')) {
                            // For "just now", return today's date without time
                            return formatDateWithoutTime(now);
                        }
                        return null;
                    }
                    
                    const amount = parseInt(timeMatch[1]);
                    const unit = timeMatch[2].toLowerCase();
                    const result = new Date(now);
                    
                    switch(unit) {
                        case 'minute': case 'min':
                        case 'second': case 'sec':
                            // For minutes/seconds, just return today's date
                            return formatDateWithoutTime(now);
                        case 'hour': case 'hr': case 'h':
                            result.setHours(now.getHours() - amount);
                            break;
                        case 'day': case 'd':
                            result.setDate(now.getDate() - amount);
                            break;
                        case 'week': case 'w':
                            result.setDate(now.getDate() - (amount * 7));
                            break;
                        case 'month': case 'm':
                            result.setMonth(now.getMonth() - amount);
                            break;
                        case 'year': case 'y':
                            result.setFullYear(now.getFullYear() - amount);
                            break;
                        default:
                            return null;
                    }
                    
                    // Return only the date part without time
                    return formatDateWithoutTime(result);
                };
                
                // Helper function to format date without time
                const formatDateWithoutTime = (date) => {
                    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
                    const month = months[date.getMonth()];
                    const day = date.getDate();
                    const year = date.getFullYear();
                    return `${month} ${day}, ${year}`;
                };
        
                // Function to extract relative time from text
                const extractRelativeTime = (text) => {
                    const patterns = [
                        /(\\d+\\s+hours?\\s+ago)/i,
                        /(\\d+\\s+hrs?\\s+ago)/i,
                        /(\\d+\\s+days?\\s+ago)/i,
                        /(\\d+\\s+minutes?\\s+ago)/i,
                        /(\\d+\\s+mins?\\s+ago)/i,
                        /(\\d+\\s+seconds?\\s+ago)/i,
                        /(just\\s+now)/i,
                        /(\\d+[hdwm]\\s+ago)/i,
                    ];
                    
                    for (const pattern of patterns) {
                        const match = text.match(pattern);
                        if (match && match[1]) {
                            return match[1].trim();
                        }
                    }
                    return null;
                };
        
            // Pattern to exclude titles with numbers in parentheses (e.g., "Iron Man (2016)")
            const excludePattern = /\\(\\s*\\d{4}\\s*\\)|\\(\\s*\\d+\\s*\\)/;
            
            // Patterns to include special chapter identifiers
            const specialChapterPatterns = [
                /\\bFull\\b/i, // Matches "Full" word
                /\\(Part\\s+\\d+\\)/i, // Matches "(Part 1)", "(Part 2)", etc.
                /\\(Pt\\.\\s+\\d+\\)/i, // Matches "(Pt. 1)", "(Pt. 2)", etc.
                /\\bTPB\\b/i, // Matches "TPB" word
                /\\bOmnibus\\b/i, // Matches "Omnibus" word
                /\\bSpecial\\b/i, // Matches "Special" word
                /\\bOne[\\-\\s]?Shot\\b/i, // Matches "One-Shot", "One Shot"
                /\\bExtra\\b/i, // Matches "Extra" word
                /\\bBonus\\b/i, // Matches "Bonus" word
                /\\bAnnual\\b/i, // Matches "Annual" word
                /\\bThe_Deluxe_Edition\\b/i // Matches "The_Deluxe_Edition"
            ];
            
            // Get current page URL to filter same-series chapters
            const currentUrl = window.location.href;
            let currentMangaId = null;
            
            // Extract manga ID from current URL (common patterns for manga sites)
            const urlPatterns = [
                /\\/manga\\/([^\\/]+)/,
                /\\/series\\/([^\\/]+)/,
                /\\/comic\\/([^\\/]+)/,
                /\\/title\\/([^\\/]+)/,
                /\\/read\\/([^\\/]+)/,
                /manga=([^&]+)/,
                /series=([^&]+)/,
                /comic=([^&]+)/
            ];
            
            for (const pattern of urlPatterns) {
                const match = currentUrl.match(pattern);
                if (match && match[1]) {
                    currentMangaId = match[1];
                    break;
                }
            }
            
            // If we can't extract a clean ID, use a simpler approach
            if (!currentMangaId) {
                // Use domain and path to create a base pattern
                const urlObj = new URL(currentUrl);
                const pathParts = urlObj.pathname.split('/').filter(part => part.length > 2);
                if (pathParts.length > 0) {
                    currentMangaId = pathParts[pathParts.length - 1];
                }
            }
            
            // Special logic for readcomiconline.li site
            const isReadComicOnline = currentUrl.includes('readcomiconline.li');
            
            // First, check if there's a table with chapter/date structure
            const tableDateMap = findDatesInTables();
            
            // Store links that might be title-only chapters
            const potentialTitleOnlyLinks = [];
            
            // First try to find the specific site structure (div.flex.items-center with x-data)
            const chapterContainers = document.querySelectorAll('div.flex.items-center');
            let foundSpecificStructure = false;
            
            for (let container of chapterContainers) {
                // Check if this container has the x-data attribute pattern for chapters
                const xData = container.getAttribute('x-data');
                if (xData && xData.includes('new_chapter') && xData.includes('checkNewChapter')) {
                    // Find the anchor tag inside this container
                    const link = container.querySelector('a[href*="/chapters/"]');
                    if (link) {
                        foundSpecificStructure = true;
                        const href = link.href;
                        const text = (link.textContent || link.innerText || '').trim();
                        
                        if (!text || !href) continue;
                        
                        // Skip titles with numbers in parentheses
                        if (excludePattern.test(text)) {
                            continue;
                        }
                        
                        // Filter out links from different manga series
                        if (currentMangaId && !href.includes(currentMangaId)) {
                            continue;
                        }
                        
                        // Extract chapter number from the text
                        let chapterNumber = null;
                        let cleanTitle = text;
                        
                        // Pattern to extract chapter number
                        const chapterPattern = /Chapter\\s+(\\d+(?:\\.\\d+)?)/i;
                        const match = text.match(chapterPattern);
                        if (match && match[1]) {
                            chapterNumber = match[1];
                        } else {
                            // Fallback to existing patterns
                            const pattern1 = /(chapter|chp|ch|chap|issue|iss|is|volume|vol|v|episode|ep|eps|part|pt)[\\s:]*([\\d\\.]+)/i;
                            let match1 = text.match(pattern1);
                            if (match1 && match[2]) {
                                chapterNumber = match1[2];
                            }
                            
                            if (!chapterNumber) {
                                const pattern2 = /#\\s*([\\d\\.]+)/i;
                                let match2 = text.match(pattern2);
                                if (match2 && match2[1]) {
                                    chapterNumber = match2[1];
                                }
                            }
                            
                            if (!chapterNumber) {
                                const numberMatch = text.match(/\\b(\\d+(?:\\.\\d+)?)\\b/);
                                if (numberMatch) {
                                    chapterNumber = numberMatch[1];
                                }
                            }
                        }
                        
                        // Extract date from time element
                            let uploadDate = null;
                            const timeElement = container.querySelector('time[datetime]');
                            if (timeElement) {
                                const datetime = timeElement.getAttribute('datetime');
                                if (datetime) {
                                    uploadDate = datetime;
                                } else {
                                    uploadDate = timeElement.textContent.trim();
                                }
                            }
                            
                            // Check for relative time patterns in the text
                            if (!uploadDate) {
                                const relativeTime = extractRelativeTime(text);
                                if (relativeTime) {
                                    const calculatedDate = calculateDateFromRelativeTime(relativeTime);
                                    if (calculatedDate) {
                                        uploadDate = calculatedDate;
                                    }
                                }
                            }
                            
                            // If no date found, use existing date detection methods
                            if (!uploadDate) {
                                for (const pattern of datePatterns) {
                                    const dateMatch = text.match(pattern);
                                    if (dateMatch) {
                                        uploadDate = dateMatch[0];
                                        break;
                                    }
                                }
                            }
                        
                        if (!uploadDate) {
                            uploadDate = findDateInTableMap(link, tableDateMap);
                        }
                        
                        if (!uploadDate) {
                            uploadDate = findDateInNearbyElements(link);
                        }
                        
                       // Clean the title by removing dates if they were accidentally included
                           let finalTitle = cleanTitle;
                           if (uploadDate && finalTitle.includes(uploadDate)) {
                               finalTitle = finalTitle.replace(uploadDate, '').trim();
                               finalTitle = finalTitle.replace(/^[\\s\\.,;:-]+|[\\s\\.,;:-]+$/g, '').trim();
                           }
                           
                           // Remove time patterns from final title
                           for (const timePattern of timePatterns) {
                               finalTitle = finalTitle.replace(timePattern, '').trim();
                           }
                           finalTitle = finalTitle.replace(/^[\\s\\.,;:-]+|[\\s\\.,;:-]+$/g, '').trim();
                        
                        if (chapterNumber) {
                            const chapterData = {
                                "url": href,
                                "title": finalTitle || text
                            };
                            
                            if (uploadDate) {
                                chapterData["upload_date"] = uploadDate;
                            }
                            
                            chapterLinks[chapterNumber] = chapterData;
                        } else {
                            // Check if this might be a title-only chapter
                            if (!/\\d/.test(text) && text.length > 3) {
                                potentialTitleOnlyLinks.push({
                                    text: text,
                                    href: href,
                                    link: link
                                });
                            }
                        }
                    }
                }
            }
            
            // If we didn't find the specific structure, use the general approach
            if (!foundSpecificStructure) {
                for (let link of links) {
                    const text = (link.textContent || link.innerText || '').trim();
                    const href = link.href;
                    
                    if (!text || !href) continue;
                    
                    // Skip titles with numbers in parentheses (e.g., "Iron Man (2016)")
                    if (excludePattern.test(text)) {
                        continue;
                    }
                    
                    // Special filtering for readcomiconline.li
                    if (isReadComicOnline) {
                        // Ensure we only add links for the current title
                        const currentTitleUrl = currentUrl.toLowerCase();
                        const linkUrl = href.toLowerCase();
                        
                        // Skip URLs that are different titles (like Omnibus, Super-Special)
                        if (linkUrl.includes('/comic/ultimate-spider-man-omnibus') || 
                            linkUrl.includes('/comic/ultimate-spider-man-super-special')) {
                            continue;
                        }
                        
                        // Only include links that belong to the current title
                        if (!linkUrl.includes(currentTitleUrl.split('/comic/')[1])) {
                            continue;
                        }
                    }
                    
                    // Check if text contains special chapter identifiers
                    let hasSpecialChapterIdentifier = false;
                    for (const pattern of specialChapterPatterns) {
                        if (pattern.test(text)) {
                            hasSpecialChapterIdentifier = true;
                            break;
                        }
                    }
                    
                    // Filter out links from different manga series
                    if (currentMangaId && !isReadComicOnline) {
                        let isSameSeries = false;
                        
                        // Check if link href contains the current manga ID
                        if (href.includes(currentMangaId)) {
                            isSameSeries = true;
                        }
                        
                        // Additional checks for common URL patterns
                        if (!isSameSeries) {
                            // Check for similar URL structure
                            const linkUrlObj = new URL(href);
                            const currentUrlObj = new URL(currentUrl);
                            
                            // Same domain and similar path structure
                            if (linkUrlObj.hostname === currentUrlObj.hostname) {
                                const linkPathParts = linkUrlObj.pathname.split('/').filter(part => part.length > 2);
                                const currentPathParts = currentUrlObj.pathname.split('/').filter(part => part.length > 2);
                                
                                if (linkPathParts.length > 0 && currentPathParts.length > 0) {
                                    // Check if last path segment is similar (common for chapter pages)
                                    const lastLinkPart = linkPathParts[linkPathParts.length - 1];
                                    const lastCurrentPart = currentPathParts[currentPathParts.length - 1];
                                    
                                    if (lastLinkPart && lastCurrentPart) {
                                        // Check for common prefixes or patterns
                                        const linkBase = lastLinkPart.replace(/[^a-z]/gi, '');
                                        const currentBase = lastCurrentPart.replace(/[^a-z]/gi, '');
                                        
                                        if (linkBase.length > 3 && currentBase.length > 3 &&
                                            (linkBase.includes(currentBase) || currentBase.includes(linkBase))) {
                                            isSameSeries = true;
                                        }
                                    }
                                }
                            }
                        }
                        
                        if (!isSameSeries) {
                            continue; // Skip links from different series
                        }
                    }
                    
                    // Try to extract chapter number with various patterns
                    let chapterNumber = null;
                    let cleanTitle = text; // Start with original text
                    
                    // Special numbering logic for readcomiconline.li
                    if (isReadComicOnline) {
                        // Handle Annuals - numbered as 100000, 200000, etc.
                        const annualMatch = text.match(/_Annual\\s+(\\d+)/i);
                        if (annualMatch) {
                            const annualNum = parseInt(annualMatch[1]);
                            chapterNumber = (annualNum * 100000).toString();
                        }
                        // Handle TPB (Trade Paperbacks) - numbered as 11000, 12000, 21000, etc.
                        else if (text.includes('_TPB')) {
                            const tpbMatch = text.match(/_TPB\\s+(\\d+)\\s*\\(Part\\s+(\\d+)\\)/i);
                            if (tpbMatch) {
                                const tpbNum = parseInt(tpbMatch[1]);
                                const partNum = parseInt(tpbMatch[2]);
                                chapterNumber = (tpbNum * 10000 + partNum * 1000).toString();
                            }
                        }
                        // Handle The_Deluxe_Edition - same numbering as TPB
                        else if (text.includes('_The_Deluxe_Edition')) {
                            const deluxeMatch = text.match(/_The_Deluxe_Edition\\s+(\\d+)\\s*\\(Part\\s+(\\d+)\\)/i);
                            if (deluxeMatch) {
                                const editionNum = parseInt(deluxeMatch[1]);
                                const partNum = parseInt(deluxeMatch[2]);
                                chapterNumber = (editionNum * 10000 + partNum * 1000).toString();
                            }
                        }
                        // Handle Specials - numbered as 1000, 2000, 3000, etc.
                        else if (text.includes('_Special')) {
                            // Assign sequential numbers for specials
                            const specialCount = Object.keys(chapterLinks).filter(key => 
                                chapterLinks[key].title && chapterLinks[key].title.includes('_Special')
                            ).length;
                            chapterNumber = ((specialCount + 1) * 1000).toString();
                        }
                        // Handle regular issues
                        else {
                            const issueMatch = text.match(/Issue\\s+#(\\d+(?:\\.\\d+)?)/i);
                            if (issueMatch) {
                                chapterNumber = issueMatch[1];
                            }
                        }
                    }
                    
                    // If not readcomiconline.li or no special numbering applied, use normal patterns
                    if (!chapterNumber) {
                        // Pattern 1: Chapter X, Issue X, Volume X, etc.
                        const pattern1 = /(chapter|chp|ch|chap|issue|iss|is|volume|vol|v|episode|ep|eps|part|pt)[\\s:]*([\\d\\.]+)/i;
                        let match1 = text.match(pattern1);
                        if (match1 && match1[2]) {
                            chapterNumber = match1[2];
                            // Don't modify the title - keep the full original text
                        }
                        
                        // Pattern 2: #X, #01, #001, etc.
                        if (!chapterNumber) {
                            const pattern2 = /#\\s*([\\d\\.]+)/i;
                            let match2 = text.match(pattern2);
                            if (match2 && match2[1]) {
                                chapterNumber = match2[1];
                                // Don't modify the title - keep the full original text
                            }
                        }
                        
                        // Pattern 3: Number at beginning or end (standalone numbers)
                        if (!chapterNumber) {
                            const pattern3 = /^\\s*([\\d\\.]+)\\s*$|\\b([\\d\\.]+)\\s*(?:chapter|chp|ch|chap|issue|iss|is|volume|vol|v|episode|ep|eps|part|pt)\\b/i;
                            let match3 = text.match(pattern3);
                            if (match3 && (match3[1] || match3[2])) {
                                chapterNumber = match3[1] || match3[2];
                                // Don't modify the title - keep the full original text
                            }
                        }
                        
                        // Pattern 4: Look for numbers in the text (fallback)
                        if (!chapterNumber) {
                            const numberMatch = text.match(/\\b(\\d+(?:\\.\\d+)?)\\b/);
                            if (numberMatch) {
                                chapterNumber = numberMatch[1];
                                // Don't modify the title - keep the full original text
                            }
                        }
                        
                        // Pattern 5: Special chapter identifiers (assign special numbers)
                        if (!chapterNumber) {
                            // Enhanced detection for complex patterns like "Batman '66 [II] TPB 5 (Part 2)"
                            let tpbNumber = null;
                            let partNumber = null;
                            let hasSpecialIdentifier = false;
                            
                            // More robust TPB detection that handles various formats
                            const tpbPatterns = [
                                /TPB[\\s\\-]*(\\d+)/i,        // TPB 1, TPB-1, TPB1
                            ];
                            
                            // Try all TPB patterns
                            for (const pattern of tpbPatterns) {
                                const match = text.match(pattern);
                                if (match && match[1]) {
                                    tpbNumber = parseInt(match[1]);
                                    hasSpecialIdentifier = true;
                                    break;
                                }
                            }
                            
                            // Part number detection
                            const partPatterns = [
                                /\\(Part[\\s\\-]*(\\d+)\\)/i,    // (Part 1)
                                /\\(Pt\\.?[\\s\\-]*(\\d+)\\)/i,  // (Pt. 1), (Pt 1)
                                /Part[\\s\\-]*(\\d+)/i,          // Part 1 (without parentheses)
                                /Pt\\.?[\\s\\-]*(\\d+)/i         // Pt. 1, Pt 1 (without parentheses)
                            ];
                            
                            for (const pattern of partPatterns) {
                                const match = text.match(pattern);
                                if (match && match[1]) {
                                    partNumber = parseInt(match[1]);
                                    hasSpecialIdentifier = true;
                                    break;
                                }
                            }
                            
                            // Also check for other special identifiers as fallback
                            if (!hasSpecialIdentifier) {
                                for (const pattern of specialChapterPatterns) {
                                    if (pattern.test(text)) {
                                        hasSpecialIdentifier = true;
                                        break;
                                    }
                                }
                            }
                            
                            if (hasSpecialIdentifier) {
                                // Handle the Batman '66 series and similar patterns
                                if (tpbNumber !== null && partNumber !== null) {
                                    // Both TPB number and part number exist
                                    // Calculate sequential numbering: TPB1 Part1=1, TPB1 Part2=2, TPB2 Part1=3, etc.
                                    chapterNumber = ((tpbNumber - 1) * 2 + partNumber).toString();
                                } else if (tpbNumber !== null) {
                                    // Only TPB number exists
                                    chapterNumber = (900 + tpbNumber).toString(); // TPB1=901, TPB2=902, etc.
                                } else if (partNumber !== null) {
                                    // Only part number exists
                                    chapterNumber = (800 + partNumber).toString(); // Part1=801, Part2=802, etc.
                                } else {
                                    // Other special types
                                    if (/Full/i.test(text)) {
                                        chapterNumber = "701";
                                    } else if (/Omnibus/i.test(text)) {
                                        chapterNumber = "702";
                                    } else if (/Special/i.test(text)) {
                                        chapterNumber = "703";
                                    } else if (/One[\\-\\s]?Shot/i.test(text)) {
                                        chapterNumber = "704";
                                    } else if (/Extra/i.test(text)) {
                                        chapterNumber = "705";
                                    } else if (/Bonus/i.test(text)) {
                                        chapterNumber = "706";
                                    } else if (/TPB/i.test(text)) {
                                        chapterNumber = "707"; // TPB without number
                                    } else if (/Annual/i.test(text)) {
                                        chapterNumber = "708"; // Annual without number
                                    } else {
                                        chapterNumber = "799";
                                    }
                                }
                            }
                        }
                    }
                    
                    // Check if this might be a title-only chapter (no numbers found)
                    if (!chapterNumber) {
                        // Check if the URL structure suggests it's a chapter link
                        // For readcomiconline.li pattern: /Comic/Series-Name/Chapter-Title?id=number#page
                        const comicUrlPattern = /\\/Comic\\/[^\\/]+\\/[^\\/]+(?:\\?id=\\d+)?(?:#\\d+)?$/i;
                        
                        // Check if href follows the chapter URL pattern but text has no numbers
                        if (comicUrlPattern.test(href) &&
                            !/\\d/.test(text) && // No digits in text
                            text.length > 3 && // Reasonable length for a title
                            !hasSpecialChapterIdentifier) { // Not a special chapter
                            
                            // Store for later processing
                            potentialTitleOnlyLinks.push({
                                text: text,
                                href: href,
                                link: link
                            });
                            continue; // Skip normal processing for now
                        }
                    }
                    
                    if (chapterNumber) {
                        // Extract upload date (but don't remove from title)
                        let uploadDate = null;

                        // Check in the original text for dates (but don't modify title)
                        for (const pattern of datePatterns) {
                            const dateMatch = text.match(pattern);
                            if (dateMatch) {
                                uploadDate = dateMatch[0];
                                break;
                            }
                        }

                        // Check for relative time patterns in the text
                        if (!uploadDate) {
                            const relativeTime = extractRelativeTime(text);
                            if (relativeTime) {
                                const calculatedDate = calculateDateFromRelativeTime(relativeTime);
                                if (calculatedDate) {
                                    uploadDate = calculatedDate;
                                }
                            }
                        }

                        // If no date found, check table date map using link text or href
                        if (!uploadDate) {
                            uploadDate = findDateInTableMap(link, tableDateMap);
                        }
                        
                        // If still no date found, check nearby elements
                        if (!uploadDate) {
                            uploadDate = findDateInNearbyElements(link);
                        }
                        
                        // Clean the title by removing dates if they were accidentally included
                        let finalTitle = cleanTitle;
                        if (uploadDate && finalTitle.includes(uploadDate)) {
                            finalTitle = finalTitle.replace(uploadDate, '').trim();
                            // Clean up any leftover punctuation
                            finalTitle = finalTitle.replace(/^[\\s\\.,;:-]+|[\\s\\.,;:-]+$/g, '').trim();
                        }

                        // Remove time patterns from final title
                        for (const timePattern of timePatterns) {
                            finalTitle = finalTitle.replace(timePattern, '').trim();
                        }
                        finalTitle = finalTitle.replace(/^[\\s\\.,;:-]+|[\\s\\.,;:-]+$/g, '').trim();

                        const chapterData = {
                            "url": href,
                            "title": finalTitle || text // Use the cleaned title or original
                        };
                        
                        if (uploadDate) {
                            chapterData["upload_date"] = uploadDate;
                        }
                        
                        // Add special chapter type identifier
                        if (hasSpecialChapterIdentifier) {
                            let chapterType = "normal";
                            
                            if (/(Part|Pt\\.)\\s*\\d+/i.test(text)) {
                                chapterType = "part";
                            } else if (/Full/i.test(text)) {
                                chapterType = "full";
                            } else if (/TPB/i.test(text)) {
                                chapterType = "tpb";
                            } else if (/Omnibus/i.test(text)) {
                                chapterType = "omnibus";
                            } else if (/Special/i.test(text)) {
                                chapterType = "special";
                            } else if (/One[\\-\\s]?Shot/i.test(text)) {
                                chapterType = "oneshot";
                            } else if (/Extra/i.test(text)) {
                                chapterType = "extra";
                            } else if (/Bonus/i.test(text)) {
                                chapterType = "bonus";
                            } else if (/Annual/i.test(text)) {
                                chapterType = "annual";
                            } else if (/The_Deluxe_Edition/i.test(text)) {
                                chapterType = "deluxe";
                            }
                            
                            chapterData["chapter_type"] = chapterType;
                        }
                        
                        chapterLinks[chapterNumber] = chapterData;
                    }
                }
            }
            
            // Process title-only chapters
            if (potentialTitleOnlyLinks.length > 0) {
                // Use alphabetical ordering for title-only chapters
                potentialTitleOnlyLinks.sort((a, b) => a.text.localeCompare(b.text));
                
                let titleChapterCounter = 0.01; // Start at 0.01 to avoid conflicts with numbered chapters
                
                for (const titleLink of potentialTitleOnlyLinks) {
                    const chapterNumber = titleChapterCounter.toString();
                    titleChapterCounter++;
                    
                    // Extract upload date
                    let uploadDate = null;

                    // Check in the original text for dates (but don't modify title)
                    for (const pattern of datePatterns) {
                        const dateMatch = titleLink.text.match(pattern);
                        if (dateMatch) {
                            uploadDate = dateMatch[0];
                            break;
                        }
                    }

                    // Check for relative time patterns in the text
                    if (!uploadDate) {
                        const relativeTime = extractRelativeTime(titleLink.text);
                        if (relativeTime) {
                            const calculatedDate = calculateDateFromRelativeTime(relativeTime);
                            if (calculatedDate) {
                                uploadDate = calculatedDate;
                            }
                        }
                    }

                    // If no date found, check table date map using link text or href
                    if (!uploadDate) {
                        uploadDate = findDateInTableMap(titleLink.link, tableDateMap);
                    }
                    
                    // If still no date found, check nearby elements
                    if (!uploadDate) {
                        uploadDate = findDateInNearbyElements(titleLink.link);
                    }
                    
                    // Clean the title by removing dates if they were accidentally included
                    let finalTitle = titleLink.text;
                    if (uploadDate && finalTitle.includes(uploadDate)) {
                        finalTitle = finalTitle.replace(uploadDate, '').trim();
                        // Clean up any leftover punctuation
                        finalTitle = finalTitle.replace(/^[\\s\\.,;:-]+|[\\s\\.,;:-]+$/g, '').trim();
                    }

                    // Remove time patterns from final title
                    for (const timePattern of timePatterns) {
                        finalTitle = finalTitle.replace(timePattern, '').trim();
                    }
                    finalTitle = finalTitle.replace(/^[\\s\\.,;:-]+|[\\s\\.,;:-]+$/g, '').trim();

                    const chapterData = {
                        "url": titleLink.href,
                        "title": finalTitle || titleLink.text,
                        "chapter_type": "title_only"
                    };
                    
                    if (uploadDate) {
                        chapterData["upload_date"] = uploadDate;
                    }
                    
                    chapterLinks[chapterNumber] = chapterData;
                }
            }
            
            function findDatesInTables() {
                const dateMap = new Map();
                const tables = document.querySelectorAll('table');
                
                for (let table of tables) {
                    const rows = table.querySelectorAll('tr');
                    for (let row of rows) {
                        const cells = row.querySelectorAll('td, th');
                        if (cells.length >= 2) {
                            const leftCell = cells[0];
                            const rightCell = cells[1];
                            
                            // Check if right cell contains a date
                            const rightText = (rightCell.textContent || '').trim();
                            let foundDate = null;
                            
                            for (const pattern of datePatterns) {
                                const dateMatch = rightText.match(pattern);
                                if (dateMatch) {
                                    foundDate = dateMatch[0];
                                    break;
                                }
                            }
                            
                            if (foundDate) {
                                // Check left cell for chapter link or text
                                const leftLinks = leftCell.querySelectorAll('a');
                                if (leftLinks.length > 0) {
                                    for (let link of leftLinks) {
                                        const linkText = (link.textContent || '').trim();
                                        const linkHref = link.href;
                                        if (linkText) {
                                            dateMap.set(linkText, foundDate);
                                            dateMap.set(linkHref, foundDate);
                                        }
                                    }
                                } else {
                                    const leftText = (leftCell.textContent || '').trim();
                                    if (leftText) {
                                        dateMap.set(leftText, foundDate);
                                    }
                                }
                            }
                        }
                    }
                }
                return dateMap;
            }
            
            function findDateInTableMap(link, tableDateMap) {
                const linkText = (link.textContent || '').trim();
                const linkHref = link.href;
                
                // Try exact matches first
                if (tableDateMap.has(linkText)) {
                    return tableDateMap.get(linkText);
                }
                if (tableDateMap.has(linkHref)) {
                    return tableDateMap.get(linkHref);
                }
                
                // Try partial matches for link text
                for (let [key, value] of tableDateMap.entries()) {
                    if (linkText.includes(key) || key.includes(linkText)) {
                        return value;
                    }
                }
                
                return null;
            }
            
            function findDateInNearbyElements(element) {
                // Check parent
                if (element.parentElement) {
                    const parentText = element.parentElement.textContent;
                    for (const pattern of datePatterns) {
                        const match = parentText.match(pattern);
                        if (match) return match[0];
                    }
                }
                
                // Check siblings
                let sibling = element.previousElementSibling;
                while (sibling) {
                    const siblingText = sibling.textContent;
                    for (const pattern of datePatterns) {
                        const match = siblingText.match(pattern);
                        if (match) return match[0];
                    }
                    sibling = sibling.previousElementSibling;
                }
                
                sibling = element.nextElementSibling;
                while (sibling) {
                    const siblingText = sibling.textContent;
                    for (const pattern of datePatterns) {
                        const match = siblingText.match(pattern);
                        if (match) return match[0];
                    }
                    sibling = sibling.nextElementSibling;
                }
                
                // Check parent's siblings (for table-like structures)
                if (element.parentElement) {
                    const parentSibling = element.parentElement.previousElementSibling;
                    if (parentSibling) {
                        const parentSiblingText = parentSibling.textContent;
                        for (const pattern of datePatterns) {
                            const match = parentSiblingText.match(pattern);
                            if (match) return match[0];
                        }
                    }
                    
                    const nextParentSibling = element.parentElement.nextElementSibling;
                    if (nextParentSibling) {
                        const nextParentSiblingText = nextParentSibling.textContent;
                        for (const pattern of datePatterns) {
                            const match = nextParentSiblingText.match(pattern);
                            if (match) return match[0];
                        }
                    }
                }
                
                return null;
            }
            
            return Object.keys(chapterLinks).length > 0 ? chapterLinks : null;
        })();
        """
    }

    // MARK: - MangaFire title page

    /// Async function body for `WKWebView.callAsyncJavaScript` on a MangaFire title page.
    ///
    /// Reads the title metadata, switches the chapter list to English, then walks every page of the
    /// paginated list and returns each English chapter number once (see the source choice below).
    /// Progress is posted to the `mangaDenProgress` message handler as `{ page, chapters }`.
    ///
    /// Returns `{ metadata: {title, author, status, title_image, source_url}, chapters: [{key, url,
    /// title, upload_date}], pages, filtered }` or `{ error }`.
    static let mangaFireTitleScript = #"""
        const sleep = ms => new Promise(r => setTimeout(r, ms));
        const waitFor = async (fn, timeout = 15000, step = 150) => {
            const start = Date.now();
            while (Date.now() - start < timeout) {
                const value = fn();
                if (value) return value;
                await sleep(step);
            }
            return null;
        };
        const text = el => (el ? el.textContent.replace(/\s+/g, ' ').trim() : '');
        const absolute = href => { try { return new URL(href, location.origin).href; } catch (e) { return null; } };
        // The site's menus react to pointer events; a bare .click() is ignored by some of them.
        const press = el => {
            const o = { bubbles: true, cancelable: true, view: window, button: 0 };
            el.dispatchEvent(new PointerEvent('pointerdown', { ...o, pointerType: 'mouse' }));
            el.dispatchEvent(new MouseEvent('mousedown', o));
            el.dispatchEvent(new PointerEvent('pointerup', { ...o, pointerType: 'mouse' }));
            el.dispatchEvent(new MouseEvent('mouseup', o));
            el.dispatchEvent(new MouseEvent('click', o));
        };
        const report = (page, chapters) => {
            try { window.webkit.messageHandlers.mangaDenProgress.postMessage({ page, chapters }); } catch (e) {}
        };

        // ---- Metadata ----
        if (!(await waitFor(() => document.querySelector('h1.hero__title'), 30000))) {
            return { error: 'This MangaFire page did not finish loading.' };
        }
        let sync = {};
        try { sync = JSON.parse(document.getElementById('syncData')?.textContent || '{}'); } catch (e) {}

        const badge = [...document.querySelectorAll('.hero__badges .badge')]
            .map(b => text(b).toLowerCase())
            .find(b => /releasing|ongoing|finished|completed|hiatus|discontinued|cancel/.test(b)) || '';
        const status = /releasing|ongoing/.test(badge) ? 'releasing'
            : /finished|completed/.test(badge) ? 'completed'
            : /hiatus/.test(badge) ? 'hiatus'
            : /discontinued|cancel/.test(badge) ? 'dropped'
            : 'unknown';
        const authors = [...new Set([...document.querySelectorAll('a[href*="/browse?authors="]')].map(text).filter(Boolean))];
        const cover = [...document.querySelectorAll('img')]
            .map(img => img.currentSrc || img.src)
            .find(src => /\/images\/poster\//.test(src)) || '';
        const metadata = {
            title: text(document.querySelector('h1.hero__title')) || sync.name || document.title,
            author: authors.join(', '),
            status,
            title_image: cover,
            source_url: sync.manga_url || location.href.split(/[?#]/)[0]
        };

        // ---- Chapter list ----
        const section = await waitFor(() => document.querySelector('section.chapters'), 20000);
        if (!section || !(await waitFor(() => section.querySelector('div.chapter a.chapter__num'), 20000))) {
            return { error: 'No chapters are listed on this MangaFire page.', metadata };
        }

        const rowsKey = () => [...section.querySelectorAll('div.chapter a.chapter__num')]
            .map(a => a.getAttribute('href')).join('|');
        const waitForNewRows = before => waitFor(() => {
            const key = rowsKey();
            return key && key !== before ? key : null;
        }, 15000);

        const chaptersTab = [...section.querySelectorAll('[role=tab]')].find(tab => text(tab) === 'Chapters');
        if (chaptersTab && chaptersTab.getAttribute('aria-selected') === 'false') {
            const before = rowsKey();
            press(chaptersTab);
            await waitForNewRows(before);
        }

        // Filter to English so fewer pages need walking. Rows are still checked by flag below.
        const languageButton = () => section.querySelector('button[aria-label^="Language"]');
        const isFilteredToEnglish = () => /:\s*(English|EN)\b/i.test(languageButton()?.getAttribute('aria-label') || '');
        for (let attempt = 0; attempt < 3 && !isFilteredToEnglish() && languageButton(); attempt++) {
            if (languageButton().getAttribute('aria-expanded') !== 'true') press(languageButton());
            const english = await waitFor(
                () => [...document.querySelectorAll('[role=listbox] [role=option]')].find(o => text(o) === 'English'),
                3000
            );
            if (!english) continue;
            const before = rowsKey();
            press(english);
            await waitForNewRows(before);
        }

        const isEnglish = row => /\/(gb|us)\.png/i.test(row.querySelector('img.flag')?.getAttribute('src') || '');
        const pager = () => section.querySelector('nav.pagination');
        const currentPage = () => parseInt(text(pager()?.querySelector('[aria-current="page"]')), 10) || 1;
        // The "Next page" arrow disappears near the end, so prefer the numbered button after the current one.
        const nextButton = () => {
            const nav = pager();
            if (!nav) return null;
            const target = String(currentPage() + 1);
            const numbered = [...nav.querySelectorAll('button')].find(b => text(b) === target);
            if (numbered) return numbered;
            const arrow = nav.querySelector('button[aria-label="Next page"]');
            return arrow && !arrow.disabled && arrow.getAttribute('aria-disabled') !== 'true' ? arrow : null;
        };

        const byUrl = new Map();
        let pages = 0;
        for (let guard = 0; guard < 1000; guard++) {
            pages++;
            for (const row of section.querySelectorAll('div.chapter')) {
                const link = row.querySelector('a.chapter__num');
                if (!link || !isEnglish(row)) continue;
                const label = text(link.querySelector('.chapter__label')) || text(link);
                const match = label.match(/(\d+(?:\.\d+)?)/);
                const url = absolute(link.getAttribute('href'));
                if (!match || !url || byUrl.has(url)) continue;
                byUrl.set(url, {
                    number: parseFloat(match[1]),
                    url,
                    title: label,
                    upload_date: text(row.querySelector('.chapter__time')),
                    official: !!row.querySelector('.chapter__official')
                });
            }
            report(pages, new Set([...byUrl.values()].map(c => c.number)).size);

            const next = nextButton();
            if (!next) break;
            const before = rowsKey();
            press(next);
            if (!(await waitForNewRows(before))) break;
        }

        // Official releases and community uploads can number the same story differently (2.1, 2.2
        // vs. 2), so don't interleave them: use the source with more chapters, and take the other
        // source only for whole chapter numbers the first doesn't cover.
        const uploads = [...byUrl.values()];
        const official = uploads.filter(c => c.official);
        const community = uploads.filter(c => !c.official);
        const distinct = list => new Set(list.map(c => c.number)).size;
        const [primary, secondary] = distinct(official) >= distinct(community) ? [official, community] : [community, official];
        const byNumber = new Map();
        for (const chapter of primary) {
            if (!byNumber.has(chapter.number)) byNumber.set(chapter.number, chapter);
        }
        const covered = new Set(primary.map(c => Math.floor(c.number)));
        for (const chapter of secondary) {
            if (!covered.has(Math.floor(chapter.number)) && !byNumber.has(chapter.number)) {
                byNumber.set(chapter.number, chapter);
            }
        }
        const chapters = [...byNumber.values()]
            .sort((a, b) => b.number - a.number)
            .map(c => ({ key: String(c.number), url: c.url, title: c.title, upload_date: c.upload_date }));

        return { metadata, chapters, pages, filtered: isFilteredToEnglish() };
        """#

    /// Reads a readcomicsonline.ru title: its metadata and every issue. The whole list is on one
    /// page. Regular issues ("#154") keep their numbers; extras ("#Annual 5", "#1 Noir Edition")
    /// are slotted just after the regular issue released on or before them (issue 81, then
    /// "Annual 4" as 81.5) so they don't collide with regular issue numbers.
    static let readComicsOnlineTitleScript = #"""
    const sleep = ms => new Promise(r => setTimeout(r, ms));
    const waitFor = async (fn, timeout = 15000, step = 150) => {
        const start = Date.now();
        while (Date.now() - start < timeout) {
            const value = fn();
            if (value) return value;
            await sleep(step);
        }
        return null;
    };
    const text = el => (el ? el.textContent.replace(/\s+/g, ' ').trim() : '');
    const isChallenge = () => /just a moment|security verification|attention required/i.test(document.title + ' ' + text(document.querySelector('h1, h2')));
    const report = (page, chapters) => {
        try { window.webkit.messageHandlers.mangaDenProgress.postMessage({ page, chapters }); } catch (e) {}
    };

    // Chapter rows link to /comic/<slug>/<chapter>
    const slug = (location.pathname.match(/^\/comic\/([^/]+)/) || [])[1];
    const chapterLinks = () => slug
        ? [...document.querySelectorAll(`a[href*="/comic/${slug}/"]`)].filter(a => a.querySelector('.text-brand-400'))
        : [];

    // Cloudflare's automatic "Just a moment..." check usually clears itself within a few seconds and
    // then reloads the page (ending this run; the app runs the script again), so keep waiting while
    // it shows. Only a check still up after the wait needs the person to pass it in the browser.
    const ready = await waitFor(() => document.querySelector('h1') && chapterLinks().length && !isChallenge(), 25000);
    if (!ready && isChallenge()) {
        return { error: 'readcomicsonline.ru is asking to verify you are human. Open the title in the Browser tab, complete the check, then try again.' };
    }
    if (!ready) return { error: 'No issues are listed on this readcomicsonline.ru page.' };

    // Metadata
    const h1 = document.querySelector('h1');
    const label = name => [...document.querySelectorAll('dl span, dl dt')].find(el => text(el).replace(/:$/, '').toLowerCase() === name);
    const valuesAfter = name => {
        const el = label(name);
        const box = el && (el.closest('dt, div') || el.parentElement);
        return box ? [...box.querySelectorAll('a')].map(text).filter(Boolean) : [];
    };
    const badge = [...document.querySelectorAll('span')].map(text).find(t => /^(ongoing|completed|complete|finished|hiatus|cancelled|canceled|discontinued)$/i.test(t)) || '';
    const status = /ongoing/i.test(badge) ? 'releasing' : /complete|finished/i.test(badge) ? 'completed'
        : /hiatus/i.test(badge) ? 'hiatus' : /cancel|discontinued/i.test(badge) ? 'dropped' : 'unknown';
    const cover = [...document.querySelectorAll('img')].map(img => img.currentSrc || img.src).find(src => /\/cover\//.test(src)) || '';
    // Many titles have no Author row and credit their creators only in the description, e.g.
    // "BATMAN LEGEND SCOTT SNYDER AND ICONIC ARTIST NICK DRAGOTTA ..." or "writer Nicole Andelfinger and
    // artist Sonia Liao". Read names only right after a role word ("writer", "artist", "written by", ...)
    // or just before "and artist", writers first.
    const creditsFromDescription = desc => {
        const tokens = (desc || '').match(/\p{L}[\p{L}\p{M}'’.\-]*|[^\s\p{L}]/gu) || [];
        const lower = w => (w || '').toLowerCase().replace(/\.$/, '');
        const isCap = w => /^\p{Lu}/u.test(w || '');
        const isInitial = w => /^\p{Lu}\.$/u.test(w || '');
        const WRITER = new Set(['writer', 'writers', 'scribe', 'novelist', 'author', 'legend', 'co-creator', 'creator', 'cartoonist']);
        const ARTIST = new Set(['artist', 'artists', 'illustrator', 'penciler', 'penciller']);
        const BY_WRITER = new Set(['written', 'story', 'words']);
        const BY_ARTIST = new Set(['art', 'illustrated', 'drawn', 'pencils']);
        const DESCRIPTOR = new Set(['superstar', 'blockbuster', 'iconic', 'breakout', 'acclaimed', 'critically', 'fan-favorite',
            'fan', 'favorite', 'legendary', 'eisner', 'harvey', 'hugo', 'award-winning', 'award', 'winning', 'winner', 'nominated',
            'bestselling', 'best-selling', 'rising', 'star', 'visionary', 'master', 'renowned', 'celebrated', 'beloved', 'veteran',
            'incredible', 'amazing', 'talented', 'superstars', 'new', 'up-and-coming', 'co-writer', 'series', 'comics', 'legends']);
        const NOT_NAME = new Set(['the', 'a', 'an', 'and', 'of', 'his', 'her', 'their', 'this', 'that', 'marvel', 'dc', 'image',
            'comics', 'batman', 'superman', 'spider-man', 'x-men', 'who', 'is', 'in', 'on', 'for', 'with', 'from', 'to', 'by']);
        const isRole = w => WRITER.has(lower(w)) || ARTIST.has(lower(w));
        const tidy = (w, last) => {
            if (last) w = w.replace(/['’][sS]$/, '');
            if (last && !isInitial(w)) w = w.replace(/\.$/, '');
            if (w === w.toUpperCase() && w.replace(/\./g, '').length > 1) w = w[0] + w.slice(1).toLowerCase();
            return w.replace(/([-'’])(\p{L}\p{L})/gu, (_, s, c) => s + c[0].toUpperCase() + c[1]);
        };
        const nameFrom = words => {
            if (words.length < 2) return '';
            if (words.some(w => NOT_NAME.has(lower(w)) || DESCRIPTOR.has(lower(w)) || isRole(w))) return '';
            return words.map((w, k) => tidy(w, k === words.length - 1)).join(' ');
        };
        // Up to two capitalized words (three when one is an initial) from i, after any praise words.
        // Returns the name and the index after it.
        const readForward = i => {
            while (i < tokens.length && DESCRIPTOR.has(lower(tokens[i]))) i++;
            const words = [];
            for (; i < tokens.length && words.length < 3 && isCap(tokens[i]); i++) {
                words.push(tokens[i]);
                if (words.length === 2 && !words.some(isInitial)) { i++; break; }
            }
            // "written by PLANET HULK writer Greg Pak": a name right before a role word is a work's title
            if (isRole(tokens[i]) || DESCRIPTOR.has(lower(tokens[i]))) return { name: '', end: i };
            return { name: nameFrom(words), end: i };
        };
        // The same, reading backwards from i, skipping a "(Earlier Work)" aside
        const readBackward = i => {
            if (tokens[i] === ')') { while (i >= 0 && tokens[i] !== '(') i--; i--; }
            const words = [];
            for (; i >= 0 && words.length < 3 && isCap(tokens[i]) && !DESCRIPTOR.has(lower(tokens[i])) && !isRole(tokens[i]); i--) {
                words.unshift(tokens[i]);
                if (words.length === 2 && !words.some(isInitial)) break;
            }
            return nameFrom(words);
        };
        const writers = [], artists = [];
        const add = (list, name) => { if (name && !writers.includes(name) && !artists.includes(name)) list.push(name); };
        // A role word, then names joined by "and": "writers Gardner Fox and Dennis O'Neil"
        const readList = (list, i) => {
            let { name, end } = readForward(i);
            while (name) {
                add(list, name);
                if (!['and', '&'].includes(lower(tokens[end]))) break;
                ({ name, end } = readForward(end + 1));
            }
        };
        tokens.forEach((tok, i) => {
            const w = lower(tok), prev = lower(tokens[i - 1]);
            if (WRITER.has(w) || (w === 'by' && BY_WRITER.has(prev))) readList(writers, i + 1);
            else if (ARTIST.has(w) || (w === 'by' && BY_ARTIST.has(prev))) readList(artists, i + 1);
            else if (w === 'and' || w === '&') {
                let j = i + 1;
                while (j < tokens.length && DESCRIPTOR.has(lower(tokens[j]))) j++;
                if (ARTIST.has(lower(tokens[j]))) add(writers, readBackward(i - 1));
            }
        });
        return [...writers, ...artists].slice(0, 4);
    };
    const description = text(document.querySelector('p.text-sm.leading-relaxed'))
        || (document.querySelector('meta[name="description"]') || {}).content || '';
    const metadata = {
        title: text(h1) || document.title.replace(/\s+[—-]\s+Read Comics Online$/i, ''),
        // The Author row when the title has one, else the creators named in the description
        author: (valuesAfter('author').length ? valuesAfter('author') : creditsFromDescription(description)).join(', '),
        status,
        title_image: cover,
        source_url: location.origin + '/comic/' + slug
    };

    // Dates look like "31 May 2022"; store them as "May 31, 2022" so the app can parse them
    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    const parseDate = s => {
        const m = (s || '').match(/(\d{1,2})\s+([A-Za-z]{3})[A-Za-z]*\s+(\d{4})/);
        if (!m) return null;
        const month = months.findIndex(x => x.toLowerCase() === m[2].toLowerCase());
        return month < 0 ? null : { time: Date.UTC(+m[3], month, +m[1]), label: `${months[month]} ${+m[1]}, ${m[3]}` };
    };

    // Rows in the order the site lists them (newest first)
    const rows = [];
    const seen = new Set();
    chapterLinks().forEach(a => {
        const url = new URL(a.getAttribute('href'), location.origin).href.split(/[?#]/)[0];
        if (seen.has(url)) return;
        seen.add(url);
        const name = text(a.querySelector('.text-brand-400')).replace(/^#\s*/, '').replace(/^[-–\s]+/, '');
        const dateEl = [...a.querySelectorAll('span')].find(s => parseDate(text(s)));
        rows.push({ url, name, date: dateEl ? parseDate(text(dateEl)) : null, number: null });
    });
    report(1, rows.length);

    // The site lists issues newest first, with specials placed where it wants them read.
    // Regular issues ("154", "63.") keep their number; every other row ("Annual 2025",
    // "92.BEY", "1 Noir Edition", a repeated number) gets a decimal number between the
    // regular issue listed just below it and the next regular number up, so sorting by
    // number gives back the site's order.
    const regularNumber = name => {
        const m = name.match(/^(\d+(?:\.\d+)?)\.?$/);
        return m ? parseFloat(m[1]) : null;
    };
    const used = new Set();
    rows.forEach(row => {
        const n = regularNumber(row.name);
        row.number = n !== null && !used.has(n) ? n : null;
        if (row.number !== null) used.add(row.number);
    });
    const regulars = [...used].sort((a, b) => a - b);
    const round = x => Math.round(x * 10000) / 10000;

    // Runs of unnumbered rows, each placed above the regular issue listed after the run
    for (let i = 0; i < rows.length; ) {
        if (rows[i].number !== null) { i++; continue; }
        let j = i;
        while (j < rows.length && rows[j].number === null) j++;
        const run = rows.slice(i, j);          // top of the list first
        let lo, hi;
        if (j < rows.length) {
            lo = rows[j].number;
            hi = regulars.find(n => n > lo);
            if (hi === undefined) hi = Math.floor(lo) + 1;
        } else {
            // At the very bottom: go below the regular issue listed just above
            hi = i > 0 ? rows[i - 1].number : 1;
            lo = [...regulars].reverse().find(n => n < hi);
            if (lo === undefined) lo = Math.ceil(hi) - 1;
        }
        // Nicest numbers that fit: .5 for one row, else .1, .2 ... then .01, .02 ...
        const k = run.length;
        let picks = null;
        if (k === 1 && round(lo + 0.5) < hi && !used.has(round(lo + 0.5))) picks = [round(lo + 0.5)];
        for (let step = 0.1; !picks && step >= 0.0001; step /= 10) {
            const free = [];
            for (let x = round(lo + step); x < hi && free.length < k; x = round(x + step)) {
                if (!used.has(x)) free.push(x);
            }
            if (free.length === k) picks = free;
        }
        if (picks) {
            picks.reverse().forEach((n, idx) => { run[idx].number = n; used.add(n); });
        }
        i = j;
    }

    const chapters = rows.filter(r => r.number !== null)
        .sort((a, b) => b.number - a.number)
        .map(c => ({
            key: String(c.number),
            url: c.url,
            title: /^\d/.test(c.name) ? `Issue #${c.name.replace(/\.$/, '')}` : c.name,
            upload_date: c.date ? c.date.label : ''
        }));

    return { metadata, chapters, pages: 1, filtered: true };
    """#

    /// Weeb Central series pages show the newest few chapters; the full list comes from
    /// `/series/<id>/full-chapter-list`, newest first, each row with an exact upload time.
    static let weebCentralTitleScript = #"""
    const sleep = ms => new Promise(r => setTimeout(r, ms));
    const waitFor = async (fn, timeout = 15000, step = 150) => {
        const start = Date.now();
        while (Date.now() - start < timeout) {
            const value = fn();
            if (value) return value;
            await sleep(step);
        }
        return null;
    };
    const text = el => (el ? el.textContent.replace(/\s+/g, ' ').trim() : '');
    const report = (page, chapters) => {
        try { window.webkit.messageHandlers.mangaDenProgress.postMessage({ page, chapters }); } catch (e) {}
    };

    // ---- Metadata ----
    const seriesMatch = location.pathname.match(/^\/series\/([^/]+)(?:\/([^/]+))?/);
    if (!seriesMatch) return { error: 'This is not a Weeb Central series page.' };
    const seriesID = seriesMatch[1];
    const h1 = await waitFor(() => document.querySelector('h1'), 20000);
    if (!h1) return { error: 'This Weeb Central page did not finish loading.' };

    // The details list: <li><strong>Author(s): </strong> <span><a>Name</a></span></li>
    const detail = label => [...document.querySelectorAll('li')]
        .find(li => new RegExp('^' + label, 'i').test(text(li.querySelector('strong'))));
    const values = label => {
        const li = detail(label);
        if (!li) return [];
        const links = [...li.querySelectorAll('a')].map(text).filter(Boolean);
        return links.length ? links : [text(li).replace(/^[^:]*:\s*/, '')].filter(Boolean);
    };
    const statusText = (values('Status')[0] || '').toLowerCase();
    const status = /ongoing|releasing/.test(statusText) ? 'releasing'
        : /complete|finished/.test(statusText) ? 'completed'
        : /hiatus/.test(statusText) ? 'hiatus'
        : /cancel|drop|discontinued/.test(statusText) ? 'dropped'
        : 'unknown';
    const titleText = text(h1) || document.title.replace(/\s*\|\s*Weeb Central\s*$/i, '');
    // The cover's <img> is a JPEG; its <source> twin is WebP
    const coverImg = [...document.querySelectorAll('img')].find(img => /\/cover\//.test(img.getAttribute('src') || '')
        && /cover$/i.test(img.alt || ''));
    const cover = (coverImg && new URL(coverImg.getAttribute('src'), location.href).href)
        || document.querySelector('meta[property="og:image"]')?.content || '';
    const metadata = {
        title: titleText,
        author: values('Author').join(', '),
        status,
        title_image: cover,
        source_url: location.origin + '/series/' + seriesID + (seriesMatch[2] ? '/' + seriesMatch[2] : '')
    };

    // ---- Chapter list ----
    // The page shows the newest few; "Show All Chapters" loads the rest from /full-chapter-list
    const chapterLinks = root => [...root.querySelectorAll('a[href*="/chapters/"]')];
    let links = [];
    try {
        const response = await fetch(location.origin + '/series/' + seriesID + '/full-chapter-list',
            { headers: { 'HX-Request': 'true' }, credentials: 'include' });
        if (response.ok) {
            links = chapterLinks(new DOMParser().parseFromString(await response.text(), 'text/html'));
        }
    } catch (e) {}
    if (!links.length) {
        // Fall back to the button the page itself uses
        const button = [...document.querySelectorAll('button')].find(b => /show all chapters/i.test(text(b)));
        if (button) {
            const before = chapterLinks(document).length;
            button.click();
            await waitFor(() => chapterLinks(document).length > before, 15000);
        }
        links = chapterLinks(document);
    }

    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    const dateLabel = iso => {
        const d = new Date(iso || '');
        return isNaN(d) ? '' : `${months[d.getMonth()]} ${d.getDate()}, ${d.getFullYear()}`;
    };

    // Rows in the order the site lists them (newest first)
    const rows = [];
    const seen = new Set();
    for (const a of links) {
        const url = new URL(a.getAttribute('href'), location.origin).href.split(/[?#]/)[0];
        if (seen.has(url)) continue;
        seen.add(url);
        // The label is the first span inside the row's "grow" span; the rest is "Last Read" and badges
        const name = text(a.querySelector('span.grow > span')) || text(a).replace(/\s*Last Read.*$/i, '');
        const time = a.querySelector('time');
        rows.push({ url, name, date: dateLabel(time && (time.getAttribute('datetime') || text(time))), number: null });
    }
    report(1, rows.length);
    if (!rows.length) return { error: 'No chapters are listed on this Weeb Central page.', metadata };

    // "Chapter 52.5", "Episode 12", "Vol. 3 Chapter 20" keep their number. Rows without one
    // ("Oneshot", "Special") and repeats of a number get a decimal between the chapter listed
    // just below them and the next chapter number up, so sorting by number keeps the site's order.
    const chapterNumber = name => {
        const m = name.match(/(?:chapter|episode|ch\.?|ep\.?)\s*(\d+(?:\.\d+)?)/i) || name.match(/^(\d+(?:\.\d+)?)\b/);
        return m ? parseFloat(m[1]) : null;
    };
    const used = new Set();
    rows.forEach(row => {
        const n = chapterNumber(row.name);
        row.number = n !== null && !used.has(n) ? n : null;
        if (row.number !== null) used.add(row.number);
    });
    const regulars = [...used].sort((a, b) => a - b);
    const round = x => Math.round(x * 10000) / 10000;

    for (let i = 0; i < rows.length; ) {
        if (rows[i].number !== null) { i++; continue; }
        let j = i;
        while (j < rows.length && rows[j].number === null) j++;
        const run = rows.slice(i, j);          // top of the list first
        let lo, hi;
        if (j < rows.length) {
            lo = rows[j].number;
            hi = regulars.find(n => n > lo);
            if (hi === undefined) hi = Math.floor(lo) + 1;
        } else {
            // At the very bottom: go below the chapter listed just above
            hi = i > 0 ? rows[i - 1].number : 1;
            lo = [...regulars].reverse().find(n => n < hi);
            if (lo === undefined) lo = Math.ceil(hi) - 1;
        }
        const k = run.length;
        let picks = null;
        if (k === 1 && round(lo + 0.5) < hi && !used.has(round(lo + 0.5))) picks = [round(lo + 0.5)];
        for (let step = 0.1; !picks && step >= 0.0001; step /= 10) {
            const free = [];
            for (let x = round(lo + step); x < hi && free.length < k; x = round(x + step)) {
                if (!used.has(x)) free.push(x);
            }
            if (free.length === k) picks = free;
        }
        if (picks) {
            picks.reverse().forEach((n, idx) => { run[idx].number = n; used.add(n); });
        }
        i = j;
    }

    const chapters = rows.filter(r => r.number !== null)
        .sort((a, b) => b.number - a.number)
        .map(c => ({ key: String(c.number), url: c.url, title: c.name || `Chapter ${c.number}`, upload_date: c.date }));

    return { metadata, chapters, pages: 1, filtered: true };
"""#

    /// batcave.biz title pages carry every issue in `window.__DATA__.chapters`, each with the
    /// site's list position (`posi`) and a "day.month.year" date.
    static let batCaveTitleScript = #"""
    const sleep = ms => new Promise(r => setTimeout(r, ms));
    const text = el => (el ? el.textContent.replace(/\s+/g, ' ').trim() : '');
    const report = (page, chapters) => {
        try { window.webkit.messageHandlers.mangaDenProgress.postMessage({ page, chapters }); } catch (e) {}
    };

    // The site may first pass the visit through its own check page (/_c?...), which forwards
    // here by itself. The title's issue list is in window.__DATA__.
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
    let data = null;
    for (let i = 0; i < 200; i++) {
        if (window.__DATA__ && Array.isArray(window.__DATA__.chapters) && document.querySelector('h1')) {
            data = window.__DATA__;
            break;
        }
        await sleep(150);
    }
    if (!data) {
        // Read the page's HTML directly as a fallback
        try {
            const html = await fetch(location.href.split('#')[0], { credentials: 'include' }).then(r => r.text());
            data = readData(html);
        } catch (e) {}
    }
    if (!data || !Array.isArray(data.chapters)) return { error: 'This batcave.biz page did not finish loading.' };

    // ---- Metadata ----
    // Details rows look like <li><div>Writer:</div> <a>Scott Snyder</a></li>
    const detail = label => [...document.querySelectorAll('li')]
        .find(li => new RegExp('^\\s*' + label + '\\s*:', 'i').test(text(li.querySelector('div')) || ''));
    const values = label => {
        const li = detail(label);
        if (!li) return [];
        const links = [...li.querySelectorAll('a')].map(text).filter(Boolean);
        if (links.length) return links;
        return text(li).replace(/^[^:]*:\s*/, '').split(/\s*,\s*/).filter(Boolean);
    };
    const statusText = (values('Release type')[0] || values('Status')[0] || '').toLowerCase();
    const status = /ongoing|releasing/.test(statusText) ? 'releasing'
        : /complete|finished|ended/.test(statusText) ? 'completed'
        : /hiatus/.test(statusText) ? 'hiatus'
        : /cancel|drop|discontinued/.test(statusText) ? 'dropped'
        : 'unknown';
    const seriesTitle = (data.title || text(document.querySelector('h1'))
        || document.title.replace(/\s+Comics Online.*$/i, '')).trim();
    const poster = document.querySelector('img[alt^="Poster"]');
    const cover = (poster && new URL(poster.getAttribute('src'), location.href).href)
        || document.querySelector('meta[property="og:image"]')?.content || '';
    const authors = [];
    for (const name of [...values('Writer'), ...values('Artist')]) {
        if (!authors.includes(name)) authors.push(name);
    }
    const metadata = {
        title: seriesTitle,
        author: authors.slice(0, 4).join(', '),
        status,
        title_image: cover,
        source_url: location.origin + location.pathname
    };

    // ---- Issues ----
    // Dates look like "9.07.2026" (day.month.year)
    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    const dateLabel = s => {
        const m = (s || '').match(/^(\d{1,2})\.(\d{1,2})\.(\d{4})$/);
        return m && +m[2] >= 1 && +m[2] <= 12 ? `${months[+m[2] - 1]} ${+m[1]}, ${m[3]}` : '';
    };
    // Issue names repeat the series title: "Absolute Batman (2024-) #2", "… _Annual 12", "… Issue #881"
    const issueName = title => {
        let name = (title || '').trim();
        if (seriesTitle && name.toLowerCase().startsWith(seriesTitle.toLowerCase())) name = name.slice(seriesTitle.length);
        return name.replace(/^[\s_#:-]+/, '').trim();
    };
    const regularNumber = name => {
        const m = name.match(/^(?:issue\s*)?#?\s*(\d+(?:\.\d+)?)\.?$/i);
        return m ? parseFloat(m[1]) : null;
    };

    // Rows in the order the site lists them (newest first, by the site's own position)
    const rows = [];
    const seen = new Set();
    const listed = [...data.chapters].sort((a, b) => (b.posi || 0) - (a.posi || 0));
    for (const c of listed) {
        if (!c || c.id == null) continue;
        const url = location.origin + '/reader/' + (data.news_id || '') + '/' + c.id;
        if (seen.has(url)) continue;
        seen.add(url);
        rows.push({ url, name: issueName(c.title_en || c.title), date: dateLabel(c.date), number: null });
    }
    report(1, rows.length);
    if (!rows.length) return { error: 'No issues are listed on this batcave.biz page.', metadata };

    // Regular issues keep their number. Every other row ("Annual 2025", "TPB …", a repeated
    // number) gets a decimal between the issue listed just below it and the next issue number
    // up, so sorting by number gives back the site's order.
    const used = new Set();
    rows.forEach(row => {
        const n = regularNumber(row.name);
        row.number = n !== null && !used.has(n) ? n : null;
        if (row.number !== null) used.add(row.number);
    });
    const regulars = [...used].sort((a, b) => a - b);
    const round = x => Math.round(x * 10000) / 10000;

    for (let i = 0; i < rows.length; ) {
        if (rows[i].number !== null) { i++; continue; }
        let j = i;
        while (j < rows.length && rows[j].number === null) j++;
        const run = rows.slice(i, j);          // top of the list first
        let lo, hi;
        if (j < rows.length) {
            lo = rows[j].number;
            hi = regulars.find(n => n > lo);
            if (hi === undefined) hi = Math.floor(lo) + 1;
        } else {
            // At the very bottom: go below the issue listed just above
            hi = i > 0 ? rows[i - 1].number : 1;
            lo = [...regulars].reverse().find(n => n < hi);
            if (lo === undefined) lo = Math.ceil(hi) - 1;
        }
        const k = run.length;
        let picks = null;
        if (k === 1 && round(lo + 0.5) < hi && !used.has(round(lo + 0.5))) picks = [round(lo + 0.5)];
        for (let step = 0.1; !picks && step >= 0.0001; step /= 10) {
            const free = [];
            for (let x = round(lo + step); x < hi && free.length < k; x = round(x + step)) {
                if (!used.has(x)) free.push(x);
            }
            if (free.length === k) picks = free;
        }
        if (picks) {
            picks.reverse().forEach((n, idx) => { run[idx].number = n; used.add(n); });
        }
        i = j;
    }

    const chapters = rows.filter(r => r.number !== null)
        .sort((a, b) => b.number - a.number)
        .map(c => ({
            key: String(c.number),
            url: c.url,
            title: regularNumber(c.name) !== null ? `Issue #${c.name.replace(/^(?:issue\s*)?#?\s*/i, '').replace(/\.$/, '')}` : (c.name || `Issue ${c.number}`),
            upload_date: c.date
        }));

    return { metadata, chapters, pages: 1, filtered: true };
"""#
}
