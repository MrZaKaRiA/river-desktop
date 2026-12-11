import SwiftUI

/// First launch: which RIVER? No server is built into the app. The address
/// is checked (its /ready answers as RIVER) and kept; sign-in then happens on
/// that server's own login page (user, password, 2FA when the account uses it).
///
/// Compact width (iPhone, the Duo's outer screen): the wordmark above the
/// form. Regular width (iPad, the Duo's inner screen, landscape): side by side.
struct ConnectView: View {
    var onConnected: (String) -> Void

    @Environment(\.horizontalSizeClass) private var hSize
    @AppStorage("river.shell.last-server") private var address = ""
    @State private var checking = false
    @State private var error: LocalizedStringResource?
    @FocusState private var focused: Bool

    var body: some View {
        ZStack {
            Color("ShellBackground").ignoresSafeArea()
            ScrollView {
                let layout = hSize == .regular
                    ? AnyLayout(HStackLayout(alignment: .center, spacing: 56))
                    : AnyLayout(VStackLayout(alignment: .leading, spacing: 28))
                layout {
                    header
                    form.frame(maxWidth: 440)
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 32)
                .frame(maxWidth: hSize == .regular ? 900 : 520)
                .frame(maxWidth: .infinity)
                .containerRelativeFrame(.vertical, alignment: .center) { h, _ in h }
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollDismissesKeyboard(.interactively)
        }
        .onAppear { if address.isEmpty { focused = true } }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 14) {
            Wordmark(layout: .inline, height: hSize == .regular ? 40 : 30)
            Text("Your RIVER workspace")
                .font(.title2.weight(.semibold))
                .foregroundStyle(Color("Ink"))
            Text("Enter your RIVER address. You will then sign in with your username, your password and, if your account uses it, two-step verification.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: hSize == .regular ? 380 : .infinity, alignment: .leading)
    }

    private var form: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Server address")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.secondary)
                TextField(text: $address, prompt: Text(verbatim: "erp.your-company.com")) {
                    Text("Server address")
                }
                .textContentType(.URL)
                .keyboardType(.URL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.go)
                .focused($focused)
                .disabled(checking)
                .onSubmit(connect)
                .font(.body)
                .padding(.horizontal, 16)
                .frame(minHeight: 52)
                .background(Color("Surface"), in: .rect(cornerRadius: 16, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(error == nil ? Color.primary.opacity(0.12) : Color("Danger"), lineWidth: 1)
                }
                .environment(\.layoutDirection, .leftToRight) // an address reads left to right
            }

            if let error {
                Label { Text(error) } icon: { Image(systemName: "exclamationmark.circle.fill") }
                    .font(.footnote)
                    .foregroundStyle(Color("Danger"))
                    .transition(.opacity)
                    .accessibilityAddTraits(.isStaticText)
            }

            Button(action: connect) {
                HStack(spacing: 10) {
                    if checking { ProgressView().tint(.primary) }
                    Text(checking ? "Checking…" : "Continue").font(.headline)
                }
                .frame(maxWidth: .infinity, minHeight: 30)
            }
            .buttonStyle(.glassProminent)
            .controlSize(.large)
            .disabled(checking || address.trimmingCharacters(in: .whitespaces).isEmpty)
            .padding(.top, 6)

            Text("To change the address later: “Change server” under the sign-in, or touch and hold the RIVER ERP icon.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 8)
        }
        .animation(.snappy, value: error == nil)
    }

    private func connect() {
        guard !checking else { return }
        let typed = address.trimmingCharacters(in: .whitespacesAndNewlines)
        // normalise() refuses http:// (Debug builds take it for this Mac only).
        guard let origin = RiverServer.normalise(typed) else {
            error = "Enter an address such as erp.your-company.com (https only)."
            return
        }
        error = nil
        checking = true
        focused = false
        Task {
            let ok = await RiverServer.looksLikeRiver(origin)
            checking = false
            if ok {
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                onConnected(origin)
            } else {
                UINotificationFeedbackGenerator().notificationOccurred(.error)
                error = "No RIVER server answers at this address. Check it and your connection."
                focused = true
            }
        }
    }
}

/// The saved server does not answer.
struct UnreachableView: View {
    var host: String
    var onRetry: () -> Void
    var onChangeServer: () -> Void

    var body: some View {
        ZStack {
            Color("ShellBackground").ignoresSafeArea()
            ContentUnavailableView {
                Label("Server unreachable", systemImage: "wifi.exclamationmark")
            } description: {
                Text("\(host) is not answering. Check your internet connection, then try again.")
            } actions: {
                VStack(spacing: 12) {
                    Button(action: onRetry) {
                        Text("Try again").font(.headline).frame(maxWidth: 280, minHeight: 30)
                    }
                    .buttonStyle(.glassProminent)
                    .controlSize(.large)
                    Button(action: onChangeServer) {
                        Text("Change address").frame(maxWidth: 280, minHeight: 30)
                    }
                    .buttonStyle(.glass)
                    .controlSize(.large)
                }
            }
        }
    }
}

/// While the page loads: the wordmark on the shell's background (the same
/// screen as the launch screen, so the hand-over does not flash).
struct LaunchCover: View {
    var body: some View {
        ZStack {
            Color("ShellBackground").ignoresSafeArea()
            Wordmark(layout: .stacked, height: 44)
        }
        .accessibilityElement(children: .combine)
    }
}
