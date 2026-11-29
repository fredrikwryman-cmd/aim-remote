import AiMCore
import SwiftUI

// Bladmenyerna ur SPEC §4, sidan "TR Remote V2 Bladmenyer".
//
// Byggda direkt mot TVConnection, som är oförändrad. Inget i fjärrlogiken,
// parkopplingen eller nyckelringen rörs: menyerna anropar samma metoder som
// v1-panelerna gjorde.

/// Sifferpanelen: 3 x 4, tangenter 64 höga, sista raden Tillbaka · 0 · OK.
struct TRV2NumberSheet: View {
    @ObservedObject var connection: TVConnection
    var onClose: () -> Void

    private let digits: [[TVKey]] = [
        [.one, .two, .three],
        [.four, .five, .six],
        [.seven, .eight, .nine]
    ]

    var body: some View {
        TRSheet(title: "Sifferpanel", onClose: onClose) {
            VStack(spacing: 10) {
                ForEach(Array(digits.enumerated()), id: \.offset) { _, row in
                    HStack(spacing: 10) {
                        ForEach(row, id: \.rawValue) { key in
                            TRV2Key(height: 64, enabled: connection.ready) {
                                connection.press(key)
                            } label: {
                                Text(Self.label(key))
                                    .font(TRV2.Font.ok)
                            }
                        }
                    }
                }
                HStack(spacing: 10) {
                    TRV2Key(symbol: "chevron.backward", height: 64,
                          enabled: connection.ready) { connection.press(.back) }
                        .accessibilityLabel("Tillbaka")
                    TRV2Key(height: 64, enabled: connection.ready) {
                        connection.press(.zero)
                    } label: {
                        Text("0").font(TRV2.Font.ok)
                    }
                    TRPrimaryKey(title: "OK", height: 64,
                                 enabled: connection.ready) { connection.press(.ok) }
                }
            }
        }
    }

    private static func label(_ key: TVKey) -> String {
        switch key {
        case .zero: return "0"
        case .one: return "1"
        case .two: return "2"
        case .three: return "3"
        case .four: return "4"
        case .five: return "5"
        case .six: return "6"
        case .seven: return "7"
        case .eight: return "8"
        case .nine: return "9"
        default: return ""
        }
    }
}

/// Tangentbordet: fält, Radera på TV och Skicka text.
struct TRV2KeyboardSheet: View {
    @ObservedObject var connection: TVConnection
    var onClose: () -> Void

    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        TRSheet(title: "Tangentbord", onClose: onClose) {
            VStack(spacing: 12) {
                TextField("Skriv till TV:n", text: $text)
                    .font(TRV2.Font.row)
                    .foregroundStyle(TRV2.Color.text)
                    .focused($focused)
                    .submitLabel(.send)
                    .onSubmit(send)
                    .padding(.horizontal, 14)
                    .frame(height: 54)
                    .background(TRV2.Color.field,
                                in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.06), lineWidth: 1)
                    }

                HStack(spacing: 10) {
                    TRV2Key(symbol: "delete.left", height: 50, pill: true,
                          enabled: connection.ready) { connection.press(.delete) }
                        .accessibilityLabel("Radera på TV")
                    TRPrimaryKey(title: "Skicka text", height: 50,
                                 enabled: connection.ready && !text.isEmpty, onPress: send)
                }

                Text("Textinmatning stöds inte av alla TV-appar. Öppna ett textfält på "
                    + "TV:n först.")
                    .font(TRV2.Font.caption)
                    .lineSpacing(TRV2.Font.captionLine)
                    .foregroundStyle(TRV2.Color.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .onAppear { focused = true }
    }

    private func send() {
        guard !text.isEmpty else { return }
        if connection.sendText(text) { text = "" }
    }
}

/// Rösten: en grön knapp 120 som stoppar, med en ring som visar tiden kvar
/// av 15 sekunder.
struct TRV2VoiceSheet: View {
    @ObservedObject var connection: TVConnection
    var onClose: () -> Void

    /// Hur länge en röstsession får vara, enligt facit.
    private static let limit: Double = 15

    @State private var elapsed: Double = 0
    @State private var ticker: Task<Void, Never>?

