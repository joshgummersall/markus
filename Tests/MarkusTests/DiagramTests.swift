import Testing
import WebKit
@testable import MarkusCore

@MainActor @Suite(.serialized) struct DiagramTests {
    private let flow = "```mermaid\nflowchart LR\n  A[Start] --> B[End]\n```\n\n"

    private func waitForDiagrams(_ count: Int, on page: PageHarness) async throws {
        for _ in 0..<200 where try await page.run("return document.querySelectorAll('.markus-diagram').length") as? Int != count {
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(try await page.run("return document.querySelectorAll('.markus-diagram').length") as? Int == count)
    }

    /// The SVG in the first diagram.
    private func drawing(on page: PageHarness) async throws -> String {
        try await page.run("return decodeURIComponent(document.querySelector('.markus-diagram > img')?.src ?? '')") as? String ?? ""
    }

    @Test func loadsMermaidOnlyForADiagramNearTheScreen() async throws {
        let page = try await PageHarness(styled: true)
        try await page.render("# Text\n\n```swift\nlet a = 1\n```\n\nThe word mermaid.\n\n" + String(repeating: "Text.\n\n", count: 200) + flow)
        for _ in 0..<100 where try await !page.content().contains("hljs-keyword") {
            try await Task.sleep(for: .milliseconds(10))
        }
        try await Task.sleep(for: .milliseconds(200))
        #expect(page.mermaid.requests == 0)

        try await page.run("window.scrollTo(0, document.documentElement.scrollHeight)")
        try await waitForDiagrams(1, on: page)
        #expect(page.mermaid.requests == 1)
        // The next diagrams use the same worker.
        try await page.render(flow + flow, isNew: true)
        try await waitForDiagrams(2, on: page)
        #expect(page.mermaid.requests == 1)
    }

    @Test func drawsADiagramAndCopiesItsSource() async throws {
        let page = try await PageHarness(styled: true)
        try await page.render(flow)
        try await waitForDiagrams(1, on: page)
        let shown = try await page.run("""
            const image = document.querySelector(".markus-diagram > img");
            const { width, height } = image.getBoundingClientRect();
            return image.naturalWidth > 0 && width > 100 && height > 20
              && document.querySelector("pre").getClientRects().length === 0;
            """) as? Bool
        #expect(shown == true)
        #expect(try await drawing(on: page).contains(">Start<"))
        try await page.run("document.querySelector('button.markus-copy').click()")
        try await Task.sleep(for: .milliseconds(100))
        let copied = page.messages.last { $0["type"] as? String == "copy" }?["text"] as? String
        #expect(copied == "flowchart LR\n  A[Start] --> B[End]\n")
        // Find would otherwise stop at a match that nobody can see.
        #expect(try await page.run("return markus.find('Start', 0)") as? [String: Int] == ["number": 0, "total": 0])
    }

    @Test func keepsTheSourceOfADiagramWithAnError() async throws {
        let page = try await PageHarness(styled: true)
        try await page.render("```mermaid\nflowchart LR\n  A --\n```\n\n" + flow)
        try await waitForDiagrams(1, on: page)
        #expect(try await page.run("return document.querySelector('pre').getClientRects().length") as? Int == 1)
        #expect(try await page.run("return document.querySelector('pre').innerText.trim()") as? String == "flowchart LR\n  A --")
    }

    @Test func redrawsAfterAnEditWithoutShowingTheSource() async throws {
        let page = try await PageHarness(styled: true)
        try await page.render("Text\n\n" + flow)
        try await waitForDiagrams(1, on: page)
        try await page.render("Text\n\n" + flow.replacing("End", with: "Finish"))
        #expect(try await page.run("return document.querySelectorAll('.markus-diagram').length") as? Int == 1)
        for _ in 0..<100 where try await !drawing(on: page).contains("Finish") {
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(try await drawing(on: page).contains("Finish"))
        #expect(try await page.run("return document.querySelectorAll('article img').length") as? Int == 1)

        try await page.render("Text\n\n" + flow.replacing("-->", with: "--"))
        try await waitForDiagrams(0, on: page)
        #expect(try await page.run("return document.querySelectorAll('article img').length") as? Int == 0)
    }

    @Test func aDiagramIsOnlyAnImage() async throws {
        let page = try await PageHarness(styled: true)
        try await page.render("""
            ```mermaid
            %%{init: {"securityLevel": "loose", "theme": "dark", "themeCSS": "* { fill: red }"}}%%
            flowchart LR
              A["<img src=x onerror=alert(1)>"] --> B["<script>alert(1)</script>"]
              click A "javascript:alert(1)"
              click B call alert(1)
            ```
            """)
        try await waitForDiagrams(1, on: page)
        let parts = try await page.run("return [...document.querySelector('.markus-diagram').children].map((e) => e.localName)") as? [String]
        #expect(parts == ["img", "pre", "button"])
        #expect(try await page.run("return document.querySelector('.markus-diagram > img').src.startsWith('data:image/svg+xml,')") as? Bool == true)
        let svg = try await drawing(on: page)
        for text in ["<script", "<img", "javascript:", "fill: red"] { #expect(!svg.contains(text), "\(text) survived") }
    }

    @Test func textOnAnAuthorsColorIsBlackOrWhite() async throws {
        let page = try await PageHarness(styled: true)
        try await page.render("```mermaid\nflowchart LR\n  A[light] --> B[own]\n  style A fill:#f9f\n  style B fill:#234,color:#eee\n```")
        try await waitForDiagrams(1, on: page)
        let svg = try await drawing(on: page)
        let light = try #require(svg.firstMatch(of: /<text[^>]*>light</)).output
        let own = try #require(svg.firstMatch(of: /<text[^>]*>own</)).output
        #expect(light.contains("color(from color(from #f9f"))
        #expect(own.contains("fill=\"#eee\""))
    }

    @Test func printsEveryDiagramInLightColors() async throws {
        let page = try await PageHarness(styled: true)
        page.webView.appearance = NSAppearance(named: .darkAqua)
        try await page.render(String(repeating: flow + String(repeating: "Text.\n\n", count: 60), count: 5))
        try await page.run("await markus.finishBlocks()")
        // A second print must not add more copies.
        try await page.run("await markus.finishBlocks()")
        let copies = try await page.run("""
            return [...document.querySelectorAll(".markus-diagram > .markus-print")]
              .filter((image) => image.naturalWidth > 0 && !image.src.includes("prefers-color-scheme")).length;
            """) as? Int
        #expect(copies == 5)
        #expect(try await page.run("return document.querySelector('.markus-print').getClientRects().length") as? Int == 0)
    }

    @Test func keepsThePlaceWhenADiagramAboveIsDrawn() async throws {
        let page = try await PageHarness(styled: true)
        let tall = "```mermaid\nflowchart TB\n" + (0..<12).map { "  N\($0) --> N\($0 + 1)\n" }.joined() + "```\n\n"
        let text = tall + String(repeating: "Text.\n\n", count: 8) + "# Here\n\n" + String(repeating: "Text.\n\n", count: 60)
        let line = text.components(separatedBy: "\n").firstIndex(of: "# Here")! + 1
        try await page.render(text)
        try await page.run("window.scrollTo(0, 0); markus.scrollToAnchor('here')")
        let top = "return document.querySelector('h1').getBoundingClientRect().top"
        let before = try #require(try await page.run(top) as? Double)
        try await waitForDiagrams(1, on: page)
        let after = try #require(try await page.run(top) as? Double)
        #expect(abs(after - before) < 2)

        // The band behind a line moves with the line.
        try await page.render(text, isNew: true)
        try await page.run("markus.scrollToAnchor('L\(line)')")
        try await waitForDiagrams(1, on: page)
        let gap = try await page.run("""
            return document.querySelector(".markus-line").getBoundingClientRect().top - document.querySelector("h1").getBoundingClientRect().top;
            """) as? Double
        #expect(abs(gap ?? 100) < 2)
    }

    @Test func drawsAgainInANewTheme() async throws {
        let page = try await PageHarness(styled: true)
        try await page.render(flow)
        try await waitForDiagrams(1, on: page)
        try await page.run("markus.setTheme(':root { --bg: #123456; --fg: #ffffff }')")
        for _ in 0..<100 where try await !drawing(on: page).contains("#123456") {
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(try await drawing(on: page).contains("#123456"))
    }

    private let sequence = """
        ```mermaid
        sequenceDiagram
          participant A as Alice
          participant B as Bob
          A->>B: Hello
          Note over A,B: A note
          loop Every minute
            B-->>A: Reply
          end
          alt ok
            A->>B: Yes
          end
        ```


        """

    /// The share of the shown diagram's pixels that are light, from 0 to 1.
    private func lightShare(on page: PageHarness) async throws -> Double {
        let box = try #require(try await page.run("""
            const { left, top, width, height } = document.querySelector(".markus-diagram > img").getBoundingClientRect();
            return [left, top, width, Math.min(height, innerHeight - top)];
            """) as? [Double])
        let configuration = WKSnapshotConfiguration()
        configuration.rect = CGRect(x: box[0], y: box[1], width: box[2], height: box[3])
        let image = try await page.webView.takeSnapshot(configuration: configuration)
        let picture = try #require(image.cgImage(forProposedRect: nil, context: nil, hints: nil))
        var pixels = [UInt8](repeating: 0, count: picture.width * picture.height)
        let context = try #require(CGContext(
            data: &pixels, width: picture.width, height: picture.height, bitsPerComponent: 8, bytesPerRow: picture.width,
            space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue))
        context.draw(picture, in: CGRect(x: 0, y: 0, width: picture.width, height: picture.height))
        return Double(pixels.count { $0 > 178 }) / Double(pixels.count)
    }

    @Test(arguments: [true, false]) func firstPaintHasTheColorsOfThePage(isSequence: Bool) async throws {
        let page = try await PageHarness(styled: true)
        page.webView.appearance = NSAppearance(named: .darkAqua)
        try await page.render(String(repeating: "Text.\n\n", count: 100) + (isSequence ? sequence : flow))
        try await page.run("window.scrollTo(0, document.documentElement.scrollHeight)")
        try await waitForDiagrams(1, on: page)
        try await page.run("document.querySelector('.markus-diagram').scrollIntoView()")
        // On a dark page only the letters and lines are light.
        let dark = try await lightShare(on: page)
        #expect(dark > 0.002 && dark < 0.2, "\(dark) of the diagram is light")

        page.webView.appearance = NSAppearance(named: .aqua)
        for _ in 0..<100 where try await lightShare(on: page) < 0.7 { try await Task.sleep(for: .milliseconds(20)) }
        #expect(try await lightShare(on: page) > 0.7)
    }
}
