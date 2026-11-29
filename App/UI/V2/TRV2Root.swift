#if CAST_TESTVIEW
import SwiftUI
import WebKit

// Appens rot i V2-designen: bakgrund, tre flikar, svävande flikrad och
// bladmenyer.
//
// Ligger bakom CAST_TESTVIEW, alltså bara i V2-målet. Det är den app
// produktägaren installerar och provar. Den stabila appen står kvar på v1
// tills den nya designen är verifierad på telefonen, så att det alltid
// finns en fungerande app att falla tillbaka på.

struct TRV2Root: View {
    @ObservedObject var connection: TVConnection
    @ObservedObject var player: LocalPlayer
    @ObservedObject var handoff: CastHandoff
    @ObservedObject var browser: WebBrowser
    @ObservedObject var cast: CastService
    /// Den tekniska Cast-vyn, kvar som ingång för testmotorn.
    var onOpenCastTools: () -> Void

    /// Raden Knappvibration i Inställningar. Samma nyckel TRHaptics läser,
    /// så den styr all haptik i appen.
    @AppStorage("tr.remote.haptics") private var hapticsOn = true

    @State private var tab: TRV2Tab = .remote
    @State private var sheet: TRV2Sheet?
    @State private var chooseTV = false
    @State private var showPlayer = false
    @State private var showBrowser = false
    @State private var webDataCleared = false

    var body: some View {
        ZStack {
            TRV2.background
                .ignoresSafeArea()

            VStack(spacing: 0) {
                content
                    .frame(maxHeight: .infinity)

                // Spelar nu, bara när appen äger en session.
                if let active = handoff.active, active.media != nil {
                    TRNowPlaying(title: active.media?.title ?? "",
                                 detail: detail(for: active),
                                 paused: active.state == .paused,
                                 onToggle: toggleNowPlaying,
                                 onOpen: { showPlayer = true })
                        .padding(.horizontal, TRV2.Space.margin)
                        .padding(.bottom, 10)
                }

                TRTabBar(selection: $tab)
                    .padding(.horizontal, TRV2.Space.margin)
                    .padding(.bottom, 30)
            }
        }
        .preferredColorScheme(.dark)
        .sheet(item: $sheet) { which in
            sheetContent(which)
                .presentationBackground(.clear)
        }
        .sheet(isPresented: $chooseTV) {
            TRV2ChooseTVSheet(connection: connection) { chooseTV = false }
                .presentationBackground(.clear)
        }
        .sheet(isPresented: $showPlayer) {
            PlayerScreen(player: player,
                         handOff: { handoff.handOffToReceiver() },
                         handOffObstacle: handoff.obstacleToReceiver,
                         close: { showPlayer = false })
        }
        .sheet(isPresented: $showBrowser) {
            BrowserScreen(browser: browser,
                          play: { media in
                              player.play(media)
                              showBrowser = false
                              showPlayer = true
                          },
                          close: { showBrowser = false })
        }
    }

    // MARK: - Flikarna

    @ViewBuilder
    private var content: some View {
        switch tab {
        case .remote:
            TRV2RemoteScreen(connection: connection,
                             onSelectTV: { chooseTV = true },
                             sheet: $sheet)
        case .watch:
            watchTab
        case .settings:
            settingsTab
        }
    }

    /// Titta. Webben, den egna spelaren och överlämningen.
    ///
    /// Facit har tre flikar inom Titta med fönsterpanel, spelarval och
    /// session. Det som finns byggt är webben, spelaren, Spelar nu och
    /// flytten; de tre underflikarna och fönsterpanelen återstår och står
    /// i 14.md.
    private var watchTab: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                TRV2Header(title: TRV2Tab.watch.screenTitle)

                if player.media == nil, browser.tabs.isEmpty {
                    TRV2Rabbit(width: 150, tilts: false)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                }

                TRListGroup(label: "Webb") {
                    TRRow(symbol: "safari", label: "Öppna webbläsaren",
                          value: browser.tabs.count > 1 ? "\(browser.tabs.count) flikar" : nil) {
                        browser.prepare()
                        showBrowser = true
                    }
                }

                TRListGroup(label: "Spelare") {
                    TRRow(symbol: "play.rectangle",
                          label: player.media == nil ? "Inget valt" : "Öppna spelaren",
                          value: player.media?.title) {
                        if player.media != nil { showPlayer = true }
                    }
                }

                TRListGroup(label: "Flytta") {
                    TRRow(symbol: "tv.badge.wifi", label: "Fortsätt på TV:n") {
                        handoff.handOffToReceiver()
                    }
                    TRRow(symbol: "iphone", label: "Ta tillbaka till telefonen") {
                        handoff.handOffToPhone()
                    }
                }

