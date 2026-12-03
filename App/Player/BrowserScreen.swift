import SwiftUI
import WebKit

/// Webbläsaren med flikar. Etapp 11.
///
/// Adressfält, bakåt, framåt, flikar, och en väg vidare: pekar adressen på
/// något spelbart dyker en knapp upp som spelar det i appen, varifrån det går
/// att lämna över till TV:n.
///
/// Innehållet är webbsidan; det som läggs till runt den är så lite som
/// möjligt, i appens befintliga tokens. Ingen ny designspråk hittas på.
struct BrowserScreen: View {
    @ObservedObject var browser: WebBrowser
    @Environment(\.colorScheme) private var scheme

    /// Spelar mediet i appen. Satt av den som visar vyn.
    var play: (PlayerMedia) -> Void
    var close: () -> Void

    @State private var field: String = ""

    private var colors: TR.Colors { TR.Colors.of(scheme) }

    var body: some View {
        VStack(spacing: 0) {
            bar
            tabStrip
            Divider().overlay(colors.line)
            if let tab = browser.current {
                WebSurface(webView: tab.webView)
                    .overlay(alignment: .bottom) { mediaBanner(tab) }
            } else {
                Spacer()
            }
        }
        .background(colors.background)
        .onAppear {
            // Forsta fliken, och darmed forsta WKWebView, skapas har i
            // stallet for vid appstart.
            browser.prepare()
            field = browser.current?.address ?? ""
        }
        .onChange(of: browser.selected) { _ in
            field = browser.current?.address ?? ""
        }
    }

    // MARK: - Adressfält

    private var bar: some View {
        HStack(spacing: 10) {
            Button { browser.current?.goBack() } label: {
                Image(systemName: "chevron.left")
            }
            .disabled(!(browser.current?.canGoBack ?? false))

            Button { browser.current?.goForward() } label: {
                Image(systemName: "chevron.right")
            }
            .disabled(!(browser.current?.canGoForward ?? false))

            TextField("Adress eller sökning", text: $field)
                .textFieldStyle(.roundedBorder)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .keyboardType(.URL)
                .submitLabel(.go)
                .onSubmit { browser.current?.go(to: field) }

            if browser.current?.loading == true {
                Button { browser.current?.stopLoading() } label: {
                    Image(systemName: "xmark")
                }
            } else {
                Button { browser.current?.reload() } label: {
                    Image(systemName: "arrow.clockwise")
                }
            }

            Button("Stäng", action: close)
                .font(TR.Font.caption)
                .foregroundStyle(colors.accent)
        }
        .font(TR.Font.button)
        .foregroundStyle(colors.textPrimary)
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    // MARK: - Flikar

    private var tabStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(browser.tabs) { tab in
                    HStack(spacing: 6) {
                        Text(tab.title)
                            .lineLimit(1)
                            .frame(maxWidth: 130, alignment: .leading)
                        Button {
                            browser.close(tab)
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 10, weight: .bold))
                        }
                    }
                    .font(TR.Font.caption)
                    .foregroundStyle(tab.id == browser.current?.id
                                     ? colors.textPrimary : colors.textSecondary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(tab.id == browser.current?.id ? colors.panel : Color.clear,
                                in: Capsule())
                    .onTapGesture { browser.select(tab) }
                }
                if browser.canAddTab {
                    Button {
                        browser.addTab()
                        field = ""
                    } label: {
                        Image(systemName: "plus")
                            .font(TR.Font.caption)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                    }
                    .foregroundStyle(colors.accent)
                }
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 8)
        }
    }

    // MARK: - Vägen vidare

    /// Dyker upp när adressen pekar på något spelbart.
    @ViewBuilder
    private func mediaBanner(_ tab: BrowserTab) -> some View {
        if let media = tab.media {
            VStack(alignment: .leading, spacing: 8) {
                Text(media.title)
                    .font(TR.Font.caption)
                    .foregroundStyle(colors.textSecondary)
                    .lineLimit(1)
                Button {
                    play(media)
                } label: {
                    Text("Spela i appen")
                        .font(TR.Font.button)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                }
                .buttonStyle(.borderedProminent)
            }
            .padding(14)
            .background(colors.panel)
            .overlay(alignment: .top) { Divider().overlay(colors.line) }
        } else if let failure = tab.failure {
            Text(failure)
                .font(TR.Font.caption)
                .foregroundStyle(colors.accent)
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(colors.panel)
        }
    }
}

/// Webbsidan, inlindad för SwiftUI. Vyn ägs av fliken, så den överlever att
/// man byter flik och tillbaka.
private struct WebSurface: UIViewRepresentable {
    let webView: WKWebView

    func makeUIView(context: Context) -> WKWebView { webView }
    func updateUIView(_ view: WKWebView, context: Context) {}
}
