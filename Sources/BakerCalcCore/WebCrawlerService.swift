import Foundation
#if canImport(PDFKit)
import PDFKit
#endif

/// Result of fetching and extracting clean content from a single public webpage or PDF spec sheet.
public struct CrawledWebPage: Equatable, Sendable {
    public let url: String
    public let finalURL: String
    public let statusCode: Int
    public let contentType: String
    public let title: String
    public let metaDescription: String?
    public let extractedText: String
    public let structuredDataJSON: [String]
    public let links: [CrawledLink]
    public let truncated: Bool

    public init(
        url: String,
        finalURL: String,
        statusCode: Int,
        contentType: String,
        title: String,
        metaDescription: String? = nil,
        extractedText: String,
        structuredDataJSON: [String] = [],
        links: [CrawledLink] = [],
        truncated: Bool = false
    ) {
        self.url = url
        self.finalURL = finalURL
        self.statusCode = statusCode
        self.contentType = contentType
        self.title = title
        self.metaDescription = metaDescription
        self.extractedText = extractedText
        self.structuredDataJSON = structuredDataJSON
        self.links = links
        self.truncated = truncated
    }
}

/// One normalized link discovered during page extraction or crawling.
public struct CrawledLink: Equatable, Hashable, Sendable {
    public let text: String
    public let url: String

    public init(text: String, url: String) {
        self.text = text
        self.url = url
    }
}

/// Bounded breadth-first crawl result returned by `WebCrawlerService.crawlWebsite(...)`.
public struct WebCrawlResult: Equatable, Sendable {
    public let startURL: String
    public let pages: [CrawledWebPage]
    public let skippedURLs: [String]
    public let errors: [String]

    public init(
        startURL: String,
        pages: [CrawledWebPage],
        skippedURLs: [String] = [],
        errors: [String] = []
    ) {
        self.startURL = startURL
        self.pages = pages
        self.skippedURLs = skippedURLs
        self.errors = errors
    }
}

/// Typed errors surfaced by `WebCrawlerService`.
public enum WebCrawlerError: LocalizedError, Equatable, Sendable {
    case invalidURL(String)
    case blockedHost(String)
    case disallowedByRobots(String)
    case httpError(statusCode: Int, url: String)
    case responseTooLarge(maxBytes: Int)
    case unsupportedContentType(String)
    case networkError(String)

    public var errorDescription: String? {
        switch self {
        case .invalidURL(let raw):
            return "Invalid or unsupported URL: \(raw)"
        case .blockedHost(let host):
            return "Blocked private or local host for safety: \(host)"
        case .disallowedByRobots(let url):
            return "Crawling disallowed by robots.txt for \(url)"
        case .httpError(let code, let url):
            return "HTTP \(code) fetching \(url)"
        case .responseTooLarge(let maxBytes):
            return "Response exceeded maximum allowed size (\(maxBytes / 1024) KB)."
        case .unsupportedContentType(let ct):
            return "Unsupported content type for extraction: \(ct)"
        case .networkError(let detail):
            return "Network error while fetching webpage: \(detail)"
        }
    }
}

/// Native Swift webpage fetcher & bounded multi-page crawler with SSRF protection,
/// HTML-to-Markdown conversion, JSON-LD Recipe/Product extraction, and macOS PDFKit spec-sheet reading.
public final class WebCrawlerService: Sendable {
    public static let defaultUserAgent = "BakerCalc/1.0 (+https://bakercalc.local; Artisan Baking Assistant)"
    public static let maxHTMLBytes = 2 * 1024 * 1024 // 2 MB
    public static let maxPDFBytes = 5 * 1024 * 1024 // 5 MB

    private let session: URLSession
    private let validateDNS: Bool
    private let politeDelayMs: UInt64

    public init(
        session: URLSession? = nil,
        validateDNS: Bool = true,
        politeDelayMs: UInt64 = 200
    ) {
        self.validateDNS = validateDNS
        self.politeDelayMs = politeDelayMs
        if let session {
            self.session = session
        } else {
            let config = URLSessionConfiguration.ephemeral
            config.timeoutIntervalForRequest = 15
            config.timeoutIntervalForResource = 30
            config.httpAdditionalHeaders = [
                "User-Agent": Self.defaultUserAgent,
                "Accept": "text/html,application/xhtml+xml,application/pdf,application/json,text/plain;q=0.9,*/*;q=0.5",
                "Accept-Language": "en,nl,de,fr,it;q=0.8"
            ]
            self.session = URLSession(configuration: config)
        }
    }

