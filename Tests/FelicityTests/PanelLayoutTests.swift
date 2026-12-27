import AppKit
import SwiftUI
import Testing
@testable import Felicity

@Suite(.serialized) @MainActor
struct PanelLayoutTests {
    @Test func readingsWrapOnlyWhenThePairDoesNotFit() {
        func height(_ title: String, _ amount: String, width: CGFloat) -> CGFloat {
            let row = PanelValue(title: title, value: amount, tone: .white)
                .frame(width: width)
            return NSHostingView(rootView: row).fittingSize.height
        }

        for (label, value) in [("Daily maintenance costs", "₣ 1,234,567.89"),
                               ("每日电力与供水维护费用", "₣ 1,234,567.89")] {
            let short = height("A", "1", width: 165)
            let wide = height(label, value, width: 330)
            let narrow = height(label, value, width: 165)
            #expect(short > 0)
            #expect(wide < short * 1.5)
            #expect(narrow >= short * 2)
            #expect(height(label, value + " / " + value, width: 165) > narrow)
        }
    }

    @Test(arguments: [false, true])
    func scrollingPanelUsesOnlyTheSpaceBetweenFixedControls(floating: Bool) async throws {
        final class Measurement {
            var height: CGFloat?
        }
        let measurement = Measurement()
        func panel(_ bodyHeight: CGFloat, window: CGFloat) -> some View {
            VStack(spacing: 10) {
                Color.clear.frame(height: 52)
                PanelScroll(tint: .white, floating: floating) {
                    Color.clear.frame(height: bodyHeight)
                }
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: {
                    measurement.height = $0
                }
                Color.clear.frame(height: 74)
            }.padding(.vertical, 13).frame(width: 318, height: window, alignment: .top)
        }

        let host = NSHostingView(rootView: panel(120, window: 700))
        // Change the contents, resize the window, then collapse and reopen
        // the same inspector. The fixed bars and margins take 172 points.
        let cases: [(CGFloat, CGFloat, CGFloat)] = [
            (120, 700, 120), (780, 700, 528), (780, 955, 780),
            (780, 700, 528), (0, 700, 0), (84, 700, 84)
        ]
        for (content, window, expected) in cases {
            host.frame = CGRect(x: 0, y: 0, width: 318, height: window)
            host.rootView = panel(content, window: window)
            for _ in 0..<20 where measurement.height != expected {
                host.layoutSubtreeIfNeeded()
                try await Task.sleep(for: .milliseconds(5))
            }
            #expect(measurement.height == expected)
        }
    }
}
