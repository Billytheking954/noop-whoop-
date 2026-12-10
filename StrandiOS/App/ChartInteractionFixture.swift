#if os(iOS) && DEBUG
import SwiftUI
import StrandDesign

/// Synthetic, debug-only chart scene for actual XCUITest touch delivery. No stored health data
/// or production navigation is replaced; the launch argument is not compiled into Release.
struct ChartInteractionFixture: View {
    @State private var tab = 0
    private let points = (0..<7).map { index in
        TrendPoint(date: Date(timeIntervalSince1970: 1_700_000_000 + Double(index) * 86_400),
                   value: Double(40 + index * 8))
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                Text(verbatim: "tab-\(tab)")
                    .frame(maxWidth: .infinity, minHeight: 72)
                    .accessibilityIdentifier("fixture-tab")
                if ProcessInfo.processInfo.arguments.contains("--chart-overview-fixture") {
                    OverviewHRChart(points: points, valueRange: 40...100, height: 240,
                                    touchScrub: true,
                                    valueFormat: { "\(Int($0.rounded())) bpm" })
                        .accessibilityIdentifier("fixture-trend")
                } else {
                    TrendChart(points: points, height: 240,
                               valueFormat: { "\(Int($0.rounded())) bpm" },
                               accessibilityLabel: "fixture-trend")
                        .accessibilityIdentifier("fixture-trend")
                }
                Text(verbatim: "Scroll probe")
                    .frame(maxWidth: .infinity, minHeight: 60)
                    .padding(.top, 120)
                    .accessibilityIdentifier("fixture-scroll-probe")
                Color.clear.frame(height: 700)
            }
        }
        .background(RootTabSwipeBridge(tab: tab, atRoot: true) { forward in
            tab = RootTabView.rootTabSwipeDestination(from: tab, forward: forward)
        })
    }
}
#endif
