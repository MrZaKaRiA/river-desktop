import SwiftUI

/// The « RIVER ERP » wordmark — the brand has no icon mark. The two words
/// are the Inter Tight outlines the Android app draws (Brand.xcassets,
/// scripts/brand-assets.py), tinted here: RIVER in the ink, ERP muted.
struct Wordmark: View {
    enum Layout { case inline, stacked }

    var layout: Layout = .inline
    /// Cap height of RIVER, in points; scales with Dynamic Type.
    @ScaledMetric(relativeTo: .largeTitle) var height: CGFloat = 30

    var body: some View {
        let river = Image("WordmarkRiver").resizable().scaledToFit().frame(height: height)
        let erp = Image("WordmarkErp").resizable().scaledToFit().foregroundStyle(.secondary)
        Group {
            switch layout {
            case .inline:
                HStack(alignment: .lastTextBaseline, spacing: height * 0.28) {
                    river
                    erp.frame(height: height * 0.56)
                }
            case .stacked:
                VStack(spacing: height * 0.34) {
                    river
                    erp.frame(height: height * 0.56)
                }
            }
        }
        .environment(\.layoutDirection, .leftToRight) // a wordmark never mirrors
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: "RIVER ERP"))
        .accessibilityAddTraits(.isHeader)
    }
}
