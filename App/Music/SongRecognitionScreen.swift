import SwiftUI
import UIKit

// ===========================================================================
// Skärmen Låtigenkänning, i stilen Radial rytm.
//
// Byggd ur facit design/latigenkanning/latigenkanning.html: lägena,
// texterna, måtten och formerna är facits, och den är kopplad till
// musikfunktionens befintliga motor i App/Music/. Panelen till höger i
// facit är ett testverktyg och finns inte här.
//
// Lägena, med facits nummer:
//   01 vilande · 02 lyssnar · 03 låt hittad · 04 tillagd i spellistan
//   05 ingen träff · 06 inget nät · 07 mikrofonen nekad · 08 historik
//   09 tillåt Apple Music · 11 frågan från lyssningsläget
//   14 Apple Music-prenumeration krävs
// ===========================================================================

@MainActor
struct SongRecognitionScreen: View {
    @ObservedObject var center: MusicCenter
    // Delarna observeras var för sig: en ObservableObject skickar inte
    // vidare ändringar i en annan.
    @ObservedObject var recognizer: ShazamRecognizer
    @ObservedObject var listening: ListeningMode
    @ObservedObject var history: SongHistoryStore
    @ObservedObject var playlist: MusicPlaylistService
    var onClose: () -> Void

    init(center: MusicCenter, onClose: @escaping () -> Void) {
        _center = ObservedObject(wrappedValue: center)
        _recognizer = ObservedObject(wrappedValue: center.recognizer)
        _listening = ObservedObject(wrappedValue: center.listening)
        _history = ObservedObject(wrappedValue: center.history)
        _playlist = ObservedObject(wrappedValue: center.playlist)
        self.onClose = onClose
    }

    @Environment(\.colorScheme) private var scheme
    @Environment(\.openURL) private var openURL

    private enum Page: Equatable {
        case main, history, permission, noSubscription
    }

    private enum Mode: Equatable {
        case idle, listen, hit, saved, miss, net, mic
    }

    @State private var page: Page = .main
    /// Låten som just lades i spellistan. Sätter läge 04.
    @State private var saved: RecognizedSong?

    /// Apple Music-appen, när ingen adress till en låt eller spellista finns.
    private static let appleMusic = URL(string: "music://")!

    // MARK: - Skärmen

    var body: some View {
        ZStack {
            TRCanvasBackground()
            VStack(spacing: 0) {
                header
                ScrollView {
                    VStack(spacing: 0) {
                        content
                        diagnosticsRow
                    }
                    .padding(.horizontal, 22)
                    .padding(.top, 4)
                    .padding(.bottom, 16)
                }
            }
        }
        .trLabelScaling()
        .task { await playlist.refresh() }
    }

    private var mode: Mode {
        if saved != nil { return .saved }
        switch recognizer.phase {
        case .listening:
            return .listen
        case .found:
            return recognizer.song == nil ? .idle : .hit
        case .failed:
            switch recognizer.failure {
            case .some(.microphone): return .mic
            case .some(.network): return .net
            default: return .miss
            }
        case .idle:
            return .idle
        }
    }

    // MARK: - Rubrikraden (facits .hd)

    private var header: some View {
        let colors = TRSongColors.of(scheme)
        return HStack(spacing: 6) {
            if page != .main {
                SongIconButton(label: "Tillbaka") {
                    TRHaptics.selection()
                    page = .main
                } icon: {
                    TRSongIcon.back(colors.ink)
                }
            }
            Text("Låtigenkänning")
                .font(TRSongFont.bold(21))
                .tracking(-0.21)
                .foregroundStyle(colors.ink)
                .frame(maxWidth: .infinity, alignment: .leading)
            SongIconButton(label: "Stäng") {
                TRHaptics.selection()
                onClose()
            } icon: {
                TRSongIcon.close(colors.ink)
            }
        }
        .padding(.horizontal, 22)
        .padding(.top, 12)
        .padding(.bottom, 4)
        .frame(minHeight: 48)
    }

    // MARK: - Sidorna

    @ViewBuilder
    private var content: some View {
        switch page {
        case .main: mainPage
        case .history: historyPage
        case .permission: permissionPage
        case .noSubscription: noSubscriptionPage
        }
    }