    // MARK: - SSRF & URL Safety Validation

    /// Validates that `rawURL` is a public `http`/`https` URL and does not target loopback, link-local, or private LAN addresses.
    public static func validatePublicURL(_ rawURL: String, resolveDNS: Bool = true) throws -> URL {
        let trimmed = rawURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(),
              (scheme == "http" || scheme == "https"),
              let host = url.host?.lowercased(), !host.isEmpty else {
            throw WebCrawlerError.invalidURL(rawURL)
        }

        if isBlockedHostName(host) {
            throw WebCrawlerError.blockedHost(host)
        }

        // Check literal IPv4 / IPv6 addresses
        let bareHost = host.trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
        if isPrivateOrReservedIPAddress(bareHost) {
            throw WebCrawlerError.blockedHost(host)
        }

        if resolveDNS {
            try verifyResolvedIPsArePublic(host: bareHost)
        }

        return url
    }

    static func isBlockedHostName(_ host: String) -> Bool {
        let h = host.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))
        if h == "localhost" || h.hasSuffix(".localhost") || h.hasSuffix(".local") || h.hasSuffix(".internal") || h.hasSuffix(".home.arpa") {
            return true
        }
        return false
    }

    static func isPrivateOrReservedIPAddress(_ ip: String) -> Bool {
        // IPv4 check
        var v4 = in_addr()
        if inet_pton(AF_INET, ip, &v4) == 1 {
            let addr = UInt32(bigEndian: v4.s_addr)
            let a = (addr >> 24) & 0xFF
            let b = (addr >> 16) & 0xFF
            if a == 0 { return true } // 0.0.0.0/8
            if a == 10 { return true } // 10.0.0.0/8
            if a == 127 { return true } // 127.0.0.0/8 loopback
            if a == 169 && b == 254 { return true } // 169.254.0.0/16 link-local / cloud metadata
            if a == 172 && (16...31).contains(b) { return true } // 172.16.0.0/12
            if a == 192 && b == 168 { return true } // 192.168.0.0/16
            if a == 100 && (64...127).contains(b) { return true } // 100.64.0.0/10 CGNAT
            if a >= 224 { return true } // Multicast / reserved
            return false
        }

        // IPv6 check
        var v6 = in6_addr()
        if inet_pton(AF_INET6, ip, &v6) == 1 {
            let bytes = withUnsafeBytes(of: &v6) { Array($0) }
            guard bytes.count == 16 else { return true }
            let isAllZero = bytes.allSatisfy { $0 == 0 }
            let isLoopback = bytes[0..<15].allSatisfy { $0 == 0 } && bytes[15] == 1
            if isAllZero || isLoopback { return true }
            // Unique local fc00::/7
            if (bytes[0] & 0xFE) == 0xFC { return true }
            // Link-local fe80::/10
            if bytes[0] == 0xFE && (bytes[1] & 0xC0) == 0x80 { return true }
            // IPv4-mapped ::ffff:a.b.c.d
            let isV4Mapped = bytes[0..<10].allSatisfy { $0 == 0 } && bytes[10] == 0xFF && bytes[11] == 0xFF
            if isV4Mapped {
                let mappedIP = "\(bytes[12]).\(bytes[13]).\(bytes[14]).\(bytes[15])"
                return isPrivateOrReservedIPAddress(mappedIP)
            }
            return false
        }

        return false
    }

    private static func verifyResolvedIPsArePublic(host: String) throws {
        var hints = addrinfo()
        hints.ai_socktype = SOCK_STREAM
        hints.ai_family = AF_UNSPEC
        var result: UnsafeMutablePointer<addrinfo>?
        let status = getaddrinfo(host, nil, &hints, &result)
        guard status == 0, let first = result else {
            // If DNS fails here, let URLSession report the actual network error
            return
        }
        defer { freeaddrinfo(first) }

        var ptr: UnsafeMutablePointer<addrinfo>? = first
        while let current = ptr {
            var buffer = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            if getnameinfo(current.pointee.ai_addr, current.pointee.ai_addrlen, &buffer, socklen_t(buffer.count), nil, 0, NI_NUMERICHOST) == 0 {
                let utf8Bytes = buffer.prefix(while: { $0 != 0 }).map { UInt8(bitPattern: $0) }
                let ip = String(decoding: utf8Bytes, as: UTF8.self)
                if isPrivateOrReservedIPAddress(ip) {
                    throw WebCrawlerError.blockedHost(host)
                }
            }
            ptr = current.pointee.ai_next
        }
    }

    // MARK: - Single Page Fetch & Extraction

    public func fetchWebpage(
        url rawURL: String,
        includeLinks: Bool = true,
        maxChars: Int = 12_000
    ) async throws -> CrawledWebPage {
        let targetURL = try Self.validatePublicURL(rawURL, resolveDNS: validateDNS)
        var request = URLRequest(url: targetURL)
        request.httpMethod = "GET"
        request.timeoutInterval = 15
        request.setValue(Self.defaultUserAgent, forHTTPHeaderField: "User-Agent")

        let (data, response): (Data, URLResponse)
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            if (error as? URLError)?.code == .cancelled || error is CancellationError {
                throw CancellationError()
            }
            throw WebCrawlerError.networkError(error.localizedDescription)
        }

        guard let http = response as? HTTPURLResponse else {
            throw WebCrawlerError.networkError("Non-HTTP response received.")
        }

        // Verify post-redirect destination is also a public URL
        let finalURL = http.url ?? targetURL
        _ = try Self.validatePublicURL(finalURL.absoluteString, resolveDNS: validateDNS)

        guard (200...299).contains(http.statusCode) else {
            throw WebCrawlerError.httpError(statusCode: http.statusCode, url: finalURL.absoluteString)
        }

        let contentType = (http.value(forHTTPHeaderField: "Content-Type") ?? "text/html").lowercased()
        let clampedChars = max(1_000, min(24_000, maxChars))

        // Handle PDF spec sheets natively via macOS PDFKit
        if contentType.contains("application/pdf") || finalURL.pathExtension.lowercased() == "pdf" {
            guard data.count <= Self.maxPDFBytes else {
                throw WebCrawlerError.responseTooLarge(maxBytes: Self.maxPDFBytes)
            }
            let pdfText = Self.extractPDFText(from: data)
            let truncated = pdfText.count > clampedChars
            let clipped = truncated ? String(pdfText.prefix(clampedChars)) + "\n…[truncated]" : pdfText
            let title = finalURL.lastPathComponent.isEmpty ? (finalURL.host ?? "PDF Document") : finalURL.lastPathComponent
            return CrawledWebPage(
                url: targetURL.absoluteString,
                finalURL: finalURL.absoluteString,
                statusCode: http.statusCode,
                contentType: "application/pdf",
                title: title,
                metaDescription: nil,
                extractedText: clipped,
                structuredDataJSON: [],
                links: [],
                truncated: truncated
            )
        }

        guard data.count <= Self.maxHTMLBytes else {
            throw WebCrawlerError.responseTooLarge(maxBytes: Self.maxHTMLBytes)
        }

        // Plain text or JSON
        if contentType.contains("text/plain") || contentType.contains("application/json") || contentType.contains("text/markdown") {
            let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) ?? ""
            let truncated = text.count > clampedChars
            let clipped = truncated ? String(text.prefix(clampedChars)) + "\n…[truncated]" : text
            return CrawledWebPage(
                url: targetURL.absoluteString,
                finalURL: finalURL.absoluteString,
                statusCode: http.statusCode,
                contentType: contentType,
                title: finalURL.host ?? finalURL.absoluteString,
                metaDescription: nil,
                extractedText: clipped,
                structuredDataJSON: [],
                links: [],
                truncated: truncated
            )
        }

        guard contentType.contains("text/html") || contentType.contains("application/xhtml") || contentType.contains("xml") else {
            throw WebCrawlerError.unsupportedContentType(contentType)
        }

        let html = String(data: data, encoding: .utf8)
            ?? String(data: data, encoding: .isoLatin1)
            ?? String(decoding: data, as: UTF8.self)

        return Self.parseHTML(
            html,
            originalURL: targetURL.absoluteString,
            finalURL: finalURL,
            statusCode: http.statusCode,
            contentType: contentType,
            includeLinks: includeLinks,
            maxChars: clampedChars
        )
    }

    // MARK: - Bounded Multi-Page Breadth-First Crawl

    public func crawlWebsite(
        startURL rawStartURL: String,
        urlContains: String? = nil,
        maxPages: Int = 5,
        maxDepth: Int = 1,
        sameDomainOnly: Bool = true
    ) async throws -> WebCrawlResult {
        let startURL = try Self.validatePublicURL(rawStartURL, resolveDNS: validateDNS)
        let clampedPages = max(1, min(10, maxPages))
        let clampedDepth = max(0, min(2, maxDepth))
        let filterPattern = urlContains?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let startHost = startURL.host?.lowercased() ?? ""

        // Best-effort robots.txt rules for the starting host
        let disallowedPaths = await fetchRobotsDisallowedPaths(for: startURL)

        var visited = Set<String>()
        var queue: [(url: String, depth: Int)] = [(Self.canonicalizeURLString(startURL), 0)]
        var pages: [CrawledWebPage] = []
        var skipped: [String] = []
        var errors: [String] = []
        let perPageCharBudget = max(2_000, min(8_000, 24_000 / clampedPages))

        while !queue.isEmpty && pages.count < clampedPages {
            try Task.checkCancellation()
            let (current, depth) = queue.removeFirst()
            guard visited.insert(current).inserted else { continue }

            if let parsed = URL(string: current),
               parsed.host?.lowercased() == startHost,
               Self.isPathDisallowed(parsed.path, rules: disallowedPaths) {
                skipped.append("\(current) (robots.txt)")
                continue
            }

            if !pages.isEmpty && politeDelayMs > 0 {
                try? await Task.sleep(nanoseconds: politeDelayMs * 1_000_000)
            }

            do {
                let page = try await fetchWebpage(
                    url: current,
                    includeLinks: depth < clampedDepth,
                    maxChars: perPageCharBudget
                )
                pages.append(page)

                if depth < clampedDepth {
                    for link in page.links {
                        guard let candidateURL = URL(string: link.url) else { continue }
                        if sameDomainOnly && !Self.isSameDomain(candidateURL.host, startHost) {
                            continue
                        }
                        if let pattern = filterPattern, !pattern.isEmpty,
                           !link.url.lowercased().contains(pattern) && !link.text.lowercased().contains(pattern) {
                            continue
                        }
                        let canon = Self.canonicalizeURLString(candidateURL)
                        if !visited.contains(canon) && !queue.contains(where: { $0.url == canon }) {
                            queue.append((canon, depth + 1))
                        }
                    }
                }
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                errors.append("\(current): \(error.localizedDescription)")
            }
        }

        return WebCrawlResult(
            startURL: startURL.absoluteString,
            pages: pages,
            skippedURLs: skipped,
            errors: errors
        )
    }

    // MARK: - Robots.txt Best-Effort Check

    private func fetchRobotsDisallowedPaths(for url: URL) async -> [String] {
        guard let scheme = url.scheme, let host = url.host,
              let robotsURL = URL(string: "\(scheme)://\(host)/robots.txt") else {
            return []
        }
        var req = URLRequest(url: robotsURL)
        req.timeoutInterval = 5
        req.setValue(Self.defaultUserAgent, forHTTPHeaderField: "User-Agent")
        guard let (data, resp) = try? await session.data(for: req),
              let http = resp as? HTTPURLResponse,
              (200...299).contains(http.statusCode),
              let body = String(data: data, encoding: .utf8) else {
            return []
        }
        return Self.parseRobotsTxt(body)
    }

    static func parseRobotsTxt(_ content: String) -> [String] {
        var rules: [String] = []
        var activeForUs = false
        for rawLine in content.components(separatedBy: .newlines) {
            let line = rawLine.components(separatedBy: "#").first?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard !line.isEmpty else { continue }
            let lower = line.lowercased()
            if lower.hasPrefix("user-agent:") {
                let agent = String(line.dropFirst("user-agent:".count)).trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                activeForUs = (agent == "*" || agent.contains("bakercalc"))
            } else if activeForUs && lower.hasPrefix("disallow:") {
                let path = String(line.dropFirst("disallow:".count)).trimmingCharacters(in: .whitespacesAndNewlines)
                if !path.isEmpty {
                    rules.append(path)
                }
            }
        }
        return rules
    }

    static func isPathDisallowed(_ path: String, rules: [String]) -> Bool {
        let normalized = path.isEmpty ? "/" : path
        for rule in rules {
            if rule == "/" { return true }
            if normalized.hasPrefix(rule) { return true }
        }
        return false
    }

    // MARK: - HTML, JSON-LD & PDF Extraction

    public static func parseHTML(
        _ html: String,
        originalURL: String,
        finalURL: URL,
        statusCode: Int = 200,
        contentType: String = "text/html",
        includeLinks: Bool = true,
        maxChars: Int = 12_000
    ) -> CrawledWebPage {
        let title = extractTagInnerText(html, tag: "title")
            .map(decodeHTMLEntities)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .flatMap { $0.isEmpty ? nil : $0 } ?? (finalURL.host ?? originalURL)

        let metaDescription = extractMetaDescription(html)
        let structuredJSONLD = extractJSONLD(from: html)
        let links = includeLinks ? extractLinks(from: html, baseURL: finalURL, limit: 60) : []

        let markdown = convertHTMLToReadableText(html)
        let truncated = markdown.count > maxChars
        let clipped = truncated ? String(markdown.prefix(maxChars)) + "\n…[truncated]" : markdown

        return CrawledWebPage(
            url: originalURL,
            finalURL: finalURL.absoluteString,
            statusCode: statusCode,
            contentType: contentType,
            title: title,
            metaDescription: metaDescription,
            extractedText: clipped,
            structuredDataJSON: structuredJSONLD,
            links: links,
            truncated: truncated
        )
    }

    /// Extracts `<script type="application/ld+json">` blocks (especially Recipe, Product, NutritionInformation).
    public static func extractJSONLD(from html: String) -> [String] {
        guard let regex = try? NSRegularExpression(
            pattern: #"<script[^>]*type\s*=\s*["']application/ld\+json["'][^>]*>([\s\S]*?)</script>"#,
            options: [.caseInsensitive]
        ) else { return [] }

        let ns = html as NSString
        let matches = regex.matches(in: html, range: NSRange(location: 0, length: ns.length))
        var results: [String] = []

        for match in matches {
            guard match.numberOfRanges >= 2 else { continue }
            let raw = ns.substring(with: match.range(at: 1)).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !raw.isEmpty, let data = raw.data(using: .utf8),
                  let obj = try? JSONSerialization.jsonObject(with: data) else { continue }

            // Prioritize baking-relevant schemas (Recipe, Product, ItemList) and keep payload compact
            let compactData = try? JSONSerialization.data(withJSONObject: obj, options: [.sortedKeys])
            guard let compact = compactData.flatMap({ String(data: $0, encoding: .utf8) }) else { continue }
            let lower = compact.lowercased()
            let isRelevant = lower.contains("\"recipe\"") || lower.contains("\"product\"")
                || lower.contains("nutrition") || lower.contains("recipeingredient") || lower.contains("itemlist")
            if isRelevant || results.isEmpty {
                results.append(String(compact.prefix(4_000)))
            }
            if results.count >= 3 { break }
        }
        return results
    }

    public static func extractLinks(from html: String, baseURL: URL, limit: Int = 60) -> [CrawledLink] {
        guard let regex = try? NSRegularExpression(
            pattern: #"<a\b[^>]*href\s*=\s*["']([^"'#]+)["'][^>]*>([\s\S]*?)</a>"#,
            options: [.caseInsensitive]
        ) else { return [] }

        let skipExtensions: Set<String> = [
            "jpg", "jpeg", "png", "gif", "webp", "svg", "ico", "css", "js",
            "woff", "woff2", "ttf", "zip", "gz", "mp4", "mp3", "mov", "avi"
        ]

        let ns = html as NSString
        let matches = regex.matches(in: html, range: NSRange(location: 0, length: ns.length))
        var seen = Set<String>()
        var out: [CrawledLink] = []

        for match in matches {
            guard match.numberOfRanges >= 3 else { continue }
            let rawHref = decodeHTMLEntities(ns.substring(with: match.range(at: 1))).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !rawHref.isEmpty,
                  !rawHref.lowercased().hasPrefix("javascript:"),
                  !rawHref.lowercased().hasPrefix("mailto:"),
                  !rawHref.lowercased().hasPrefix("tel:") else { continue }

            guard let resolved = URL(string: rawHref, relativeTo: baseURL)?.absoluteURL,
                  let scheme = resolved.scheme?.lowercased(),
                  scheme == "http" || scheme == "https" else { continue }

            if skipExtensions.contains(resolved.pathExtension.lowercased()) { continue }
            let canon = canonicalizeURLString(resolved)
            guard seen.insert(canon).inserted else { continue }

            let rawLabel = stripTags(ns.substring(with: match.range(at: 2)))
            let cleanLabel = collapseWhitespace(decodeHTMLEntities(rawLabel))
            out.append(CrawledLink(text: cleanLabel.isEmpty ? resolved.lastPathComponent : String(cleanLabel.prefix(100)), url: canon))
            if out.count >= limit { break }
        }
        return out
    }

    /// Converts HTML into readable Markdown/text preserving headings, lists, and technical spec tables.
    public static func convertHTMLToReadableText(_ html: String) -> String {
        var text = html

        // Strip boilerplate / non-content containers
        let stripContainers = ["script", "style", "noscript", "svg", "iframe", "nav", "footer", "template"]
        for tag in stripContainers {
            text = replacingRegex(text, pattern: "<\(tag)\\b[^>]*>[\\s\\S]*?</\(tag)>", with: "\n")
        }
        // Strip HTML comments
        text = replacingRegex(text, pattern: "<!--[\\s\\S]*?-->", with: "")

        // Preserve headings
        for level in 1...4 {
            let hashes = String(repeating: "#", count: level)
            text = replacingRegex(text, pattern: "<h\(level)\\b[^>]*>", with: "\n\n\(hashes) ")
            text = replacingRegex(text, pattern: "</h\(level)>", with: "\n")
        }

        // Preserve tables as compact Markdown pipe rows (crucial for flour technical spec sheets!)
        text = replacingRegex(text, pattern: "<tr\\b[^>]*>", with: "\n| ")
        text = replacingRegex(text, pattern: "</t[dh]>", with: " | ")
        text = replacingRegex(text, pattern: "<t[dh]\\b[^>]*>", with: "")
        text = replacingRegex(text, pattern: "</tr>", with: "")

        // Preserve list items & paragraphs
        text = replacingRegex(text, pattern: "<li\\b[^>]*>", with: "\n- ")
        text = replacingRegex(text, pattern: "</li>", with: "")
        text = replacingRegex(text, pattern: "<br\\s*/?>", with: "\n")
        text = replacingRegex(text, pattern: "</(p|div|section|article|blockquote|dl|dt|dd|table|ul|ol)>", with: "\n")
        text = replacingRegex(text, pattern: "<dt\\b[^>]*>", with: "\n**")
        text = replacingRegex(text, pattern: "</dt>", with: "**: ")

        // Strip remaining tags
        text = stripTags(text)
        text = decodeHTMLEntities(text)

        // Normalize lines & blank spacing
        let lines = text
            .components(separatedBy: .newlines)
            .map { line -> String in
                let collapsed = line.replacingOccurrences(of: #"[ \t]+"#, with: " ", options: .regularExpression)
                    .trimmingCharacters(in: .whitespaces)
                // Clean empty pipe tails like "| a | b | |"
                if collapsed == "|" || collapsed == "| |" { return "" }
                return collapsed
            }

        var output: [String] = []
        var blankRun = 0
        for line in lines {
            if line.isEmpty {
                blankRun += 1
                if blankRun <= 1 && !output.isEmpty {
                    output.append("")
                }
            } else {
                blankRun = 0
                output.append(line)
            }
        }
        return output.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func extractPDFText(from data: Data) -> String {
        #if canImport(PDFKit)
        guard let doc = PDFDocument(data: data) else {
            return "[PDF document could not be parsed]"
        }
        var pages: [String] = []
        let limit = min(doc.pageCount, 20)
        for i in 0..<limit {
            if let page = doc.page(at: i), let str = page.string?.trimmingCharacters(in: .whitespacesAndNewlines), !str.isEmpty {
                pages.append("--- Page \(i + 1) ---\n\(str)")
            }
        }
        return pages.isEmpty ? "[PDF contained no extractable text]" : pages.joined(separator: "\n\n")
        #else
        return "[PDF extraction unavailable on this platform]"
        #endif
    }

    private static func extractTagInnerText(_ html: String, tag: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: "<\(tag)\\b[^>]*>([\\s\\S]*?)</\(tag)>", options: [.caseInsensitive]) else {
            return nil
        }
        let ns = html as NSString
        guard let match = regex.firstMatch(in: html, range: NSRange(location: 0, length: ns.length)),
              match.numberOfRanges >= 2 else {
            return nil
        }
        return stripTags(ns.substring(with: match.range(at: 1)))
    }

    private static func extractMetaDescription(_ html: String) -> String? {
        guard let regex = try? NSRegularExpression(
            pattern: #"<meta\b[^>]*name\s*=\s*["']description["'][^>]*content\s*=\s*["']([^"']+)["'][^>]*>"#,
            options: [.caseInsensitive]
        ) else { return nil }
        let ns = html as NSString
        guard let match = regex.firstMatch(in: html, range: NSRange(location: 0, length: ns.length)),
              match.numberOfRanges >= 2 else { return nil }
        let val = decodeHTMLEntities(ns.substring(with: match.range(at: 1))).trimmingCharacters(in: .whitespacesAndNewlines)
        return val.isEmpty ? nil : val
    }

    private static func stripTags(_ input: String) -> String {
        replacingRegex(input, pattern: #"<[^>]+>"#, with: " ")
    }

    private static func replacingRegex(_ input: String, pattern: String, with replacement: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
            return input
        }
        let ns = input as NSString
        return regex.stringByReplacingMatches(in: input, range: NSRange(location: 0, length: ns.length), withTemplate: replacement)
    }

    private static func collapseWhitespace(_ input: String) -> String {
        input.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func decodeHTMLEntities(_ input: String) -> String {
        var result = input
        let named: [(String, String)] = [
            ("&nbsp;", " "), ("&amp;", "&"), ("&lt;", "<"), ("&gt;", ">"),
            ("&quot;", "\""), ("&#39;", "'"), ("&apos;", "'"), ("&deg;", "°"),
            ("&ndash;", "–"), ("&mdash;", "—"), ("&euro;", "€"), ("&times;", "×"),
            ("&eacute;", "é"), ("&egrave;", "è"), ("&ecirc;", "ê"), ("&uuml;", "ü"),
            ("&auml;", "ä"), ("&ouml;", "ö"), ("&szlig;", "ß")
        ]
        for (entity, char) in named {
            result = result.replacingOccurrences(of: entity, with: char)
        }
        // Numeric decimal & hex entities
        if let numRegex = try? NSRegularExpression(pattern: #"&#(x?[0-9a-fA-F]+);"#) {
            let ns = result as NSString
            let matches = numRegex.matches(in: result, range: NSRange(location: 0, length: ns.length)).reversed()
            for m in matches {
                let codeStr = ns.substring(with: m.range(at: 1))
                let scalarVal: UInt32?
                if codeStr.lowercased().hasPrefix("x") {
                    scalarVal = UInt32(codeStr.dropFirst(), radix: 16)
                } else {
                    scalarVal = UInt32(codeStr, radix: 10)
                }
                if let val = scalarVal, let scalar = UnicodeScalar(val),
                   let range = Range(m.range, in: result) {
                    result.replaceSubrange(range, with: String(scalar))
                }
            }
        }
        return result
    }

    private static func canonicalizeURLString(_ url: URL) -> String {
        var comps = URLComponents(url: url, resolvingAgainstBaseURL: true)
        comps?.fragment = nil
        return comps?.url?.absoluteString ?? url.absoluteString
    }

    private static func isSameDomain(_ hostA: String?, _ hostB: String) -> Bool {
        guard let a = hostA?.lowercased(), !a.isEmpty else { return false }
        let b = hostB.lowercased()
        if a == b { return true }
        let normA = a.hasPrefix("www.") ? String(a.dropFirst(4)) : a
        let normB = b.hasPrefix("www.") ? String(b.dropFirst(4)) : b
        return normA == normB || normA.hasSuffix(".\(normB)")
    }
}
