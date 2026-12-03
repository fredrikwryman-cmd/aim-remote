import SwiftUI

// ===========================================================================
// TILLFÄLLIGT TESTGRÄNSSNITT
//
// Den här skärmen finns bara för att Fredrik ska kunna prova musikfunktionen
// på telefonen. Den är inte designad: den lånar appens färger, typografi och
// kort, men layouten är min och ska ersättas av Fredriks egen design. Hela
// filen, och raden "Testa låtigenkänning" i Inställningar, tas bort när den
// riktiga knappen och de riktiga skärmarna finns.
// ===========================================================================

@MainActor
struct MusicTestScreen: View {
    @ObservedObject var center: MusicCenter
    // Delarna observeras var för sig: en ObservableObject skickar inte
    // vidare ändringar i en annan, så utan de här raderna skulle skärmen
    // inte ritas om när igenkänningen eller lyssningsläget ändrar läge.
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
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        let colors = TR.Colors.of(scheme)
        ZStack {
            colors.background
            ScrollView {
                VStack(spacing: 18) {
                    recognition
                    if listening.isAsking { question }
                    listeningSection
                    historySection
                    playlistSection
                }
                .padding(.horizontal, TR.Size.sidePadding)
                .padding(.bottom, 28)
            }
        }
        .overlay(alignment: .top) { bar }
        .onChange(of: scenePhase) { phase in
            // Steg 4: läget stängs när appen går i bakgrunden.
            if phase != .active { center.leftForeground() }
        }
        .task { await playlist.refresh() }
        .onDisappear { center.leftForeground() }
    }

    // MARK: - Toppfältet

    private var bar: some View {
        let colors = TR.Colors.of(scheme)
        return HStack(spacing: 12) {
            Text("Låtigenkänning")
                .font(TR.Font.deviceTitle)
                .trLabelScaling()
                .foregroundStyle(colors.textPrimary)
            Spacer(minLength: 0)
            Button {
                TRHaptics.selection()
                onClose()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(colors.textPrimary)
                    .frame(width: TR.Size.iconButton, height: TR.Size.iconButton)
                    .contentShape(Rectangle())
            }
            .buttonStyle(TRPressStyle())
            .accessibilityLabel("Stäng")
        }
        .padding(.horizontal, TR.Size.sidePadding)
        .frame(height: 52)
        .background(colors.background.opacity(0.98))
    }

    // MARK: - Steg 2: känn igen en låt

    private var recognition: some View {
        let colors = TR.Colors.of(scheme)
        return VStack(spacing: 14) {
            if recognizer.isRunning {
                HStack(spacing: 10) {
                    ProgressView()
                    Text("Lyssnar … håll telefonen mot musiken")
                        .font(TR.Font.body)
                        .trLabelScaling()
                        .foregroundStyle(colors.textPrimary)
                }
                Button("Avbryt") { recognizer.cancel() }
                    .font(TR.Font.button)
                    .foregroundStyle(colors.textSecondary)
            } else {
                TRPrimaryButton(title: "Känn igen låten") {
                    TRHaptics.selection()
                    recognizer.start()
                }
            }

            if let text = recognizer.message {
                Text(text)
                    .font(TR.Font.caption)
                    .foregroundStyle(colors.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .multilineTextAlignment(.center)
            }

            // TILLFÄLLIGT (direktiv 43). Den exakta felkoden och vilken väg
            // som kördes, i liten text under beskedet. Tas bort med skärmen.
            if let detail = recognizer.diagnosis {
                Text(detail)
                    .font(.system(size: 11, weight: .regular, design: .monospaced))
                    .foregroundStyle(colors.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .multilineTextAlignment(.center)
                    .textSelection(.enabled)
            }
            if let route = recognizer.route {
                Text(route)
                    .font(.system(size: 11, weight: .regular, design: .monospaced))
                    .foregroundStyle(colors.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .multilineTextAlignment(.center)
                    .textSelection(.enabled)
            }

            if let song = recognizer.song {
                result(song)
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity)
        .trCard()
        .padding(.top, 60)
    }

    private func result(_ song: RecognizedSong) -> some View {
        let colors = TR.Colors.of(scheme)
        return HStack(spacing: 14) {
            artwork(song.artworkURL, side: 64)
            VStack(alignment: .leading, spacing: 4) {
                Text(song.title)
                    .font(TR.Font.button)
                    .trLabelScaling()
                    .foregroundStyle(colors.textPrimary)
                    .lineLimit(2)
                Text(song.artist)
                    .font(TR.Font.caption)
                    .foregroundStyle(colors.textSecondary)
                    .lineLimit(1)
                if let url = song.appleMusicURL {
                    Link("Öppna i Apple Music", destination: url)
                        .font(TR.Font.caption)
                        .foregroundStyle(colors.accentText)
                }
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - Steg 4: lyssningsläget

    private var question: some View {
        let colors = TR.Colors.of(scheme)
        return VStack(spacing: 12) {
            Text("Det spelas musik. Vill du veta vilken låt det är?")
                .font(TR.Font.body)
                .trLabelScaling()
                .foregroundStyle(colors.textPrimary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 12) {
                Button("Nej tack") { listening.decline() }
                    .font(TR.Font.button)
                    .foregroundStyle(colors.textSecondary)
                    .frame(maxWidth: .infinity)
                    .frame(height: TR.Size.primaryButton)
                TRPrimaryButton(title: "Ja") {
                    TRHaptics.selection()
                    listening.accept()
                }
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity)
        .trCard()
    }

    private var listeningSection: some View {
        let colors = TR.Colors.of(scheme)
        let on = listening.isOn
        return VStack(spacing: 0) {
            SettingsRow(
                icon: "waveform",
                title: "Lyssningsläge",
                showsChevron: false,
                accessory: {
                    Toggle("Lyssningsläge", isOn: Binding(
                        get: { on },
                        set: { wanted in
                            if wanted { listening.turnOn() }
                            else { listening.turnOff() }
                        }
                    ))
                    .labelsHidden()
                    .tint(colors.accent)
                }
            )
            if on {
                TRDivider()
                HStack(spacing: 10) {
                    Circle()
                        .fill(colors.accent)
                        .frame(width: TR.Size.statusDot, height: TR.Size.statusDot)
                    Text("Lyssningsläget är på. Mikrofonen är i gång.")
                        .font(TR.Font.caption)
                        .foregroundStyle(colors.textPrimary)
                    Spacer(minLength: 0)
                    Text(String(format: "%.0f %%", listening.confidence * 100))
                        .font(TR.Font.caption)
                        .foregroundStyle(colors.textSecondary)
                        .accessibilityLabel("Säkerhet \(Int(listening.confidence * 100)) procent")
                }
                .padding(.horizontal, TR.Size.rowPadding)
                .padding(.vertical, 12)
            }
            if let text = listening.message {
                TRDivider()
                Text(text)
                    .font(TR.Font.caption)
                    .foregroundStyle(colors.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, TR.Size.rowPadding)
                    .padding(.vertical, 12)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .trCard()
    }

    // MARK: - Steg 3: historik och favoriter

    private var historySection: some View {
        let colors = TR.Colors.of(scheme)
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Historik")
                    .font(TR.Font.button)
                    .foregroundStyle(colors.textPrimary)
                Spacer(minLength: 0)
                if !history.songs.isEmpty {
                    Button("Rensa allt") { history.clear() }
                        .font(TR.Font.caption)
                        .foregroundStyle(colors.danger)
                }
            }
            .padding(.horizontal, 4)

            if history.songs.isEmpty {
                Text("Inga låtar ännu.")
                    .font(TR.Font.caption)
                    .foregroundStyle(colors.textSecondary)
                    .padding(.horizontal, 4)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(history.songs.enumerated()), id: \.element.id) { index, song in
                        if index > 0 { TRDivider() }
                        historyRow(song)
                    }
                }
                .trCard()
            }
        }
    }

    private func historyRow(_ song: RecognizedSong) -> some View {
        let colors = TR.Colors.of(scheme)
        return HStack(spacing: 12) {
            artwork(song.artworkURL, side: 40)
            VStack(alignment: .leading, spacing: 2) {
                Text(song.title)
                    .font(TR.Font.body)
                    .trLabelScaling()
                    .foregroundStyle(colors.textPrimary)
                    .lineLimit(1)
                Text(song.artist)
                    .font(TR.Font.caption)
                    .foregroundStyle(colors.textSecondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            Button {
                history.toggleFavorite(song.id)
            } label: {
                Image(systemName: song.isFavorite ? "star.fill" : "star")
                    .font(.system(size: 17))
                    .foregroundStyle(song.isFavorite ? colors.accentText : colors.textSecondary)
                    .frame(width: 34, height: 34)
                    .contentShape(Rectangle())
            }
            .buttonStyle(TRPressStyle())
            .accessibilityLabel(song.isFavorite ? "Ta bort favoritmarkering" : "Markera som favorit")
            Button {
                history.remove(song.id)
            } label: {
                Image(systemName: "trash")
                    .font(.system(size: 16))
                    .foregroundStyle(colors.textSecondary)
                    .frame(width: 34, height: 34)
                    .contentShape(Rectangle())
            }
            .buttonStyle(TRPressStyle())
            .accessibilityLabel("Ta bort \(song.title)")
        }
        .padding(.horizontal, 14)
        .frame(height: TR.Size.settingsRow)
    }

    // MARK: - Steg 5: spellistan och förslagen

    @ViewBuilder
    private var playlistSection: some View {
        let colors = TR.Colors.of(scheme)
        switch playlist.access {
        case .notDetermined:
            VStack(spacing: 12) {
                Text("Spara låtarna i en spellista i Apple Music.")
                    .font(TR.Font.caption)
                    .foregroundStyle(colors.textSecondary)
                    .multilineTextAlignment(.center)
                TRPrimaryButton(title: "Tillåt Apple Music") {
                    Task { await playlist.requestAccess() }
                }
            }
            .padding(18)
            .frame(maxWidth: .infinity)
            .trCard()

        case .denied, .noSubscription:
            // Saknas tillstånd eller abonnemang visas den här delen inte.
            EmptyView()

        case .ready:
            VStack(alignment: .leading, spacing: 10) {
                Text("Spellistan \(MusicPlaylistService.playlistName)")
                    .font(TR.Font.button)
                    .foregroundStyle(colors.textPrimary)
                    .padding(.horizontal, 4)

                HStack(spacing: 12) {
                    Button("Uppdatera spellistan") {
                        Task { await center.updatePlaylist() }
                    }
                    .font(TR.Font.button)
                    .foregroundStyle(colors.accentText)
                    Spacer(minLength: 0)
                    Button("Hämta förslag") {
                        Task { await center.loadSuggestions() }
                    }
                    .font(TR.Font.button)
                    .foregroundStyle(colors.accentText)
                }
                .padding(.horizontal, 4)
                .disabled(playlist.busy)

                if playlist.busy {
                    ProgressView().padding(.horizontal, 4)
                }
                if let text = playlist.message {
                    Text(text)
                        .font(TR.Font.caption)
                        .foregroundStyle(colors.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 4)
                }
                if !playlist.inPlaylist.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(Array(playlist.inPlaylist.enumerated()), id: \.offset) { _, line in
                            Text(line)
                                .font(TR.Font.caption)
                                .foregroundStyle(colors.textPrimary)
                                .lineLimit(1)
                        }
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .trCard()
                }
                if !playlist.suggestions.isEmpty {
                    Text("Förslag")
                        .font(TR.Font.button)
                        .foregroundStyle(colors.textPrimary)
                        .padding(.horizontal, 4)
                        .padding(.top, 6)
                    VStack(spacing: 0) {
                        ForEach(Array(playlist.suggestions.enumerated()), id: \.element.id) { index, item in
                            if index > 0 { TRDivider() }
                            suggestionRow(item)
                        }
                    }
                    .trCard()
                }
            }
        }
    }

    private func suggestionRow(_ item: SongSuggestion) -> some View {
        let colors = TR.Colors.of(scheme)
        return HStack(spacing: 12) {
            artwork(item.artworkURL, side: 40)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title)
                    .font(TR.Font.body)
                    .trLabelScaling()
                    .foregroundStyle(colors.textPrimary)
                    .lineLimit(1)
                Text("\(item.artist) · \(item.reason)")
                    .font(TR.Font.caption)
                    .foregroundStyle(colors.textSecondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            Button {
                Task { await playlist.accept(item) }
            } label: {
                Image(systemName: "plus.circle.fill")
                    .font(.system(size: 20))
                    .foregroundStyle(colors.accentText)
                    .frame(width: 34, height: 34)
                    .contentShape(Rectangle())
            }
            .buttonStyle(TRPressStyle())
            .accessibilityLabel("Lägg \(item.title) i spellistan")
            Button {
                playlist.dismiss(item)
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 15))
                    .foregroundStyle(colors.textSecondary)
                    .frame(width: 34, height: 34)
                    .contentShape(Rectangle())
            }
            .buttonStyle(TRPressStyle())
            .accessibilityLabel("Dölj \(item.title)")
        }
        .padding(.horizontal, 14)
        .frame(height: TR.Size.settingsRow)
    }

    // MARK: - Delar

    private func artwork(_ url: URL?, side: CGFloat) -> some View {
        let colors = TR.Colors.of(scheme)
        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
        return shape
            .fill(colors.surface)
            .overlay {
                if let url {
                    AsyncImage(url: url) { image in
                        image.resizable().scaledToFill()
                    } placeholder: {
                        Color.clear
                    }
                } else {
                    Image(systemName: "music.note")
                        .font(.system(size: side * 0.4))
                        .foregroundStyle(colors.textSecondary)
                }
            }
            .clipShape(shape)
            .frame(width: side, height: side)
            .accessibilityHidden(true)
    }
}
