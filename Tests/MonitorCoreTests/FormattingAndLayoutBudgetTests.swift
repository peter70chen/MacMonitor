import CoreGraphics
import CoreText
import Foundation
import Testing
@testable import MonitorCore

@Suite("CompactFormat, ByteFormatting, MachTime, and LayoutBudget Tests")
struct FormattingAndLayoutBudgetTests {
    @Test("CompactFormat.rate produces <= 4 characters across boundary values")
    func compactFormatBoundaries() {
        let cases: [(Double, String)] = [
            (0, "0B"),
            (999, "999B"),
            (999.5, "1.0K"),
            (9_949, "9.9K"),
            (9_950, "10K"),
            (999_499, "999K"),
            (9_949_999, "9.9M"),
            (1_000_000_000, "1.0G"),
            (1_000_000_000_000, ">99G")
        ]
        for (input, expected) in cases {
            let out = CompactFormat.rate(input)
            #expect(out == expected)
            #expect(out.count <= 4)
        }
    }

    @Test("ByteFormatting rules and nil handling")
    func byteFormatting() {
        #expect(ByteFormatting.networkRate(nil) == "—")
        #expect(ByteFormatting.networkRate(845_000) == "845 KB/s")
        #expect(ByteFormatting.networkRate(1_230_000) == "1.23 MB/s")
        #expect(ByteFormatting.percent(nil) == "—")
        #expect(ByteFormatting.percent(12.4) == "12%")
    }

    @Test("MachTimebase 125/3 conversion matches M1 Max ticks")
    func machTimebaseConversion() {
        let tb = MachTimebase(numer: 125, denom: 3)
        // 24,000,000 ticks * 125 / 3 = 1,000,000,000 ns = 1.0s
        #expect(tb.ticksToNanoseconds(24_000_000) == 1_000_000_000)
        #expect(abs(tb.ticksToSeconds(24_000_000) - 1.0) < 0.0001)
    }

    private func measureWidth(_ text: String, font: CTFont) -> CGFloat {
        let attrs = [kCTFontAttributeName as String: font] as CFDictionary
        let attrStr = CFAttributedStringCreate(kCFAllocatorDefault, text as CFString, attrs)!
        let line = CTLineCreateWithAttributedString(attrStr)
        return CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
    }

    @Test("Layout budgets fit worst-case strings in compact (296 pt) and expanded (328 pt) modes")
    func layoutBudgets() {
        let compactValueFont = CTFontCreateWithName("SFNS-Semibold" as CFString, 13, nil)
        for sample in ["100%", "64.0G", "1.2T"] {
            #expect(measureWidth(sample, font: compactValueFont) <= 58.0)
        }

        let monoFont = CTFontCreateWithName("Menlo-Regular" as CFString, 10.0, nil)
        // With 0.85 minimumScaleFactor applied to worst-case ↓999M ↑999M
        let rawNetWidth = measureWidth("↓999M ↑999M", font: monoFont)
        #expect(rawNetWidth * 0.85 <= 72.0)

        // Expanded titles fit within 60 pt column
        let titleFont = CTFontCreateWithName("HelveticaNeue-Medium" as CFString, 11.0, nil)
        for title in ["CPU", "GPU", "記憶體", "磁碟", "網路", "Tailscale", "系統"] {
            #expect(measureWidth(title, font: titleFont) <= 60.0)
        }

        // Expanded primary value + title(60) + gap(8) + sparkline(96) <= 304 pt
        let valFont = CTFontCreateWithName("HelveticaNeue-Medium" as CFString, 12.0, nil)
        let memValWidth = measureWidth("64.0 / 64.0 GB", font: valFont)
        #expect(60.0 + memValWidth + 8.0 + 96.0 <= 304.0)

        // Compact top grid sum: 10 + 4*58 + 4*6 + 20 + 10 == 296
        let topSum = 10 + 4 * 58 + 4 * 6 + 20 + 10
        #expect(CGFloat(topSum) == PlacementMath.compactSize.width)
    }
}
