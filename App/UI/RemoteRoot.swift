import Combine
import SwiftUI
import AiMCore
import UIKit

enum Panel: String, Identifiable {
    case connection, chooseTV, numbers, keyboard, help, appearance, log
    var id: String { rawValue }
}

enum MainTab { case remote, settings }

@MainActor
struct RemoteRoot: View {
    @ObservedObject var connection: TVConnection
    /// Utseendet ägs av AiMRemoteApp, som skickar bindningen hit. En egen
    /// @AppStorage här gjorde att skrivningen aldrig nådde preferredColorScheme.
    @Binding var appearanceRaw: String
    @AppStorage("tr.remote.haptics") private var haptics = true
    @State private var tab: MainTab = .remote
    @State private var panel: Panel?
    /// Kort entré när appen kommer fram igen (punkt 17).
    @State private var entered = true
    @Environment(\.colorScheme) private var scheme
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Motorn bakom AI-knappen i fjärrens huvud och bakom raden i
    /// Inställningar. Den ligger här, och inte i någon av skärmarna,
    /// eftersom båda ska använda samma motor.
    @StateObject private var music = MusicCenter()
    @State private var musicOpen = false
    /// Låten som omslagskortet visar.
    @State private var found: RecognizedSong?
    /// Sätts av ett tryck bredvid kortet, så att det tonar bort.
    @State private var dismissCard = false
    /// Var kortets övre vänstra hörn låg senast AI-knappen fanns på
    /// skärmen. Utanför fjärren finns ingen knapp att mäta på, och då ligger
    /// kortet kvar på samma plats som det har på fjärren.
    @State private var lastCardSpot: CGPoint?