    @ViewBuilder
    private var mainPage: some View {
        switch mode {
        case .idle: idleView
        case .listen: listenView
        case .hit: hitView
        case .saved: savedView
        case .miss: missView
        case .net: netView
        case .mic: micView
        }
    }

    // MARK: - 01 vilande, med 11 frågan

    private var idleView: some View {
        let colors = TRSongColors.of(scheme)
        return VStack(spacing: 0) {
            status(colors.accent, "Redo att lyssna", animated: false)
            SongRecognitionRing(mode: .idle) {
                TRSongBars(height: 56, color: colors.accent)
            }
            title("Vilken låt spelas?")
            subtitle("Tryck för att känna igen musiken.")
            VStack(spacing: 10) {
                SongButton(action: recognize) {
                    TRSongBars(height: 20, color: colors.buttonInk)
                    Text("Känn igen låten")
                }
                listeningCard
                if listening.isAsking { askCard }
                historyLink
            }
        }
    }

    /// 11: frågan när lyssningsläget hör musik.
    private var askCard: some View {
        let colors = TRSongColors.of(scheme)
        return SongCard {
            VStack(spacing: 12) {
                Text("Vill du veta vilken låt det är?")
                    .font(TRSongFont.regular(16))
                    .foregroundStyle(colors.ink)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 10) {
                    SongButton(height: 44, action: {
                        TRHaptics.selection()
                        saved = nil
                        listening.accept()
                    }) {
                        Text("Ja")
                    }
                    SongButton(kind: .secondary, height: 44, action: {
                        TRHaptics.selection()
                        listening.decline()
                    }) {
                        Text("Nej")
                    }
                }
            }
            .padding(.top, 10)
            .padding(.bottom, 12)
        }
    }

    // MARK: - 02 lyssnar

    private var listenView: some View {
        let colors = TRSongColors.of(scheme)
        return VStack(spacing: 0) {
            status(colors.accent, "Lyssnar …", animated: true)
            SongRecognitionRing(mode: .listen) {
                TRSongBars(height: 60, color: colors.accent, animated: true)
            }
            title("Söker efter låten")
            subtitle("Låt musiken spela en stund.")
            VStack(spacing: 10) {
                SongButton(kind: .outline, action: {
                    TRHaptics.selection()
                    recognizer.cancel()
                }) {
                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                        .fill(colors.accent)
                        .frame(width: 18, height: 18)
                    Text("Avbryt")
                }
                listeningCard
            }
        }
    }

    // MARK: - 03 låt hittad

    @ViewBuilder
    private var hitView: some View {
        if let song = recognizer.song {
            let colors = TRSongColors.of(scheme)
            let inPlaylist = playlist.contains(song)
            VStack(spacing: 0) {
                status(colors.accent, "Låt hittad", animated: false)
                SongRecognitionRing(mode: .hit, cover: true) { cover(song) }
                title(song.title)
                subtitle(song.artist)
                VStack(spacing: 10) {
                    SongButton(action: { open(song.appleMusicURL) }) {
                        TRSongIcon.notes(colors.buttonInk)
                        Text("Öppna i Apple Music")
                    }
                    SongButton(kind: .secondary, action: {
                        if inPlaylist {
                            TRHaptics.selection()
                            saved = song
                        } else {
                            add(song)
                        }
                    }) {
                        if inPlaylist {
                            TRSongIcon.check(colors.ink)
                            Text("Finns i spellistan")
                        } else {
                            TRSongIcon.plus(colors.ink)
                            Text("Lägg till i spellista")
                        }
                    }
                    listeningCard
                }
            }
        }
    }

    // MARK: - 04 tillagd i spellistan

    @ViewBuilder
    private var savedView: some View {
        if let song = saved {
            let colors = TRSongColors.of(scheme)
            VStack(spacing: 0) {
                Spacer().frame(height: 26)
                SongRecognitionRing(mode: .hit, cover: true, badge: true) { cover(song) }
                HStack(spacing: 8) {
                    TRSongIcon.checkInCircle(colors.accent, colors.checkInk)
                    Text("Tillagd i spellistan")
                        .font(TRSongFont.semibold(18))
                        .foregroundStyle(colors.ink)
                }
                .frame(maxWidth: .infinity)
                .padding(.top, 16)
                .padding(.bottom, 8)
                playlistPill
                title(song.title, top: 12)
                subtitle(song.artist)
                SongButton(action: { open(playlist.playlistURL) }) {
                    TRSongIcon.listPlay(colors.buttonInk)
                    Text("Visa spellista")
                }
            }
        }
    }

    private var playlistPill: some View {
        let colors = TRSongColors.of(scheme)
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        return HStack(spacing: 8) {
            TRSongIcon.listPlus(colors.ink)
            Text(MusicPlaylistService.playlistName)
                .font(TRSongFont.regular(15))
                .foregroundStyle(colors.ink)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
        .background {
            shape
                .fill(colors.glass)
                .overlay { shape.strokeBorder(colors.line, lineWidth: 1) }
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - 05 ingen träff, 06 inget nät, 07 mikrofonen nekad

    private var missView: some View {
        let colors = TRSongColors.of(scheme)
        return VStack(spacing: 0) {
            Spacer().frame(height: 26)
            SongRecognitionRing(mode: .error) {
                TRSongIcon.questionNote(colors.iconMuted, colors.coreShadow)
            }
            message(recognizer.message
                    ?? "Ingen låt hittades. Prova igen när musiken hörs tydligare.")
            VStack(spacing: 10) {
                SongButton(action: recognize) {
                    TRSongIcon.retry(colors.buttonInk)
                    Text("Försök igen")
                }
                listeningCard
            }
        }
    }

    private var netView: some View {
        let colors = TRSongColors.of(scheme)
        return VStack(spacing: 0) {
            Spacer().frame(height: 26)
            SongRecognitionRing(mode: .error) {
                TRSongIcon.wifiOff(colors.iconMuted)
            }
            message(recognizer.message
                    ?? "Appen kunde inte nå Shazam. Kontrollera att telefonen har internet.")
            VStack(spacing: 10) {
                SongButton(action: recognize) {
                    TRSongIcon.retry(colors.buttonInk)
                    Text("Försök igen")
                }
                listeningCard
            }
        }
    }

    private var micView: some View {
        let colors = TRSongColors.of(scheme)
        return VStack(spacing: 0) {
            Spacer().frame(height: 26)
            SongRecognitionRing(mode: .error) {
                TRSongIcon.micOff(colors.ink)
            }
            message(recognizer.message ?? MicrophoneAccess.deniedMessage)
            SongButton(action: openSettings) {
                TRSongIcon.external(colors.buttonInk)
                Text("Öppna Inställningar")
            }
        }
    }

    // MARK: - 08 historik

    private var historyPage: some View {
        let colors = TRSongColors.of(scheme)
        let songs = history.songs
        return VStack(spacing: 0) {
            SongRecognitionRing(mode: .hit, cover: songs.first != nil) {
                if let top = songs.first {
                    cover(top)
                } else {
                    TRSongBars(height: 56, color: colors.accent)
                }
            }
            HStack(alignment: .firstTextBaseline) {
                Text("Historik")
                    .font(TRSongFont.bold(22))
                    .foregroundStyle(colors.ink)
                Spacer(minLength: 0)
                if !songs.isEmpty {
                    Button {
                        TRHaptics.selection()
                        history.clear()
                    } label: {
                        Text("Rensa allt")
                            .font(TRSongFont.semibold(15))
                            .foregroundStyle(colors.accentText)
                    }
                    .buttonStyle(SongPressStyle())
                }
            }
            .padding(.horizontal, 2)
            .padding(.top, 16)
            .padding(.bottom, 10)

            if songs.isEmpty {
                Text("Inga låtar ännu. Låtar du känner igen hamnar här.")
                    .font(TRSongFont.regular(16))
                    .foregroundStyle(colors.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                VStack(spacing: 8) {
                    ForEach(songs) { song in
                        historyRow(song)
                    }
                }
            }
        }
    }

    private func historyRow(_ song: RecognizedSong) -> some View {
        let colors = TRSongColors.of(scheme)
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        return HStack(spacing: 12) {
            thumb(song)
            VStack(alignment: .leading, spacing: 0) {
                Text(song.title)
                    .font(TRSongFont.semibold(16))
                    .foregroundStyle(colors.ink)
                    .lineLimit(1)
                Text(song.artist)
                    .font(TRSongFont.regular(14))
                    .foregroundStyle(colors.muted)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            SongIconButton(label: song.isFavorite ? "Ta bort favoritmarkering" : "Favorit") {
                TRHaptics.selection()
                history.toggleFavorite(song.id)
            } icon: {
                TRSongIcon.star(song.isFavorite, colors.accent, colors.ink)
            }
            SongIconButton(label: "Ta bort \(song.title)") {
                TRHaptics.selection()
                history.remove(song.id)
            } icon: {
                TRSongIcon.trash(colors.ink)
            }
        }
        .padding(.leading, 8)
        .padding(.trailing, 10)
        .padding(.vertical, 8)
        .background {
            shape
                .fill(colors.card)
                .overlay { shape.strokeBorder(colors.line, lineWidth: 1) }
        }
    }

    // MARK: - 09 tillåt Apple Music

    private var permissionPage: some View {
        let colors = TRSongColors.of(scheme)
        let song = recognizer.song
        return VStack(spacing: 0) {
            SongRecognitionRing(mode: .hit, cover: song != nil) {
                if let song {
                    cover(song)
                } else {
                    TRSongBars(height: 56, color: colors.accent)
                }
            }
            if let song {
                title(song.title)
                Text(song.artist)
                    .font(TRSongFont.regular(16))
                    .foregroundStyle(colors.muted)
                    .frame(maxWidth: .infinity)
                    .padding(.bottom, 8)
            }
            Text("Spara låtarna i en spellista i Apple Music.")
                .font(TRSongFont.medium(16))
                .foregroundStyle(colors.muted)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 6)
                .padding(.bottom, 20)
                .frame(maxWidth: .infinity)
            SongButton(action: { Task { await allowAppleMusic() } }) {
                TRSongIcon.notes(colors.buttonInk)
                Text("Tillåt Apple Music")
            }
            if let text = playlist.message {
                Text(text)
                    .font(TRSongFont.regular(15))
                    .foregroundStyle(colors.muted)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 14)
                    .frame(maxWidth: .infinity)
            }
        }
    }

    // MARK: - 14 Apple Music-prenumeration krävs

    private var noSubscriptionPage: some View {
        let colors = TRSongColors.of(scheme)
        return VStack(spacing: 0) {
            SongRecognitionRing(mode: .idle) {
                TRSongIcon.notesOutline(colors.accent, side: 52)
            }
            title("Apple Music-prenumeration krävs")
            Text("För att spela och spara låtar behöver du en aktiv Apple Music-prenumeration.")
                .font(TRSongFont.medium(16))
                .foregroundStyle(colors.ink)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 6)
                .padding(.top, 10)
                .padding(.bottom, 6)
                .frame(maxWidth: .infinity)
            Text("Du kan fortfarande känna igen låtar och se din historik.")
                .font(TRSongFont.regular(15))
                .foregroundStyle(colors.muted)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.bottom, 18)
                .frame(maxWidth: .infinity)
            VStack(spacing: 10) {
                SongButton(action: {
                    TRHaptics.selection()
                    page = .main
                }) {
                    Text("Tillbaka")
                }
                SongButton(kind: .secondary, action: { open(nil) }) {
                    Text("Öppna i Apple Music")
                }
            }
        }
    }

    // MARK: - Delarna

    private func status(_ color: Color, _ text: String, animated: Bool) -> some View {
        let colors = TRSongColors.of(scheme)
        return HStack(spacing: 8) {
            TRSongBars(height: 20, color: color, animated: animated)
            Text(text)
                .font(TRSongFont.semibold(15))
                .foregroundStyle(colors.ink)
        }
        .frame(height: 26)
        .frame(maxWidth: .infinity)
        .padding(.top, 2)
    }

    private func title(_ text: String, top: CGFloat = 14) -> some View {
        Text(text)
            .font(TRSongFont.bold(26))
            .tracking(-0.26)
            .foregroundStyle(TRSongColors.of(scheme).ink)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity)
            .padding(.top, top)
            .padding(.bottom, 2)
    }

    private func subtitle(_ text: String) -> some View {
        Text(text)
            .font(TRSongFont.regular(16))
            .foregroundStyle(TRSongColors.of(scheme).muted)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity)
            .padding(.bottom, 18)
    }

    private func message(_ text: String) -> some View {
        Text(text)
            .font(TRSongFont.medium(18))
            .foregroundStyle(TRSongColors.of(scheme).ink)
            .multilineTextAlignment(.center)
            .lineSpacing(18 * 0.38)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 6)
            .padding(.vertical, 20)
            .frame(maxWidth: .infinity)
    }

    private var listeningCard: some View {
        let colors = TRSongColors.of(scheme)
        return SongCard {
            HStack(spacing: 12) {
                TRSongBars(height: 20, color: colors.ink)
                Text("Lyssningsläge")
                    .font(TRSongFont.regular(16))
                    .foregroundStyle(colors.ink)
                Spacer(minLength: 0)
                Toggle("Lyssningsläge", isOn: Binding(
                    get: { listening.isOn },
                    set: { wanted in
                        TRHaptics.selection()
                        if wanted { listening.turnOn() } else { listening.turnOff() }
                    }
                ))
                .labelsHidden()
                .tint(colors.accent)
            }
            .frame(height: 56)
        }
    }

    private var historyLink: some View {
        let colors = TRSongColors.of(scheme)
        let count = history.songs.count
        return Button {
            TRHaptics.selection()
            page = .history
        } label: {
            HStack(spacing: 12) {
                TRSongBars(height: 18, color: colors.muted)
                Text("Historik")
                    .font(TRSongFont.medium(16))
                    .foregroundStyle(colors.ink)
                Spacer(minLength: 0)
                Text("\(count) låtar ›")
                    .font(TRSongFont.medium(16))
                    .foregroundStyle(colors.muted)
            }
            .frame(height: 52)
            .contentShape(Rectangle())
        }
        .buttonStyle(SongPressStyle())
        .accessibilityLabel("Historik, \(count) låtar")
    }

    /// Omslaget i ringens mitt. Facits omslag är färgtoningar som
    /// platshållare; här används låtens riktiga omslag, och saknas det visas
    /// samma staplar som i vila.
    private func cover(_ song: RecognizedSong) -> some View {
        let colors = TRSongColors.of(scheme)
        return ZStack {
            if let url = song.artworkURL {
                AsyncImage(url: url) { image in
                    image.resizable().scaledToFill()
                } placeholder: {
                    TRSongBars(height: 56, color: colors.accent)
                }
            } else {
                TRSongBars(height: 56, color: colors.accent)
            }
        }
    }

    private func thumb(_ song: RecognizedSong) -> some View {
        let colors = TRSongColors.of(scheme)
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        return shape
            .fill(colors.glass)
            .overlay {
                if let url = song.artworkURL {
                    AsyncImage(url: url) { image in
                        image.resizable().scaledToFill()
                    } placeholder: {
                        Color.clear
                    }
                } else {
                    TRSongIcon.notes(colors.muted, side: 20)
                }
            }
            .clipShape(shape)
            .frame(width: 52, height: 52)
            .accessibilityHidden(true)
    }

    // MARK: - TILLFÄLLIGT (direktiv 47): diagnosraden

    // Raden längst ner på skärmen visar vad igenkänningen gör och varför den
    // inte gör något. Den tas bort när Fredrik bekräftat att igenkänningen
    // fungerar, tillsammans med `route` och `diagnosis` i ShazamRecognizer.

    private var diagnosticsRow: some View {
        let colors = TRSongColors.of(scheme)
        return Text(diagnosticsText)
            .font(TRSongFont.regular(11))
            .foregroundStyle(colors.muted)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 20)
    }

    private var diagnosticsText: String {
        let state: String
        switch recognizer.phase {
        case .idle: state = "vilande"
        case .listening: state = "lyssnar"
        case .found: state = "träff"
        case .failed: state = "fel"
        }
        let mic: String
        switch MicrophoneAccess.state {
        case .granted: mic = "tillåten"
        case .denied: mic = "nekad"
        case .notDetermined: mic = "ej frågad"
        }
        return "TILLFÄLLIGT · läge \(state) · väg \(recognizer.route ?? "—")"
            + " · felkod \(recognizer.diagnosis ?? "—")"
            + " · mikrofon \(mic)"
            + " · lyssningsläge \(listening.isOn ? "på" : "av")"
    }

    // MARK: - Handlingarna

    private func recognize() {
        TRHaptics.selection()
        saved = nil
        recognizer.start()
    }

    private func add(_ song: RecognizedSong) {
        TRHaptics.selection()
        switch playlist.access {
        case .noSubscription:
            page = .noSubscription
        case .notDetermined, .denied:
            page = .permission
        case .ready:
            Task { await store(song) }
        }
    }

    private func store(_ song: RecognizedSong) async {
        await playlist.addToPlaylist([song])
        if playlist.contains(song) {
            saved = song
            page = .main
        }
    }

    private func allowAppleMusic() async {
        await playlist.requestAccess()
        switch playlist.access {
        case .ready:
            if let song = recognizer.song { await store(song) } else { page = .main }
        case .noSubscription:
            page = .noSubscription
        case .notDetermined, .denied:
            // Beskedet från Apple Music står kvar på sidan.
            break
        }
    }

    private func open(_ url: URL?) {
        openURL(url ?? Self.appleMusic)
    }

    private func openSettings() {
        TRHaptics.selection()
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        openURL(url)
    }
}

