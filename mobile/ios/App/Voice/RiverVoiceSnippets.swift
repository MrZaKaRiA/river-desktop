import AppIntents
import SwiftUI

/// The small card Siri shows above the answer — a BONUS, never the answer.
///
/// TYPECHECKED, NOT YET BUILT FOR iOS: checked 2026-11-19 against Apple's
/// 27.2 SDK (App Intents, Swift 5 and 6) by scripts/ios-typecheck.sh.
/// The first Xcode build on a device is still the first real run.
///
/// A snippet only exists for the case this feature is not designed for:
/// the phone in a hand, at a desk, where reading is quicker than
/// listening. While driving there is nothing to look at and the dialog is
/// the whole product, so this view is allowed to add NOTHING the spoken
/// sentence does not already contain. If it ever needs to say more than
/// the dialog, the dialog is the thing that is wrong.
///
/// It shows the server's sentence verbatim for the same reason: one
/// wording, written once, in the reader's own language.
@available(iOS 16.0, *)
struct RiverSentenceSnippet: View {

    let sentence: String

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "text.bubble")
                .font(.title3)
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)

            Text(sentence)
                .font(.headline)
                .fontWeight(.regular)
                // A spoken sentence is short by contract (the server caps
                // it), but a long one must wrap rather than be cut: a
                // truncated number is worse than no number.
                .fixedSize(horizontal: false, vertical: true)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(16)
    }
}
