import SwiftUI

// Hjälp och anslutningslogg, de två raderna som saknades i Inställningar.

/// Hjälpen. Svarar på det som faktiskt går fel, i den ordning det brukar
/// hända. Inga påhittade felkoder och inget som inte stämmer med appen.
struct TRV2HelpSheet: View {
    var onClose: () -> Void

    private let items: [(String, String)] = [
        ("Knapparna gör ingenting",
         "Titta på statusraden i TV-kortet. Står det något annat än Ansluten "
         + "når appen inte TV:n, och då är hela fjärren dämpad."),
        ("TV:n hittas inte",
         "TV:n måste vara påslagen och på samma wifi som telefonen. Remote "
         + "söker med Bonjour, som inte går mellan olika nät. Säger iPhone "
         + "nej till lokalt nätverk hittas ingenting alls: det ändras under "
         + "Inställningar, Remote, Lokalt nätverk."),
        ("Koden godtas inte",
         "Koden är sex tecken, siffrorna 0 till 9 och bokstäverna A till F. "
         + "Den gäller en kort stund. Tryck Visa kod igen för en ny."),
        ("Den tappar anslutningen",
         "TV:n stänger anslutningen när den stängs av eller somnar. Remote "
         + "ansluter om av sig själv när appen öppnas igen."),
        ("Texten går inte fram till TV:n",
         "Textinmatning stöds inte av alla TV-appar. Ett textfält måste vara "
         + "öppet på TV:n först."),
        ("Widgeten gör ingenting",
         "Interaktiva widgetknappar kräver iOS 17. På iOS 16 öppnar widgeten "
         + "appen i stället. Går det ändå inte fram står skälet i widgetens "
         + "egen statusrad."),
        ("Appar och Ingång saknas",
         "De är inte provade mot TV:n än, och det som inte är provat visas "
         + "inte.")
    ]

    var body: some View {
        TRSheet(title: "Hjälp", onClose: onClose) {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    ForEach(items, id: \.0) { item in
                        VStack(alignment: .leading, spacing: 5) {
                            Text(item.0)
                                .font(TRV2.Font.cardTitle)
                                .foregroundStyle(TRV2.Color.text)
                            Text(item.1)
                                .font(TRV2.Font.body)
                                .lineSpacing(TRV2.Font.bodyLine)
                                .foregroundStyle(TRV2.Color.textMuted)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }

                    Text("Remote är en fristående app och inte en officiell "
                        + "TCL-produkt.")
                        .font(TRV2.Font.caption)
                        .foregroundStyle(TRV2.Color.textTertiary)
                }
                .padding(.bottom, 8)
            }
            .frame(maxHeight: 460)
        }
    }
}

/// Anslutningsloggen. Visar vad som hände vid varje försök, så ett
/// certifikat som inte stämmer går att skilja från ett nät som inte svarar.
struct TRV2LogSheet: View {
    var onClose: () -> Void

    /// Läses en gång när menyn öppnas. ConnectionLog är ingen
    /// ObservableObject, och loggen ändras inte medan den visas.
    @State private var entries: [ConnectionLogEntry] = []

    var body: some View {
        TRSheet(title: "Anslutningslogg", onClose: onClose) {
            Group {
                if entries.isEmpty {
                    Text("Inget loggat än. Raderna skrivs vid varje "
                        + "anslutningsförsök.")
                        .font(TRV2.Font.body)
                        .foregroundStyle(TRV2.Color.textMuted)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 10) {
                            // Senast först.
                            ForEach(entries.reversed()) { entry in
                                VStack(alignment: .leading, spacing: 3) {
                                    HStack(spacing: 6) {
                                        Circle()
                                            .fill(color(for: entry))
                                            .frame(width: 6, height: 6)
                                        Text(entry.result)
                                            .font(TRV2.Font.label)
                                            .foregroundStyle(TRV2.Color.text)
                                        Spacer(minLength: 0)
                                        Text(entry.tvName)
                                            .font(TRV2.Font.caption)
                                            .foregroundStyle(TRV2.Color.textTertiary)
                                            .lineLimit(1)
                                    }
                                    Text(entry.line)
                                        .font(.system(size: 11, design: .monospaced))
                                        .foregroundStyle(TRV2.Color.textMuted)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                                .padding(10)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(TRV2.Color.field,
                                            in: RoundedRectangle(cornerRadius: 12,
                                                                 style: .continuous))
                            }
                        }
                        .padding(.bottom, 8)
                    }
                    .frame(maxHeight: 420)
                }
            }
            .onAppear { entries = ConnectionLog.shared.entries }
        }
    }

    /// Grönt när försöket gick fram, rött annars. Loggen skriver resultatet
    /// som text, så prickens färg följer den och hittar inget på.
    private func color(for entry: ConnectionLogEntry) -> Color {
        let ok = entry.result.lowercased().contains("ansluten")
            || entry.result.lowercased().contains("lyckad")
        return ok ? TRV2.Color.accent : TRV2.Color.error
    }
}