// ===========================================================================
// Knappar, kort och ikonknappar ur facits CSS.
// ===========================================================================

/// Facits `.btn`, `.btn.sec` och `.btn.out`.
private struct SongButton<Label: View>: View {
    enum Kind {
        case primary, secondary, outline
    }

    var kind: Kind = .primary
    /// Facit: 52 pt, utom `.sec` som är 48 och knapparna i frågan som är 44.
    var height: CGFloat? = nil
    var action: () -> Void
    @ViewBuilder var label: () -> Label

    @Environment(\.colorScheme) private var scheme

    private var side: CGFloat {
        height ?? (kind == .secondary ? 48 : 52)
    }

    var body: some View {
        let colors = TRSongColors.of(scheme)
        return Button(action: action) {
            HStack(spacing: 10) {
                label()
            }
            .font(kind == .secondary ? TRSongFont.semibold(16) : TRSongFont.bold(17))
            .foregroundStyle(kind == .primary ? colors.buttonInk : colors.ink)
            .frame(maxWidth: .infinity)
            .frame(height: side)
            .background { surface(colors) }
            .contentShape(Capsule())
        }
        .buttonStyle(SongPressStyle())
    }

    @ViewBuilder
    private func surface(_ colors: TRSongColors) -> some View {
        switch kind {
        case .primary:
            Capsule()
                .fill(LinearGradient(colors: [Color(hex: 0x5DFF8C), Color(hex: 0x22D85A)],
                                     startPoint: .top, endPoint: .bottom))
                .overlay {
                    // Facits inset-highlight längs överkanten.
                    Capsule()
                        .strokeBorder(Color.white.opacity(0.5), lineWidth: 1)
                        .mask {
                            LinearGradient(colors: [.white, .clear],
                                           startPoint: .top, endPoint: .center)
                        }
                }
                .shadow(color: Color(hex: 0x2FE06E, opacity: 0.28), radius: 11, y: 8)
        case .secondary:
            Capsule()
                .fill(colors.glass)
                .overlay { Capsule().strokeBorder(colors.line, lineWidth: 1) }
        case .outline:
            Capsule()
                .fill(colors.accent.opacity(0.08))
                .overlay { Capsule().strokeBorder(colors.accent.opacity(0.55), lineWidth: 1.5) }
        }
    }
}

/// Facits `.btn:active`: 0,98 på 0,12 sekunder.
private struct SongPressStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.12),
                       value: configuration.isPressed)
    }
}

/// Facits `.card`.
private struct SongCard<Content: View>: View {
    @ViewBuilder var content: () -> Content

    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let colors = TRSongColors.of(scheme)
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
        return content()
            .padding(.horizontal, 16)
            .padding(.vertical, 4)
            .frame(maxWidth: .infinity)
            .background {
                shape
                    .fill(colors.card)
                    .overlay { shape.strokeBorder(colors.line, lineWidth: 1) }
            }
    }
}

/// Facits `.ib`: ikonen ritas som i facit, 40 × 40 utan yta, men
/// tryckytan är appens minsta träffyta, 44 × 44.
private struct SongIconButton<Icon: View>: View {
    var label: String
    var action: () -> Void
    @ViewBuilder var icon: () -> Icon

    var body: some View {
        Button(action: action) {
            icon()
                .frame(width: 40, height: 40)
                .frame(width: TR.D.Size.minHit, height: TR.D.Size.minHit)
                .contentShape(Rectangle())
        }
        .buttonStyle(SongPressStyle())
        .accessibilityLabel(label)
    }
}
