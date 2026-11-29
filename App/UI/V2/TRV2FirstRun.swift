import SwiftUI

// Första start ur designsidan "TR Remote V2 Forsta start".
//
// Tre steg: nätverk, TV, kod. Inga flikar förrän du är ansluten.
//
//  1. Välkomst          kaninen stort, en enda knapp
//  2. Varför nätverket  förklaringen FÖRE iPhones egen fråga
//  3. iPhones fråga     systemrutan, går inte att designa om
//  4. Välj din TV       listan fylls på medan Remote söker
//  5. Ange koden        sex tecken, TV:n visas med koden
//  6. Klart             bekräftelse först när parkopplingen lyckats
//
// Steg 3 är iOS egen ruta. Den visas när Bonjour-sökningen startar, alltså
// när Fortsätt trycks i steg 2. Det är därför förklaringen ligger före:
// man ska veta vad man säger ja till.

struct TRV2FirstRun: View {
    @ObservedObject var connection: TVConnection
    var done: () -> Void

    @StateObject private var discovery = TVDiscovery()
    @State private var step: Step = .welcome
    @State private var code = ""
    @State private var manualAddress = ""
    @State private var showManual = false

    enum Step { case welcome, network, chooseTV, code, ready }

    var body: some View {
        ZStack {
            TRV2.background.ignoresSafeArea()

            Group {
                switch step {
                case .welcome: welcome
                case .network: network
                case .chooseTV: chooseTV
                case .code: codeStep
                case .ready: ready
                }
            }
            .padding(.horizontal, TRV2.Space.margin)
        }
        .preferredColorScheme(.dark)
        // Parkopplingen styr stegen: koden när TV:n begär den, klart när
        // anslutningen faktiskt är uppe. Aldrig en bekräftelse i förväg.
        .onChange(of: connection.needsCode) { needs in
            if needs { step = .code }
        }
        .onChange(of: connection.ready) { isReady in
            if isReady { step = .ready }
        }
        .onDisappear { discovery.stop() }
    }

    // MARK: - 1. Välkomst

    private var welcome: some View {
        VStack(spacing: 0) {
            Spacer()

            TRV2Rabbit(width: 230)

            Spacer().frame(height: 28)

            // Remote i Tap&Talk-stil: appTitle med TECHRABBIT i accent under.
            VStack(spacing: 2) {
                Text("Remote")
                    .font(TRV2.Font.screenTitle)
                    .foregroundStyle(TRV2.Color.text)
                Text("TECHRABBIT")
                    .font(TRV2.Font.brandLabel)
                    .tracking(0.8)
                    .foregroundStyle(TRV2.Color.accent)
            }

            Spacer().frame(height: 14)

            Text("Din TV. Din kontroll.")
                .font(TRV2.Font.cardTitle)
                .foregroundStyle(TRV2.Color.textMuted)

            Spacer()

            TRPrimaryKey(title: "Kom igång") {
                TRHaptics.play(.soft)
                step = .network
            }

            Spacer().frame(height: 16)

            // Det viktigaste löftet står direkt.
            VStack(spacing: 4) {
                Text("Ingen analys, reklam eller prenumeration.")
                Text("Fristående app, inte en officiell TCL-produkt.")
            }
            .font(TRV2.Font.caption)
            .multilineTextAlignment(.center)
            .foregroundStyle(TRV2.Color.textTertiary)

            Spacer().frame(height: 24)
        }
    }

    // MARK: - 2. Varför nätverket behövs

    private var network: some View {
        VStack(alignment: .leading, spacing: 0) {
            stepLabel("Steg 1 av 3")

            Text("Hitta din TV")
                .font(TRV2.Font.screenTitle)
                .foregroundStyle(TRV2.Color.text)

            Spacer().frame(height: 12)

            Text("Remote pratar direkt med TV:n över ditt wifi. För att hitta "
                + "den frågar iPhone om lov att söka i ditt lokala nätverk.")
                .font(TRV2.Font.body)
                .lineSpacing(TRV2.Font.bodyLine)
                .foregroundStyle(TRV2.Color.textMuted)
                .fixedSize(horizontal: false, vertical: true)

            Spacer().frame(height: 22)

            TRListGroup {
                TRRow(symbol: "tv", label: "Bara din TV",
                      value: "Inget annat söks")
                TRRow(symbol: "house", label: "Stannar hemma",
                      value: "Inget till internet")
            }

            Spacer()

            TRPrimaryKey(title: "Fortsätt") {
                TRHaptics.play(.soft)
                // Här kommer iPhones egen fråga: sökningen startar.
                discovery.start()
                step = .chooseTV
            }

            Spacer().frame(height: 24)
        }
    }