    var body: some View {
        ZStack(alignment: .bottom) {
            // Flikbyte: korsövergång 160 ms med 8 pt glidning uppåt (punkt 15).
            ZStack {
                if tab == .remote {
                    RemoteScreen(
                        connection: connection,
                        openPanel: { open($0) },
                        aiButton: AnyView(
                            AIHeaderButton(recognizer: music.recognizer,
                                           listening: music.listening,
                                           onTap: { tapAI() })
                        )
                    )
                    .transition(tabTransition)
                } else {
                    SettingsScreen(
                        connection: connection,
                        haptics: $haptics,
                        appearanceRaw: $appearanceRaw,
                        openPanel: { open($0) },
                        openMusic: { musicOpen = true }
                    )
                    .transition(tabTransition)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            // Skärmen Låtigenkänning ligger över innehållet men inom samma
            // yta, så att flikraden syns under den och fungerar som vanligt.
            // Den klipps mot ytan, annars drar dess egen bakgrund ut sig
            // under flikraden.
            .overlay {
                if musicOpen {
                    SongRecognitionScreen(center: music) { musicOpen = false }
                        .clipped()
                        .transition(.opacity)
                }
            }
            .padding(.bottom, TR.D.Space.tabBarHeight)

            // Flikfältet ligger direkt ovanför nedre safe area, utan
            // container, enligt byggdirektiv 01.
            TouchTabBar(selection: $tab)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        // Fjärren bakom en öppen panel sjunker (punkt 7), och entrén börjar
        // strax över full storlek (punkt 17). Bakgrunden ligger utanför och
        // skalas inte, så inga kanter blottas.
        .scaleEffect(contentScale)
        .opacity(entered ? 1 : 0)
        .animation(TRMotion.spring(reduceMotion, TRMotion.smooth), value: panel)
        // Bakgrunden ligger bakom innehållet i stället för bredvid det i
        // stacken. En syskonvy med ignoresSafeArea drar ut hela stacken, och
        // då hamnade rubriken under statusfältet.
        //
        // Den nya bakgrunden ligger under både Fjärr och Inställningar, och
        // därmed bakom panelerna. Kaninskärmen använder den inte.
        //
        // Lutningssensorn bakom glansbandet går bara när fjärren syns och
        // ingen panel ligger över den; bakgrunden stoppar den själv när
        // appen inte är aktiv eller Minska rörelse är på.
        .background(TRCanvasBackground(motionActive: tab == .remote && panel == nil))
        // Igenkänningen lyssnas på här, utanför flikarna, så att en träff
        // blir ett omslagskort var i appen man än är. Vyn ritar ingenting.
        .background {
            RecognitionWatch(recognizer: music.recognizer) { result($0) }
        }
        .tint(TR.Colors.of(scheme).accentText)
        // Panelen växer ur den knapp som öppnade den. Knapparna märks med
        // panelSource(_:), och deras läge läses här.
        .overlayPreferenceValue(PanelOriginKey.self) { anchors in
            GeometryReader { proxy in
                if let panel {
                    sheet(for: panel)
                        .environment(\.panelOrigin, origin(of: panel, anchors, proxy))
                        .transition(.opacity)
                }
            }
        }
        // Omslagskortet växer fram ur AI-knappens ljudvågor. Knappens läge
        // läses ur märkningen i AIHeaderButton. Lagret ligger sist, så
        // kortet syns också ovanpå en öppen panel och ovanpå Låtigenkänning.
        .overlayPreferenceValue(AIButtonAnchorKey.self) { anchor in
            GeometryReader { proxy in
                let rect = anchor.map { proxy[$0] }
                let spot = rect.map { Self.cardSpot(for: $0) } ?? lastCardSpot
                ZStack(alignment: .topLeading) {
                    if let song = found, let spot {
                        // Ett tryck bredvid kortet stänger det. Ytan tar
                        // trycket själv, så det går inte vidare till det
                        // som ligger under.
                        Color.clear
                            .contentShape(Rectangle())
                            .onTapGesture { dismissCard = true }
                        SongCoverCard(song: song,
                                      dismiss: dismissCard,
                                      onOpen: { musicOpen = true },
                                      onDone: {
                                          found = nil
                                          dismissCard = false
                                      })
                            .offset(x: spot.x, y: spot.y)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                // Utan kort tar lagret inga tryck. Lagret ligger över
                // panelerna, och tog det tryck även när det var tomt gick
                // panelernas stängknapp inte att träffa.
                .allowsHitTesting(found != nil)
                .onChange(of: rect) { current in
                    guard let current else { return }
                    let next = Self.cardSpot(for: current)
                    if next != lastCardSpot { lastCardSpot = next }
                }
            }
        }
        // Utseendet sätts här, i vyn som läser värdet. Låg det i App-kroppen
        // räknades skrivningen aldrig om till ett nytt colorScheme.
        .preferredColorScheme(AppearanceMode(rawValue: appearanceRaw)?.colorScheme)
        // Byte av utseende: korsövergång, direkt vid Reducera rörelse.
        .animation(reduceMotion ? nil : .easeInOut(duration: TRMotion.theme),
                   value: appearanceRaw)
        // Ett flikbyte är ett sätt att lämna skärmen. Skärmen stängs, men
        // igenkänningen och lyssningsläget fortsätter.
        // Kortet ligger kvar när man byter flik: det hör till träffen, inte
        // till fjärren, och ligger på samma plats i båda flikarna.
        .onChange(of: tab) { _ in
            if musicOpen { musicOpen = false }
        }
        .onChange(of: connection.ready) { ready in
            if ready { TRHaptics.connected() }
        }
        .onChange(of: connection.notice) { notice in
            if notice != nil { TRHaptics.error() }
        }
        .onAppear { playEntrance() }
        .onChange(of: scenePhase) { phase in
            if phase == .active {
                playEntrance()
                music.enteredForeground()
            }
            // Mikrofonen stängs INTE längre här. Lyssningsläget fortsätter
            // med låst skärm och i andra appar, och en igenkänning får gå
            // klart (Fredriks beslut, direktiv 65). Det enda fasen avgör är
            // var nästa träff visas: omslagskort när appen syns, notis
            // annars.
            //
            // Bara .background räknas. iOS ger .inactive också medan en
            // systemruta ligger framme — bland annat frågorna om mikrofonen
            // och om notiser — och när Kontrollcenter dras ner eller en
            // avisering kommer in. Appen syns fortfarande då.
            if phase == .background { music.enteredBackground() }
        }
        // Ett tryck på en notis om en hittad låt. Identiteten följer med i
        // utskicket i stället för att läsas ur `notifier.tapped`: @Published
        // skickar det nya värdet INNAN det lagras, så den lagrade
        // egenskapen är ännu den gamla här inne.
        //
        // Fliken rörs inte. Låtigenkänning ligger som ett lager över båda
        // flikarna, och ett flikbyte stänger den (se onChange(of: tab)).
        // En öppen panel stängs, eftersom panelerna ritas ovanpå skärmen.
        .onReceive(music.notifier.$tapped) { identity in
            guard let identity else { return }
            close()
            // Kortet för samma träff tas bort först. Kortlagret ligger
            // sist och ritas alltså OVANPÅ Låtigenkänning, och det tar alla
            // tryck så länge det finns ett kort, så ett kort som låg kvar
            // hade täckt skärmen notisen skulle öppna. Ingen uttoning här:
            // trycket byter yta, och kortet ska inte flyga iväg i hörnet
            // medan skärmen växer fram.
            found = nil
            dismissCard = false
            // Skärmen öppnas FÖRE låten läggs fram, så att en träff som
            // kommer precis nu inte också blir ett kort: `result(_:)`
            // hoppar över kortet när Låtigenkänning står uppe.
            musicOpen = true
            music.openTappedNotification(identity)
        }
        // Widgetens yta oppnar techrabbit://remote. Da visas fjarrskarmen och
        // en oppen panel stangs.
        .onOpenURL { url in
            guard url.scheme?.lowercased() == "techrabbit",
                  (url.host ?? url.lastPathComponent).lowercased() == "remote"
            else { return }
            close()
            tab = .remote
        }
    }

    private var contentScale: CGFloat {
        if reduceMotion { return 1 }
        if panel != nil { return TRMotion.recedeScale }
        return entered ? 1 : TRMotion.entranceScale
    }

    private var tabTransition: AnyTransition {
        guard !reduceMotion else { return .opacity }
        return .asymmetric(
            insertion: AnyTransition.opacity.combined(with: .offset(y: 8)),
            removal: .opacity
        )
    }

    /// Knappens mitt, uttryckt som en punkt i skärmens ruta.
    /// Ett tryck på AI-knappen startar låtigenkänningen, och ett tryck
    /// medan den lyssnar avbryter. Är Lyssningsläge på slår trycket av
    /// läget, precis som reglaget i Låtigenkänning gör. Haptiken är samma
    /// lätta tick som de andra knapparna i fjärren ger.
    private func tapAI() {
        TRHaptics.play(.key)
        if music.listening.isOn {
            // Läget äger lyssningen, så det slås av först. En igenkänning
            // som läget hunnit starta avbryts på vägen.
            music.listening.turnOff()
            if music.recognizer.isRunning { music.recognizer.cancel() }
        } else if music.recognizer.isRunning {
            music.recognizer.cancel()
        } else {
            music.recognizer.start()
        }
    }

    /// Ett resultat från igenkänningen. En träff växer fram som
    /// omslagskort ur AI-knappens plats, var i appen man än är. Ligger
    /// Låtigenkänning redan uppe visar skärmen låten själv, och då kommer
    /// inget kort. Låtigenkänning öppnas aldrig av sig själv: ingen träff
    /// och fel syns på skärmen nästa gång den öppnas.
    private func result(_ phase: ShazamRecognizer.Phase) {
        guard phase == .found, !musicOpen else { return }
        guard let song = music.recognizer.song else { return }
        dismissCard = false
        found = song
    }

    /// Kortets övre vänstra hörn: högerjusterat under AI-knappen, med
    /// överkanten 14 pt under staplarnas mittlinje, som i facit.
    private static func cardSpot(for rect: CGRect) -> CGPoint {
        CGPoint(x: rect.maxX - TRCover.side,
                y: rect.midY + TRCover.topBelowBarsCenter)
    }

    private func origin(of panel: Panel,
                        _ anchors: [String: Anchor<CGRect>],
                        _ proxy: GeometryProxy) -> UnitPoint {
        guard let anchor = anchors[panel.id] else { return .center }
        let size = proxy.size
        guard size.width > 0, size.height > 0 else { return .center }
        let rect = proxy[anchor]
        return UnitPoint(x: min(max(rect.midX / size.width, 0), 1),
                         y: min(max(rect.midY / size.height, 0), 1))
    }

    private func playEntrance() {
        guard !reduceMotion else {
            entered = true
            return
        }
        entered = false
        // Nollstallningen och entren maste ligga i tva olika uppdateringar,
        // annars ser SwiftUI bara slutlaget och ingen rorelse blir av.
        Task { @MainActor in
            withAnimation(.easeOut(duration: TRMotion.entrance)) { entered = true }
        }
    }

    @ViewBuilder
    private func sheet(for panel: Panel) -> some View {
        switch panel {
        case .connection:
            ConnectionPanel(connection: connection, onClose: close) { open($0) }
        case .chooseTV:
            ChooseTVPanel(connection: connection, onClose: close)
        case .numbers:
            NumberPadPanel(connection: connection, onClose: close) { open($0) }
        case .keyboard:
            KeyboardPanel(connection: connection, onClose: close)
        case .help:
            HelpPanel(onClose: close) { open($0) }
        case .log:
            ConnectionLogPanel(onClose: close)
        case .appearance:
            AppearancePanel(appearanceRaw: $appearanceRaw, onClose: close)
        }
    }

    private func open(_ next: Panel) {
        TRHaptics.soft()
        if reduceMotion {
            panel = next
        } else {
            withAnimation(.easeOut(duration: TRMotion.swap)) { panel = next }
        }
    }

    private func close() {
        if reduceMotion {
            panel = nil
        } else {
            withAnimation(.easeIn(duration: TRMotion.sheetOut)) { panel = nil }
        }
    }
}

/// Lyssnar på igenkänningen och på lyssningsläget, så att AI-knappen byter
/// läge av sig själv. Knappen står i aktivt läge medan en igenkänning kör,
/// och hela tiden så länge Lyssningsläge är på — då lyssnar appen faktiskt,
/// även mellan försöken.
///
/// Knappens läge märks ut, så att träffen kan växa ur dess ljudvågor.
/// Märkningen ritar ingenting och ändrar inte knappens utseende.
@MainActor
private struct AIHeaderButton: View {
    @ObservedObject var recognizer: ShazamRecognizer
    @ObservedObject var listening: ListeningMode
    var onTap: () -> Void

    var body: some View {
        // Står lyssningen stilla för att appen spelar musik visar knappen
        // sovläge, fast reglaget är påslaget.
        TRAIButton(active: recognizer.isRunning
                   || (listening.isOn && !listening.standingBy),
                   action: onTap)
            .anchorPreference(key: AIButtonAnchorKey.self, value: .bounds) { $0 }
    }
}

/// Lämnar igenkänningens resultat vidare. Vyn ligger utanför flikarna och
/// finns därför kvar även när AI-knappen inte syns, så att en träff når
/// pratbubblan också i Inställningar. Den ritar ingenting och tar inga tryck.
@MainActor
private struct RecognitionWatch: View {
    @ObservedObject var recognizer: ShazamRecognizer
    var onResult: (ShazamRecognizer.Phase) -> Void

    var body: some View {
        Color.clear
            .frame(width: 0, height: 0)
            .allowsHitTesting(false)
            .onChange(of: recognizer.phase) { phase in
                if phase == .found || phase == .failed { onResult(phase) }
            }
    }
}