                if let obstacle = handoff.obstacleToReceiver {
                    TRBanner(status: .waiting, title: "Går inte att flytta nu",
                             text: obstacle)
                }

                TRBanner(status: cast.canLoadMedia ? .ok : .off,
                         title: "Cast",
                         text: cast.canLoadMedia
                            ? "Mottagaren är redo. Flytt och session går att använda."
                            : "Ingen mottagare är redo. Anslut i Cast-verktygen.",
                         secondary: ("Cast-verktyg", onOpenCastTools))
            }
            .padding(.horizontal, TRV2.Space.margin)
            .padding(.bottom, 20)
        }
    }

    /// Inställningar. Raderna som facit anger och som finns byggda; resten
    /// står i 14.md.
    private var settingsTab: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                TRV2Header(title: TRV2Tab.settings.screenTitle)

                TRListGroup(label: "TV och anslutning") {
                    TRRow(symbol: "tv", label: "Välj TV",
                          value: connection.tvName.isEmpty ? nil : connection.tvName) {
                        chooseTV = true
                    }
                    TRRow(symbol: "antenna.radiowaves.left.and.right",
                          label: "Status", value: connection.status)
                }

                TRListGroup(label: "Känsel") {
                    TRRow(symbol: "iphone.radiowaves.left.and.right",
                          label: "Knappvibration") {
                        TRToggle(isOn: $hapticsOn)
                    }
                }

                Text("Vibrationen ligger på tangentens nedtryck, på "
                    + "hållrepetitionen, på flikbyten och på val i listor.")
                    .font(TRV2.Font.caption)
                    .foregroundStyle(TRV2.Color.textTertiary)
                    .padding(.horizontal, 4)

                TRListGroup(label: "Webb") {
                    TRRow(symbol: "trash", label: "Rensa webbdata",
                          value: webDataCleared ? "Rensat" : nil) {
                        clearWebData()
                    }
                }

                TRListGroup(label: "Appen") {
                    TRRow(symbol: "questionmark.circle", label: "Hjälp") {
                        sheet = .help
                    }
                    TRRow(symbol: "doc.text", label: "Anslutningslogg",
                          value: logCount) {
                        sheet = .log
                    }
                    TRRow(symbol: "app.badge", label: "Version",
                          value: AppVersion.marketing)
                    TRRow(symbol: "wrench.and.screwdriver", label: "Cast-verktyg",
                          action: onOpenCastTools)
                }

                Text("Temaväljaren är borta: V2 är bara mörkt tema, enligt facit.")
                    .font(TRV2.Font.caption)
                    .foregroundStyle(TRV2.Color.textTertiary)
                    .padding(.horizontal, 4)
            }
            .padding(.horizontal, TRV2.Space.margin)
            .padding(.bottom, 20)
        }
    }

    // MARK: - Bladmenyer

    @ViewBuilder
    private func sheetContent(_ which: TRV2Sheet) -> some View {
        switch which {
        case .numbers:
            TRV2NumberSheet(connection: connection) { sheet = nil }
        case .keyboard:
            TRV2KeyboardSheet(connection: connection) { sheet = nil }
        case .voice:
            TRV2VoiceSheet(connection: connection) { sheet = nil }
        case .more:
            TRV2MoreSheet(connection: connection, includeMedia: true) { sheet = nil }
        case .help:
            TRV2HelpSheet { sheet = nil }
        case .log:
            TRV2LogSheet { sheet = nil }
        }
    }

    // MARK: - Spelar nu

    private func detail(for now: NowPlaying) -> String {
        let where_ = now.location == .receiver
            ? (connection.tvName.isEmpty ? "TV:n" : connection.tvName)
            : "telefonen"
        return now.location == .receiver
            ? "Spelar på \(where_) · Cast"
            : "Spelar på \(where_)"
    }

    private var logCount: String {
        let n = ConnectionLog.shared.entries.count
        return n == 1 ? "1 rad" : "\(n) rader"
    }

    /// Rensar WKWebView:s data. Inget går förlorat utom cookies och cache.
    private func clearWebData() {
        let types = WKWebsiteDataStore.allWebsiteDataTypes()
        WKWebsiteDataStore.default().removeData(ofTypes: types,
                                                modifiedSince: .distantPast) {
            webDataCleared = true
        }
    }

    private func toggleNowPlaying() {
        guard let active = handoff.active else { return }
        if active.location == .receiver {
            active.state == .paused ? cast.play() : cast.pause()
        } else {
            active.state == .paused ? player.resume() : player.pause()
        }
    }
}

#endif