    // MARK: - 4. Välj din TV

    private var chooseTV: some View {
        VStack(alignment: .leading, spacing: 0) {
            stepLabel("Steg 2 av 3")

            Text("Välj din TV")
                .font(TRV2.Font.screenTitle)
                .foregroundStyle(TRV2.Color.text)

            Spacer().frame(height: 10)

            Text("Slå på TV:n och se till att den är på samma wifi som telefonen.")
                .font(TRV2.Font.body)
                .lineSpacing(TRV2.Font.bodyLine)
                .foregroundStyle(TRV2.Color.textMuted)
                .fixedSize(horizontal: false, vertical: true)

            Spacer().frame(height: 20)

            HStack(spacing: 8) {
                Text(discovery.devices.isEmpty ? "SÖKER" : "HITTADE")
                    .font(TRV2.Font.label)
                    .tracking(0.6)
                    .foregroundStyle(TRV2.Color.textTertiary)
                if !discovery.devices.isEmpty {
                    Text("Söker fortfarande")
                        .font(TRV2.Font.caption)
                        .foregroundStyle(TRV2.Color.textTertiary)
                }
                Spacer()
                ProgressView().scaleEffect(0.7).tint(TRV2.Color.accent)
            }
            .padding(.leading, 4)

            Spacer().frame(height: 8)

            ScrollView {
                VStack(spacing: 12) {
                    if discovery.devices.isEmpty {
                        // Facit: listan fylls på medan Remote söker.
                        TRBanner(status: .waiting,
                                 title: "Ingen TV hittad än",
                                 text: discovery.message.isEmpty
                                    ? "Remote söker. Är TV:n påslagen och på samma wifi?"
                                    : discovery.message,
                                 secondary: ("Ange adress själv", { showManual = true }))
                    } else {
                        TRListGroup {
                            ForEach(discovery.devices) { device in
                                TRRow(symbol: "tv", label: device.name,
                                      value: device.host) {
                                    pair(host: device.host, name: device.name)
                                }
                            }
                        }
                        Button("Ange adress själv") { showManual = true }
                            .font(TRV2.Font.row)
                            .foregroundStyle(TRV2.Color.textMuted)
                    }

                    if showManual { manual }

                    if let notice = connection.notice {
                        TRBanner(status: .error, title: "Det gick inte", text: notice)
                    }
                }
                .padding(.bottom, 20)
            }
        }
        .padding(.bottom, 12)
    }

