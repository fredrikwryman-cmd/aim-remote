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
//   09 tillåt Apple Music · 12 spellistan · 13 tom spellista
//   14 Apple Music-prenumeration krävs
//
// Länken "Förslag på liknande låtar" i facits V.pl och skärmen 10 Förslag
// är inte byggda: de kommer i ett senare direktiv (direktiv 50).
//
// Läge 11, frågan från lyssningsläget, är borta, och sedan direktiv 66
// finns inget lyssningsläge alls: en lyssning startas med ett tryck, hör
// till den här skärmen och stängs av när användaren lämnar den.
// ===========================================================================

@MainActor
struct SongRecognitionScreen: View {
    @ObservedObject var center: MusicCenter
    // Delarna observeras var för sig: en ObservableObject skickar inte
    // vidare ändringar i en annan.
    @ObservedObject var recognizer: ShazamRecognizer
    @ObservedObject var history: SongHistoryStore
    @ObservedObject var playlist: MusicPlaylistService
    @ObservedObject var playback: MusicPlayback
    @ObservedObject var local: LocalPlaylistStore
    @ObservedObject var preview: PreviewPlayback
    var onClose: () -> Void

    init(center: MusicCenter, onClose: @escaping () -> Void) {
        _center = ObservedObject(wrappedValue: center)
        _recognizer = ObservedObject(wrappedValue: center.recognizer)
        _history = ObservedObject(wrappedValue: center.history)
        _playlist = ObservedObject(wrappedValue: center.playlist)
        _playback = ObservedObject(wrappedValue: center.playback)
        _local = ObservedObject(wrappedValue: center.local)
        _preview = ObservedObject(wrappedValue: center.preview)
        self.onClose = onClose
    }

    @Environment(\.colorScheme) private var scheme
    @Environment(\.openURL) private var openURL

    private enum Page: Equatable {
        case main, history, permission, noSubscription, playlist
    }

    private enum Mode: Equatable {
        case idle, listen, hit, saved, miss, net, mic
    }

    @State private var page: Page = .main
    /// Turordningen mellan titeln och artisten under ringen, när båda är
    /// för långa för en rad.
    @StateObject private var rollTurn = TRRollTurn()
    /// Låten som just lades i spellistan. Sätter läge 04.
    @State private var saved: RecognizedSong?

    /// Apple Music-appen, när ingen adress till en låt eller spellista finns.
    private static let appleMusic = URL(string: "music://")!

    // MARK: - Vilken spellista som används

    /// Sant när appens egen spellista används. Saknar användaren tillstånd
    /// eller prenumeration sparas låtarna på telefonen i stället, och det
    /// är de raderna spellisteskärmen visar.
    private var ownList: Bool { playlist.access != .ready }

    private var shownTracks: [PlaylistTrack] {
        ownList ? local.tracks : playlist.tracks
    }

    /// Låten som spelas, ur den spelare som används.
    private func nowCurrent(_ tracks: [PlaylistTrack]) -> PlaylistTrack? {
        ownList ? preview.current(in: tracks) : playback.current(in: tracks)
    }

    private var nowID: String? {
        ownList ? preview.currentID : playback.currentID
    }

    private var nowPaused: Bool {
        ownList ? preview.paused : playback.paused
    }

    private var nowTrouble: String? {
        ownList ? preview.trouble : playback.trouble
    }

    // MARK: - Skärmen

