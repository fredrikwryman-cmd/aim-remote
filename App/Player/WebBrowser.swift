import Combine
import Foundation
import WebKit

// Etapp 11. En webbläsare i appen med flera flikar, och en väg från en sida
// till den lokala spelaren och vidare till TV:n.
//
// Om "multifönster": iOS stöder inte flera fönster för en app på iPhone, så
// systemfönster går inte att leverera här. Det som går, och det som faktiskt
// är användbart, är flera flikar inuti appen. Det är vad det här är, och det
// påstås inte vara något annat.

/// En flik. Varje flik äger sin egen WKWebView, så att historik och
/// uppspelning i en flik inte påverkas av en annan.
///
/// Inte `@MainActor`: klassen är WebKits navigeringsdelegat, och delegatens
/// metoder är inte aktörsisolerade. Allt som publiceras hoppar till
/// huvudkön i stället, vilket är samma mönster som resten av appen använder
/// för återanrop utifrån.
final class BrowserTab: NSObject, ObservableObject, Identifiable, WKNavigationDelegate {
    let id = UUID()

    @Published private(set) var title: String = "Ny flik"
    @Published private(set) var address: String = ""
    @Published private(set) var loading = false
    @Published private(set) var canGoBack = false
    @Published private(set) var canGoForward = false
    @Published private(set) var failure: String?
    /// Mediet på den aktuella adressen, när den pekar på något spelbart.
    @Published private(set) var media: PlayerMedia?

    let webView: WKWebView

    override init() {
        let configuration = WKWebViewConfiguration()
        // Video spelar i sidan och tvingar inte helskärm, så att den går att
        // lämna över medan den syns.
        configuration.allowsInlineMediaPlayback = true
        configuration.mediaTypesRequiringUserActionForPlayback = .all
        webView = WKWebView(frame: .zero, configuration: configuration)
        webView.allowsBackForwardNavigationGestures = true
        super.init()
        webView.navigationDelegate = self
    }

    // MARK: - Navigering

    /// Går till adressen. Text utan protokoll och utan punkt tolkas som en
    /// sökning, så att fältet fungerar som ett vanligt adressfält.
    func go(to text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        guard let url = Self.resolve(trimmed) else {
            publish { $0.failure = "Adressen gick inte att tolka." }
            return
        }
        publish { $0.failure = nil }
        webView.load(URLRequest(url: url))
    }

    func goBack() { webView.goBack() }
    func goForward() { webView.goForward() }
    func reload() { webView.reload() }
    func stopLoading() { webView.stopLoading() }

    /// Adressen som text till en URL. Ett ord utan punkt blir en sökning.
    static func resolve(_ text: String) -> URL? {
        let lower = text.lowercased()
        if lower.hasPrefix("http://") || lower.hasPrefix("https://") {
            return URL(string: text)
        }
        if text.contains(" ") || !text.contains(".") {
            var components = URLComponents(string: "https://duckduckgo.com/")
            components?.queryItems = [URLQueryItem(name: "q", value: text)]
            return components?.url
        }
        return URL(string: "https://" + text)
    }

    /// Mediet på en adress, när filändelsen säger att den är spelbar.
    ///
    /// Ingen magi och inget påstående om att hitta video inbäddad i en sida:
    /// den som vill spela något öppnar mediets egen adress. Det här känner
    /// igen filändelsen och ingenting annat.
    static func media(at url: URL, title: String) -> PlayerMedia? {
        let known: [String: (type: String, live: Bool)] = [
            "mp4": ("video/mp4", false),
            "m4v": ("video/mp4", false),
            "mov": ("video/quicktime", false),
            "m3u8": ("application/x-mpegURL", false),
            "webm": ("video/webm", false),
            "mp3": ("audio/mpeg", false),
            "m4a": ("audio/mp4", false)
        ]
        guard let found = known[url.pathExtension.lowercased()] else { return nil }
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return PlayerMedia(id: url.absoluteString,
                           title: trimmed.isEmpty ? url.lastPathComponent : trimmed,
                           url: url,
                           contentType: found.type,
                           isLive: found.live)
    }

    // MARK: - WKNavigationDelegate

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        snapshot(webView, loading: true, failure: nil)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        snapshot(webView, loading: false, failure: nil)
        // Senaste sidor i Titta. Sparas bara pa telefonen.
        let url = webView.url?.absoluteString ?? ""
        let name = webView.title ?? ""
        Task { @MainActor in
            TRV2WatchHistory.shared.record(url: url, title: name)
        }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        snapshot(webView, loading: false, failure: error.localizedDescription)
    }

    func webView(_ webView: WKWebView,
                 didFailProvisionalNavigation navigation: WKNavigation!,
                 withError error: Error) {
        snapshot(webView, loading: false, failure: error.localizedDescription)
    }

    /// Läser av vyn och publicerar. Anropas från delegatens metoder, som
    /// WebKit kör på huvudtråden; `publish` hoppar dit ändå om det skulle
    /// ändras.
    private func snapshot(_ view: WKWebView, loading: Bool, failure: String?) {
        let name = view.title ?? ""
        let url = view.url
        let text = url?.absoluteString ?? ""
        let back = view.canGoBack
        let forward = view.canGoForward
        let host = url?.host ?? "Ny flik"
        let found = url.flatMap { Self.media(at: $0, title: name) }
        publish {
            $0.title = name.isEmpty ? host : name
            $0.address = text
            $0.loading = loading
            $0.canGoBack = back
            $0.canGoForward = forward
            $0.media = found
            if let failure { $0.failure = failure }
        }
    }

    private func publish(_ change: @escaping (BrowserTab) -> Void) {
        if Thread.isMainThread {
            change(self)
        } else {
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                change(self)
            }
        }
    }
}

/// Flikarna. Flera fönster går inte på iPhone; flera flikar gör det.
@MainActor
final class WebBrowser: ObservableObject {
    @Published private(set) var tabs: [BrowserTab] = []
    @Published var selected: UUID?

    static let tabLimit = 6

    /// Ingen flik skapas förrän webbläsaren öppnas. En WKWebView drar upp
    /// en egen innehållsprocess, och build 25 gjorde det vid appstart åt en
    /// webbläsare som ingen ännu hade öppnat.
    init() {}

    /// Öppnar webbläsaren och skapar den första fliken om den saknas.
    func prepare() {
        guard tabs.isEmpty else { return }
        addTab()
    }

    var current: BrowserTab? {
        guard let selected else { return tabs.first }
        return tabs.first { $0.id == selected } ?? tabs.first
    }

    var canAddTab: Bool { tabs.count < Self.tabLimit }

    @discardableResult
    func addTab() -> BrowserTab? {
        guard canAddTab else { return nil }
        let tab = BrowserTab()
        tabs.append(tab)
        selected = tab.id
        return tab
    }

    func close(_ tab: BrowserTab) {
        tabs.removeAll { $0.id == tab.id }
        if tabs.isEmpty {
            addTab()
        } else if selected == tab.id {
            selected = tabs.last?.id
        }
    }

    func select(_ tab: BrowserTab) {
        selected = tab.id
    }
}