    /// Manuell adress som reserv, enligt facit.
    private var manual: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("ADRESS")
                .font(TRV2.Font.label)
                .foregroundStyle(TRV2.Color.textTertiary)
            TextField("192.168.1.20", text: $manualAddress)
                .font(TRV2.Font.row)
                .foregroundStyle(TRV2.Color.text)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .keyboardType(.numbersAndPunctuation)
                .padding(.horizontal, 14)
                .frame(height: 52)
                .background(TRV2.Color.field,
                            in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            TRPrimaryKey(title: "Parkoppla",
                         enabled: !manualAddress.isEmpty) {
                pair(host: manualAddress, name: manualAddress)
            }
        }
    }

    // MARK: - 5. Ange koden

    private var codeStep: some View {
        VStack(alignment: .leading, spacing: 0) {
            stepLabel("Steg 3 av 3")

            Text("Ange koden")
                .font(TRV2.Font.screenTitle)
                .foregroundStyle(TRV2.Color.text)

            Spacer().frame(height: 10)

            Text("Sex tecken visas nu på \(connection.tvName).")
                .font(TRV2.Font.body)
                .foregroundStyle(TRV2.Color.textMuted)

            Spacer().frame(height: 24)

            // TV:n som bild med koden, så det är tydligt var den finns.
            VStack(spacing: 0) {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(TRV2.Color.field)
                    .frame(height: 118)
                    .overlay {
                        VStack(spacing: 6) {
                            Text("KOD FÖR ATT KOPPLA TELEFONEN")
                                .font(TRV2.Font.label)
                                .tracking(0.6)
                                .foregroundStyle(TRV2.Color.textTertiary)
                            Text(code.isEmpty ? "––––––" : code.uppercased())
                                .font(TRV2.Font.screenTitle)
                                .tracking(4)
                                .foregroundStyle(TRV2.Color.accent)
                        }
                    }
                    .overlay {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(TRV2.Color.cardBorder, lineWidth: 1)
                    }
                // TV:ns fot.
                Rectangle()
                    .fill(TRV2.Color.keyBottom)
                    .frame(width: 60, height: 6)
                Rectangle()
                    .fill(TRV2.Color.keyBottom)
                    .frame(width: 110, height: 4)
            }
            .frame(maxWidth: .infinity)

            Spacer().frame(height: 22)

            codeBoxes

            Spacer().frame(height: 10)

            Text("Ser du ingen kod? Tryck på Visa kod igen.")
                .font(TRV2.Font.caption)
                .foregroundStyle(TRV2.Color.textTertiary)

            Spacer()

            if let notice = connection.notice {
                TRBanner(status: .error, title: "Det gick inte", text: notice)
                Spacer().frame(height: 12)
            }

            HStack(spacing: 10) {
                Button("Visa kod igen") {
                    code = ""
                    connection.connect(pair: true)
                }
                .font(TRV2.Font.row)
                .foregroundStyle(TRV2.Color.textMuted)
                .frame(maxWidth: .infinity)
                .frame(height: TRV2.Size.primaryButton)
                .background(TRV2.Color.field, in: Capsule())

                TRPrimaryKey(title: "Parkoppla", enabled: code.count == 6) {
                    connection.submit(code: code)
                }
            }

            Spacer().frame(height: 24)
        }
    }

    /// Sex rutor. Den aktiva lyser grönt. Ett osynligt fält tar emot texten,
    /// så systemtangentbordet sköter inmatningen.
    private var codeBoxes: some View {
        ZStack {
            HStack(spacing: 8) {
                ForEach(0..<6, id: \.self) { i in
                    let chars = Array(code.uppercased())
                    let active = i == chars.count
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(TRV2.Color.field)
                        .frame(height: 56)
                        .overlay {
                            Text(i < chars.count ? String(chars[i]) : "")
                                .font(TRV2.Font.sheetTitle)
                                .foregroundStyle(TRV2.Color.text)
                        }
                        .overlay {
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(active ? TRV2.Color.accent
                                                     : TRV2.Color.cardBorder,
                                              lineWidth: active ? 1.5 : 1)
                        }
                }
            }

            TextField("", text: $code)
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
                .keyboardType(.asciiCapable)
                .foregroundStyle(.clear)
                .tint(.clear)
                .frame(height: 56)
                .onChange(of: code) { value in
                    // Koden är sex tecken: 0–9 och A–F.
                    let kept = value.uppercased().filter { "0123456789ABCDEF".contains($0) }
                    let trimmed = String(kept.prefix(6))
                    if trimmed != value { code = trimmed }
                }
        }
    }

    // MARK: - 6. Klart

    private var ready: some View {
        VStack(spacing: 0) {
            Spacer()

            ZStack {
                Circle()
                    .fill(TRV2.Color.accent.opacity(0.14))
                    .frame(width: 96, height: 96)
                Image(systemName: "checkmark")
                    .font(.system(size: 40, weight: .bold))
                    .foregroundStyle(TRV2.Color.accent)
            }

            Spacer().frame(height: 24)

            Text("Klart")
                .font(TRV2.Font.screenTitle)
                .foregroundStyle(TRV2.Color.text)

            Spacer().frame(height: 10)

            Text("Remote är kopplad till \(connection.tvName). Nästa gång "
                + "ansluter den av sig själv.")
                .font(TRV2.Font.body)
                .lineSpacing(TRV2.Font.bodyLine)
                .multilineTextAlignment(.center)
                .foregroundStyle(TRV2.Color.textMuted)
                .fixedSize(horizontal: false, vertical: true)

            Spacer().frame(height: 24)

            TRListGroup {
                TRRow(symbol: "tv", label: connection.tvName, value: "Ansluten")
            }

            Spacer()

            TRPrimaryKey(title: "Till fjärren") {
                TRHaptics.play(.success)
                discovery.stop()
                done()
            }

            Spacer().frame(height: 24)
        }
    }

    // MARK: - Hjälpare

    private func stepLabel(_ text: String) -> some View {
        Text(text.uppercased())
            .font(TRV2.Font.label)
            .tracking(0.6)
            .foregroundStyle(TRV2.Color.accent)
            .padding(.top, 54)
            .padding(.bottom, 6)
    }

    private func pair(host: String, name: String) {
        TRHaptics.play(.soft)
        connection.notice = nil
        connection.host = host
        connection.tvName = name
        connection.connect(pair: true)
    }
}