    var body: some View {
        ZStack {
            TRCanvasBackground()
            VStack(spacing: 0) {
                header
                ScrollView {
                    content
                        .padding(.horizontal, 22)
                        .padding(.top, 4)
                        .padding(.bottom, 16)
                }
                // Facits #mini: ligger mellan innehållet och flikraden, och
                // bara medan spellistan visas.
                if page == .playlist, let song = nowCurrent(shownTracks) {
                    miniPlayer(song)
                }
            }
        }
        .trLabelScaling()
        .task {
            await playlist.refresh()
            await playlist.loadTracks()
        }
        // Förhandsvisningarna hämtas när den egna spellistan används, och om
        // igen när en låt lagts till.
        .task(id: local.songs.count) {
            guard ownList else { return }
            await preview.resolve(local.songs)
        }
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
            // Pilen går ett steg bakåt. I startläget finns inget att gå
            // tillbaka till, och då visas ingen pil.
            if canGoBack {
                SongIconButton(label: "Tillbaka") {
                    TRHaptics.selection()
                    goBack()
                } icon: {
                    TRSongIcon.back(colors.ink)
                }
            }
            Spacer(minLength: 0)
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

    /// Sant när det finns ett steg bakåt: en annan sida, eller ett läge
    /// efter startläget.
    private var canGoBack: Bool {
        page != .main || mode != .idle
    }

    /// Ett steg bakåt. Står en annan sida framme går den tillbaka till
    /// huvudsidan; står Låt hittad eller något av lägena efter den framme
    /// går den tillbaka till startläget, där en ny lyssning kan startas.
    private func goBack() {
        if page != .main {
            page = .main
            return
        }
        saved = nil
        if recognizer.isRunning {
            recognizer.cancel()
        } else {
            recognizer.reset()
        }
    }

    // MARK: - Sidorna

    @ViewBuilder
    private var content: some View {
        switch page {
        case .main: mainPage
        case .history: historyPage
        case .permission: permissionPage
        case .noSubscription: noSubscriptionPage
        case .playlist: playlistPage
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

    // MARK: - 01 vilande

    private var idleView: some View {
        let colors = TRSongColors.of(scheme)
        return VStack(spacing: 0) {
            status(colors.accent, "Redo att lyssna", animated: false)
            SongRecognitionRing(mode: .idle) {
                TRSongBars(height: 56, color: colors.accent)
            }
            .ringStartsListening(recognize)
            title("Vilken låt spelas?")
            subtitle("Tryck för att känna igen musiken.")
            VStack(spacing: 10) {
                // Lyssningen startas med ett tryck på ringen (Fredriks
                // beslut, direktiv 67). På knappens plats under ringen
                // ligger nu vägen till spellistan, i samma knappstil och
                // med bara ikonen. Etiketten är för skärmläsaren.
                SongButton(action: {
                    TRHaptics.selection()
                    page = .playlist
                }) {
                    TRSongIcon.listPlay(colors.buttonInk)
                }
                .accessibilityLabel("Spellista")
                historyLink
            }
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
            .ringStartsListening(recognize)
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
            }
        }
    }

    // MARK: - 03 låt hittad

    @ViewBuilder
    private var hitView: some View {
        if let song = recognizer.song {
            let colors = TRSongColors.of(scheme)
            let inPlaylist = ownList ? local.contains(song) : playlist.contains(song)
            VStack(spacing: 0) {
                status(colors.accent, "Låt hittad", animated: false)
                SongRecognitionRing(mode: .hit, cover: true) { cover(song) }
                    .ringStartsListening(recognize)
                // En rad var: får den inte plats rullar den, titeln först.
                rollingTitle(song.title)
                rollingSubtitle(song.artist)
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
                    .ringStartsListening(recognize)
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
                SongButton(action: {
                    TRHaptics.selection()
                    page = .playlist
                }) {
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
            .ringStartsListening(recognize)
            message(recognizer.message
                    ?? "Ingen låt hittades. Prova igen när musiken hörs tydligare.")
            VStack(spacing: 10) {
                SongButton(action: recognize) {
                    TRSongIcon.retry(colors.buttonInk)
                    Text("Försök igen")
                }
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
            .ringStartsListening(recognize)
            message(recognizer.message
                    ?? "Appen kunde inte nå Shazam. Kontrollera att telefonen har internet.")
            VStack(spacing: 10) {
                SongButton(action: recognize) {
                    TRSongIcon.retry(colors.buttonInk)
                    Text("Försök igen")
                }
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
                // En rad var, klippt med … i slutet.
                title(song.title)
                    .lineLimit(1)
                Text(song.artist)
                    .font(TRSongFont.regular(16))
                    .foregroundStyle(colors.muted)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(maxWidth: .infinity)
                    .padding(.bottom, 8)
            }
            Spacer().frame(height: 20)
            // Två vägar vidare: Apple Music, eller appens egen spellista.
            // Valet visas varje gång, så länge Apple Music inte är tillåtet.
            VStack(spacing: 10) {
                SongButton(action: { Task { await allowAppleMusic() } }) {
                    TRSongIcon.notes(colors.buttonInk)
                    Text("Tillåt Apple Music")
                }
                SongButton(kind: .secondary, action: {
                    TRHaptics.selection()
                    guard let song else { return }
                    saveInApp(song)
                }) {
                    TRSongIcon.plus(colors.ink)
                    Text("Spara i appen")
                }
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

    // MARK: - 12 spellistan och 13 tom spellista

    /// Facits `V.pl`. Tom spellista är facits egen gren i samma funktion
    /// och visas som läge 13.
    @ViewBuilder
    private var playlistPage: some View {
        if !ownList, !playlist.tracksLoaded {
            // Medan spellistan läses visas ingetdera läget, så att tomma
            // listan inte blinkar förbi innan låtarna kommit. Den egna
            // spellistan ligger på telefonen och behöver ingen läsning.
            Color.clear.frame(height: 1)
        } else if shownTracks.isEmpty {
            emptyPlaylistView
        } else {
            filledPlaylistView
        }
    }

    private var filledPlaylistView: some View {
        let colors = TRSongColors.of(scheme)
        let tracks = shownTracks
        // Facit: `const c = S.playing || S.pl[0]`. Omslaget i ringen är
        // låten som spelas, annars första låten.
        let shown = nowCurrent(tracks) ?? tracks[0]
        let playing = nowID != nil && !nowPaused
        return VStack(spacing: 0) {
            SongRecognitionRing(mode: playing ? .hit : .idle,
                                cover: shown.artworkURL != nil) {
                if let url = shown.artworkURL {
                    AsyncImage(url: url) { image in
                        image.resizable().scaledToFill()
                    } placeholder: {
                        TRSongBars(height: 56, color: colors.accent)
                    }
                } else {
                    TRSongBars(height: 56, color: colors.accent)
                }
            }
            // Låten som spelas, annars första låten i listan. Samma stil
            // och samma rullning som titeln och artisten på Låt hittad.
            rollingTitle(shown.title)
            rollingSubtitle(shown.artist)
            SongButton(action: playAll) {
                TRSongIcon.play(colors.buttonInk)
                Text("Spela alla")
            }
            // Gick uppspelningen inte syns det här i skärmens dämpade
            // textstil. Läge 14 visas inte för ett sådant fel.
            if let text = nowTrouble {
                Text(text)
                    .font(TRSongFont.regular(15))
                    .foregroundStyle(colors.muted)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 14)
                    .frame(maxWidth: .infinity)
            }
            // Facits `.sh` med `h2 { font-size: 20px }`.
            Text("Sparade låtar")
                .font(TRSongFont.bold(20))
                .foregroundStyle(colors.ink)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 2)
                .padding(.top, 16)
                .padding(.bottom, 10)
            VStack(spacing: 8) {
                ForEach(tracks) { track in
                    playlistRow(track)
                }
            }
            // Facits `<div style="height:18px">`.
            Spacer().frame(height: 18)
            // Samma sak här: bara när spellistan i Apple Music används.
            if !ownList {
                SongButton(kind: .secondary, action: { open(playlist.playlistURL) }) {
                    TRSongIcon.external(colors.ink)
                    Text("Öppna i Apple Music")
                }
            }
        }
    }

    /// Facits tomma gren i `V.pl`: läge 13.
    private var emptyPlaylistView: some View {
        let colors = TRSongColors.of(scheme)
        return VStack(spacing: 0) {
            SongRecognitionRing(mode: .idle) {
                TRSongIcon.listNote(colors.accent)
            }
            title(MusicPlaylistService.playlistName, size: 30)
                .lineLimit(1)
            // Facit: `<p class="msg" style="margin:6px 0 4px">`.
            Text("Inga sparade låtar än.")
                .font(TRSongFont.medium(18))
                .foregroundStyle(colors.ink)
                .multilineTextAlignment(.center)
                .lineSpacing(18 * 0.38)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 6)
                .padding(.top, 6)
                .padding(.bottom, 4)
                .frame(maxWidth: .infinity)
            subtitle("Känn igen en låt för att börja fylla din spellista.")
            VStack(spacing: 10) {
                SongButton(action: {
                    page = .main
                    recognize()
                }) {
                    TRSongBars(height: 20, color: colors.buttonInk)
                    Text("Känn igen låten")
                }
                // Knappen hör till spellistan i Apple Music och visas bara
                // när det är den som används.
                if !ownList {
                    SongButton(kind: .secondary, action: { open(playlist.playlistURL) }) {
                        TRSongIcon.external(colors.ink)
                        Text("Öppna i Apple Music")
                    }
                }
            }
        }
    }

    /// Facits `.row` i spellistan. Hela raden tar trycket, enligt direktivet:
    /// "tryck på en rad spelar den låten".
    private func playlistRow(_ track: PlaylistTrack) -> some View {
        let colors = TRSongColors.of(scheme)
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        let now = nowID == track.id
        let sounding = now && !nowPaused
        // I den egna spellistan spelas Apples förhandsvisning. Finns ingen
        // för låten visar raden ingen spelknapp.
        let playable = ownList ? preview.canPlay(track.id) : true
        return Button {
            tapRow(track)
        } label: {
            HStack(spacing: 12) {
                artwork(track.artworkURL, side: 52)
                VStack(alignment: .leading, spacing: 0) {
                    Text(track.title)
                        .font(TRSongFont.semibold(16))
                        .foregroundStyle(colors.ink)
                        .lineLimit(1)
                    Text(track.artist)
                        .font(TRSongFont.regular(14))
                        .foregroundStyle(colors.muted)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
                // Varje låt i den egna spellistan kan öppnas i Spotify med
                // en vanlig söklänk. Inget konto och ingen inloggning.
                if ownList, let song = local.song(track.id) {
                    SongIconButton(label: "Öppna \(track.title) i Spotify") {
                        TRHaptics.selection()
                        open(song.spotifyURL)
                    } icon: {
                        TRSongIcon.external(colors.playerInk)
                    }
                }
                // Facit: spelande staplar på raden som spelas, annars
                // spelikonen i PAL.ply.
                Group {
                    if sounding {
                        TRSongBars(height: 22, color: colors.accent, animated: true)
                    } else if playable {
                        TRSongIcon.play(colors.playerInk)
                    }
                }
                .frame(width: 40, height: 40)
            }
            .padding(.leading, 8)
            .padding(.trailing, 10)
            .padding(.vertical, 8)
            .background { rowSurface(shape, marked: now) }
            .contentShape(shape)
        }
        .buttonStyle(SongPressStyle())
        .disabled(!playable)
        .accessibilityLabel(sounding ? "Pausa \(track.title)" : "Spela \(track.title)")
    }

    /// Facit: `.row` har kantlinjen `--line`, och `.row.now` byter till en
    /// grön stapel längs vänstra kanten plus en grön kantlinje.
    @ViewBuilder
    private func rowSurface(_ shape: RoundedRectangle, marked: Bool) -> some View {
        let colors = TRSongColors.of(scheme)
        shape
            .fill(colors.card)
            .overlay(alignment: .leading) {
                if marked {
                    // `inset 3px 0 0 var(--g)`: en grön stapel längs
                    // vänstra kanten, klippt mot radens hörn.
                    colors.accent.frame(width: 3)
                }
            }
            .clipShape(shape)
            .overlay {
                shape.strokeBorder(marked ? colors.accent.opacity(0.3) : colors.line,
                                   lineWidth: 1)
            }
    }

    /// Facits `.mini`: minispelaren över flikraden.
    private func miniPlayer(_ song: PlaylistTrack) -> some View {
        let colors = TRSongColors.of(scheme)
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        return HStack(spacing: 12) {
            artwork(song.artworkURL, side: 46)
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
            SongIconButton(label: nowPaused ? "Spela" : "Pausa") {
                TRHaptics.selection()
                togglePlay()
            } icon: {
                if nowPaused {
                    TRSongIcon.play(colors.playerInk)
                } else {
                    TRSongIcon.pause(colors.playerInk)
                }
            }
            SongIconButton(label: "Nästa") {
                TRHaptics.selection()
                playNext()
            } icon: {
                TRSongIcon.next(colors.playerInk)
            }
        }
        .padding(.leading, 8)
        .padding(.trailing, 12)
        .padding(.vertical, 8)
        .background {
            shape
                .fill(colors.mini)
                .overlay { shape.strokeBorder(colors.accent.opacity(0.3), lineWidth: 1) }
                // `0 -6px 20px rgba(0,0,0,.35)`: CSS-oskärpa är ungefär
                // dubbla SwiftUIs radie.
                .shadow(color: .black.opacity(0.35), radius: 10, y: -6)
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 8)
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

    private func title(_ text: String, top: CGFloat = 14,
                       size: CGFloat = 26) -> some View {
        Text(text)
            .font(TRSongFont.bold(size))
            // Facits `.t1 { letter-spacing: -.01em }`.
            .tracking(-size * 0.01)
            .foregroundStyle(TRSongColors.of(scheme).ink)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity)
            .padding(.top, top)
            .padding(.bottom, 2)
    }

    /// Låtens titel under ringen: samma stil som `title`, men på en rad som
    /// rullar när den inte får plats. Index 0, alltså den som rullar först.
    private func rollingTitle(_ text: String) -> some View {
        TRRollingLine(index: 0, turn: rollTurn, alignment: .center) {
            Text(text)
                .font(TRSongFont.bold(26))
                // Facits `.t1 { letter-spacing: -.01em }`.
                .tracking(-0.26)
                .foregroundStyle(TRSongColors.of(scheme).ink)
        }
        .padding(.top, 14)
        .padding(.bottom, 2)
    }

    /// Artisten under titeln: samma stil som `subtitle`, på en rullande rad.
    /// Index 1, alltså den som rullar efter titeln.
    private func rollingSubtitle(_ text: String) -> some View {
        TRRollingLine(index: 1, turn: rollTurn, alignment: .center) {
            Text(text)
                .font(TRSongFont.regular(16))
                .foregroundStyle(TRSongColors.of(scheme).muted)
        }
        .padding(.bottom, 18)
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
        artwork(song.artworkURL, side: 52)
    }

    private func artwork(_ url: URL?, side: CGFloat) -> some View {
        let colors = TRSongColors.of(scheme)
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        return shape
            .fill(colors.glass)
            .overlay {
                if let url {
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
            .frame(width: side, height: side)
            .accessibilityHidden(true)
    }

    // MARK: - Handlingarna

    /// Den stora knappen. Lyssningen hör till den här skärmen: lämnar
    /// användaren den stängs den av (Fredriks beslut, direktiv 66).
    private func recognize() {
        TRHaptics.selection()
        saved = nil
        center.tapListen(on: .screen)
    }

    private func add(_ song: RecognizedSong) {
        TRHaptics.selection()
        guard playlist.access == .ready else {
            // Utan tillstånd eller prenumeration får användaren välja:
            // tillåta Apple Music eller spara i appens egen spellista.
            page = .permission
            return
        }
        Task { await store(song) }
    }

    /// Låten sparas i appens egen spellista på telefonen, och läge 04 visas
    /// som vanligt.
    private func saveInApp(_ song: RecognizedSong) {
        // Inget besked ska stå kvar om Apple Music när låten sparas i appen.
        playlist.clearMessage()
        local.add(song)
        saved = song
        page = .main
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
        if playlist.access == .ready {
            if let song = recognizer.song { await store(song) } else { page = .main }
            return
        }
        // Ja till Apple Music men ingen prenumeration: läge 14. Ingenting
        // sparas i appen då.
        if playlist.access == .noSubscription {
            page = .noSubscription
            return
        }
        // Nej till Apple Music: låten sparas i appens egen spellista.
        if let song = recognizer.song {
            saveInApp(song)
        } else {
            page = .main
        }
    }

    /// Facits `playall`.
    private func playAll() {
        TRHaptics.selection()
        if ownList {
            // Den egna spellistan spelar Apples förhandsvisningar. Låtar
            // utan förhandsvisning hoppas över.
            Task { await preview.playAll(local.songs) }
            return
        }
        guard playbackAllowed() else { return }
        Task { await playback.playAll(playlist.items) }
    }

    /// Facits `play` på en rad: spelar låten, eller pausar den som spelas.
    private func tapRow(_ track: PlaylistTrack) {
        TRHaptics.selection()
        if ownList {
            Task { await preview.tap(track.id, in: local.songs) }
            return
        }
        guard playbackAllowed() else { return }
        Task { await playback.tap(track.id, in: playlist.items) }
    }

    /// Minispelarens paus och spela.
    private func togglePlay() {
        if ownList {
            Task { await preview.togglePause() }
            return
        }
        Task { await playback.togglePause() }
    }

    /// Minispelarens nästa.
    private func playNext() {
        if ownList {
            Task { await preview.next() }
            return
        }
        Task { await playback.next() }
    }

    /// Kontrollen för uppspelningen i Apple Music. Används bara när den
    /// spellistan är i bruk, alltså när tillstånd och prenumeration finns.
    /// Har läget ändrats sedan skärmen lästes av visas läge 14 eller 09.
    private func playbackAllowed() -> Bool {
        switch playlist.access {
        case .noSubscription:
            page = .noSubscription
            return false
        case .notDetermined, .denied:
            page = .permission
            return false
        case .ready:
            return true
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
private extension View {
    /// Trycket på ringen startar lyssningen, och avbryter en som pågår
    /// (Fredriks beslut, direktiv 67).
    ///
    /// Ringen ritas exakt som förut: `onTapGesture` lägger ingenting till
    /// utseendet. Träffytan är ringens egen cirkel, så att hela skivan går
    /// att trycka på och inte bara de målade strecken.
    ///
    /// Etiketten är den som stod på knappen som togs bort i samma direktiv.
    /// Utan den gick lyssningen inte att starta med skärmläsaren, eftersom
    /// knappen var den enda vägen.
    func ringStartsListening(_ action: @escaping () -> Void) -> some View {
        contentShape(Circle())
            .onTapGesture(perform: action)
            .accessibilityElement(children: .ignore)
            .accessibilityAddTraits(.isButton)
            .accessibilityLabel("Känn igen låten")
    }
}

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
