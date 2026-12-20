import Foundation
import Testing
@testable import BakerCalcCore

@Suite("Web Crawler & SSRF Safety Tests")
struct WebCrawlerTests {

    @Test("SSRF Validator Blocks Localhost, Private LAN, Loopback, Link-Local, and Non-HTTP Schemes")
    func ssrfValidationBlocksUnsafeTargets() {
        let blocked = [
            "http://localhost/admin",
            "http://127.0.0.1:8080/secret",
            "http://169.254.169.254/latest/meta-data/",
            "http://10.0.0.1/internal",
            "http://172.16.0.5/private",
            "http://192.168.1.1/router",
            "http://[::1]/loopback",
            "http://myserver.local/api",
            "file:///etc/passwd",
            "ftp://example.com/flour.txt"
        ]
        for raw in blocked {
            #expect(throws: WebCrawlerError.self) {
                _ = try WebCrawlerService.validatePublicURL(raw, resolveDNS: false)
            }
        }

        // Valid public URLs pass
        let ok = try? WebCrawlerService.validatePublicURL("https://example.com/flours/t65", resolveDNS: false)
        #expect(ok?.host == "example.com")
    }

    @Test("HTML Parser Extracts Clean Markdown Tables, JSON-LD Recipe/Product Data, and Normalized Links")
    func htmlAndJsonLDExtraction() throws {
        let html = """
        <!doctype html>
        <html>
          <head>
            <title>Molino Test &mdash; Petra 3 Specs</title>
            <meta name="description" content="Stone-milled Type 1 artisan bread flour.">
            <script type="application/ld+json">
            {
              "@context": "https://schema.org",
              "@type": "Product",
              "name": "Petra 3 Tipo 1",
              "brand": "Molino Quaglia",
              "description": "W 300-320, Protein 13.5%"
            }
            </script>
            <style>.nav { display: none; }</style>
          </head>
          <body>
            <nav><a href="/cart">Cart</a></nav>
            <main>
              <h1>Petra 3 Tipo 1</h1>
              <p>Balanced stone-milled wheat flour for 75% hydration sourdough.</p>
              <table>
                <tr><th>Parameter</th><th>Value</th></tr>
                <tr><td>Protein</td><td>13.5%</td></tr>
                <tr><td>Strength W</td><td>310</td></tr>
                <tr><td>Ash</td><td>0.75%</td></tr>
              </table>
              <ul>
                <li><a href="/flours/petra-1">Petra 1</a></li>
                <li><a href="https://example-mill.test/flours/petra-9">Petra 9 Wholemeal</a></li>
                <li><a href="/images/bag.jpg">Bag Image</a></li>
              </ul>
            </main>
            <footer>Copyright 2026</footer>
          </body>
        </html>
        """

        let base = URL(string: "https://example-mill.test/flours/petra-3")!
        let page = WebCrawlerService.parseHTML(html, originalURL: base.absoluteString, finalURL: base)

        #expect(page.title == "Molino Test — Petra 3 Specs")
        #expect(page.metaDescription == "Stone-milled Type 1 artisan bread flour.")
        #expect(page.extractedText.contains("# Petra 3 Tipo 1"))
        #expect(page.extractedText.contains("| Protein | 13.5% |"))
        #expect(page.extractedText.contains("| Strength W | 310 |"))
        #expect(!page.extractedText.contains("Copyright 2026"))
        #expect(!page.extractedText.contains("display: none"))
        #expect(page.structuredDataJSON.count == 1)
        #expect(page.structuredDataJSON[0].contains("Petra 3 Tipo 1"))

        // Links are resolved and skip .jpg assets
        let linkURLs = page.links.map(\.url)
        #expect(linkURLs.contains("https://example-mill.test/flours/petra-1"))
        #expect(linkURLs.contains("https://example-mill.test/flours/petra-9"))
        #expect(!linkURLs.contains(where: { $0.hasSuffix(".jpg") }))
    }

    @Test("Bounded BFS Website Crawl Respects Robots.txt, URL Filter, Domain Bounds, and Page Cap")
    func boundedCrawlWithMockSession() async throws {
        let testHost = "mock-mill-\(UUID().uuidString.prefix(8).lowercased()).example"
        MockCrawlerURLProtocol.register(host: testHost) { request in
            let url = request.url!
            let path = url.path
            let makeResp: (Int, String, String) -> (HTTPURLResponse, Data) = { status, ct, body in
                let resp = HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: ["Content-Type": ct])!
                return (resp, Data(body.utf8))
            }
            switch path {
            case "/robots.txt":
                return makeResp(200, "text/plain", "User-agent: *\nDisallow: /private/\n")
            case "/flours":
                return makeResp(200, "text/html", """
                <html><head><title>Mill Catalog</title></head><body>
                <h1>Our Bread Flours</h1>
                <a href="/flours/t65">French T65</a>
                <a href="/flours/rye">Dark Rye</a>
                <a href="/private/internal">Secret</a>
                <a href="https://other-domain.example/flours/external">External</a>
                </body></html>
                """)
            case "/flours/t65":
                return makeResp(200, "text/html", "<html><head><title>French T65</title></head><body><p>Protein 11.8%, W 240</p></body></html>")
            case "/flours/rye":
                return makeResp(200, "text/html", "<html><head><title>Dark Rye</title></head><body><p>Ash 1.30%</p></body></html>")
            default:
                return makeResp(404, "text/plain", "Not Found")
            }
        }
        defer { MockCrawlerURLProtocol.unregister(host: testHost) }

        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockCrawlerURLProtocol.self]
        let session = URLSession(configuration: config)
        let crawler = WebCrawlerService(session: session, validateDNS: false, politeDelayMs: 0)

        let result = try await crawler.crawlWebsite(
            startURL: "https://\(testHost)/flours",
            urlContains: "flours",
            maxPages: 5,
            maxDepth: 1,
            sameDomainOnly: true
        )

        #expect(result.pages.count == 3)
        let crawledPaths = Set(result.pages.compactMap { URL(string: $0.finalURL)?.path })
        #expect(crawledPaths == ["/flours", "/flours/t65", "/flours/rye"])
        #expect(!crawledPaths.contains("/private/internal"))
    }
}

// MARK: - Thread-Safe Mock URLProtocol for Crawler Tests

private final class MockCrawlerURLProtocol: URLProtocol, @unchecked Sendable {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var handlers: [String: @Sendable (URLRequest) throws -> (HTTPURLResponse, Data)] = [:]

    static func register(host: String, handler: @escaping @Sendable (URLRequest) throws -> (HTTPURLResponse, Data)) {
        lock.lock()
        handlers[host.lowercased()] = handler
        lock.unlock()
    }

    static func unregister(host: String) {
        lock.lock()
        handlers.removeValue(forKey: host.lowercased())
        lock.unlock()
    }

    override class func canInit(with request: URLRequest) -> Bool {
        guard let host = request.url?.host?.lowercased() else { return false }
        lock.lock()
        let exists = handlers[host] != nil
        lock.unlock()
        return exists
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let host = request.url?.host?.lowercased() else {
            client?.urlProtocol(self, didFailWithError: URLError(.badURL))
            return
        }
        Self.lock.lock()
        let handler = Self.handlers[host]
        Self.lock.unlock()

        guard let handler else {
            client?.urlProtocol(self, didFailWithError: URLError(.cannotFindHost))
            return
        }
        do {
            let (resp, data) = try handler(request)
            client?.urlProtocol(self, didReceive: resp, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}