    var body: some View {
        TRSheet(title: "Röst", onClose: onClose) {
            VStack(spacing: 16) {
                ZStack {
                    Circle()
                        .stroke(Color.white.opacity(0.08), lineWidth: 6)
                    Circle()
                        .trim(from: 0, to: remaining)
                        .stroke(TRV2.Color.accent,
                                style: StrokeStyle(lineWidth: 6, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    Button {
                        Task { await connection.toggleVoice() }
                    } label: {
                        ZStack {
                            TRSurface(shape: Circle(),
                                      pressed: false,
                                      isPrimary: connection.recording)
                            Image(systemName: connection.recording ? "stop.fill" : "mic.fill")
                                .font(.system(size: 34, weight: .semibold))
                                .foregroundStyle(connection.recording
                                                 ? Color.black.opacity(0.88)
                                                 : TRV2.Color.text)
                        }
                        .frame(width: 120, height: 120)
                    }
                    .buttonStyle(.plain)
                    .disabled(!connection.ready)
                }
                .frame(width: 148, height: 148)
                .animation(TRV2.Motion.status, value: connection.recording)

                Text(connection.recording
                     ? String(format: "%.0f sekunder kvar", max(Self.limit - elapsed, 0))
                     : "Tryck och tala. TV:n avgör vad den gör med rösten.")
                    .font(TRV2.Font.caption)
                    .foregroundStyle(TRV2.Color.textMuted)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
        }
        .onChange(of: connection.recording) { recording in
            ticker?.cancel()
            elapsed = 0
            guard recording else { return }
            ticker = Task { @MainActor in
                while !Task.isCancelled, elapsed < Self.limit {
                    try? await Task.sleep(nanoseconds: 200_000_000)
                    elapsed += 0.2
                }
            }
        }
        .onDisappear { ticker?.cancel() }
    }

    private var remaining: Double {
        guard connection.recording else { return 1 }
        return max(1 - elapsed / Self.limit, 0)
    }
}

/// Mer: TV-inställningar och Guide.
///
/// Appar och Ingång står med i facit men läggs till först när de verifierats
/// på TCL 43P635, och visas därför inte. Samma regel som "funktioner som
/// inte fungerar visas inte".
struct TRV2MoreSheet: View {
    @ObservedObject var connection: TVConnection
    /// Mediaraden flyttar hit på de minsta skärmarna.
    var includeMedia: Bool
    var onClose: () -> Void

    var body: some View {
        TRSheet(title: "Mer", onClose: onClose) {
            VStack(spacing: 12) {
                if includeMedia {
                    HStack(spacing: 8) {
                        TRV2Key(symbol: "backward", height: 50, pill: true,
                              enabled: connection.ready) { connection.press(.rewind) }
                            .accessibilityLabel("Spola bakåt")
                        TRV2Key(symbol: "play", height: 50, pill: true,
                              enabled: connection.ready) { connection.press(.play) }
                            .accessibilityLabel("Spela")
                        TRV2Key(symbol: "pause", height: 50, pill: true,
                              enabled: connection.ready) { connection.press(.pause) }
                            .accessibilityLabel("Pausa")
                        TRV2Key(symbol: "forward", height: 50, pill: true,
                              enabled: connection.ready) { connection.press(.fastForward) }
                            .accessibilityLabel("Spola framåt")
                    }
                }
                TRListGroup {
                    TRRow(symbol: "gearshape", label: "TV-inställningar") {
                        connection.press(.settings)
                    }
                    TRRow(symbol: "list.bullet.rectangle", label: "Guide") {
                        connection.press(.guide)
                    }
                }
                Text("Appar och Ingång läggs till när de har provats på TV:n.")
                    .font(TRV2.Font.caption)
                    .foregroundStyle(TRV2.Color.textTertiary)
            }
        }
    }
}

/// Välj TV, och koden när TV:n begär parkoppling.
struct TRV2ChooseTVSheet: View {
    @ObservedObject var connection: TVConnection
    var onClose: () -> Void

    @State private var code = ""

    var body: some View {
        TRSheet(title: connection.needsCode ? "Ange koden" : "Välj din TV",
                onClose: onClose) {
            VStack(spacing: 14) {
                if connection.needsCode {
                    Text("Koden visas på TV:n. Sex tecken: siffrorna 0–9 och "
                        + "bokstäverna A–F.")
                        .font(TRV2.Font.body)
                        .lineSpacing(TRV2.Font.bodyLine)
                        .foregroundStyle(TRV2.Color.textMuted)
                        .fixedSize(horizontal: false, vertical: true)
                    TextField("", text: $code)
                        .font(TRV2.Font.screenTitle)
                        .multilineTextAlignment(.center)
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                        .foregroundStyle(TRV2.Color.text)
                        .frame(height: 58)
                        .background(TRV2.Color.field,
                                    in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay {
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .strokeBorder(TRV2.Color.accent.opacity(0.7), lineWidth: 1)
                                .shadow(color: TRV2.Color.accent.opacity(0.4), radius: 8)
                        }
                    TRPrimaryKey(title: "Skicka koden",
                                 enabled: code.count == 6) {
                        connection.submit(code: code)
                        code = ""
                    }
                } else {
                    if connection.savedTVs.isEmpty {
                        Text("Ingen TV är sparad än. Sök efter din TV och parkoppla den.")
                            .font(TRV2.Font.body)
                            .foregroundStyle(TRV2.Color.textMuted)
                    } else {
                        TRListGroup {
                            ForEach(connection.savedTVs) { tv in
                                TRRow(symbol: "tv",
                                      label: tv.name,
                                      value: tv.id == connection.activeTVID ? "Aktiv" : nil) {
                                    connection.select(tv)
                                    onClose()
                                }
                            }
                        }
                    }
                    TRPrimaryKey(title: "Parkoppla en TV") {
                        connection.connect(pair: true)
                    }
                }

                if let notice = connection.notice {
                    TRBanner(status: .error, title: "Det gick inte", text: notice)
                }
            }
        }
    }
}
