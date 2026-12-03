import SwiftUI

// Designfacit V2. Värdena är hämtade ur 1-spec/tokens.json, inte uppmätta
// ur en bild och inte avrundade. Avviker något här från tokens.json är det
// ett fel i den här filen.
//
// Referens 390 x 844 pt. 1 px i designfilen = 1 pt.
// Endast mörkt tema: temaväljaren finns inte i V2-designen.

enum TRV2 {

    // MARK: - Färg

    enum Color {
        static let bgTop = hex(0x0B161C)
        static let bgMid = hex(0x070F13)
        static let bgBottom = hex(0x050A0F)

        static let card = hex(0x10191D)
        static let cardBorder = SwiftUI.Color.white.opacity(0.05)
        static let field = hex(0x0C1418)

        static let keyTop = hex(0x35414A)
        static let keyMid = hex(0x252F36)
        static let keyBottom = hex(0x1B2328)
        static let keyDome = SwiftUI.Color.white.opacity(0.09)
        static let keyPressedTop = hex(0x20292E)
        static let keyPressedBottom = hex(0x1F282D)

        static let okTop = hex(0x46F160)
        static let okMid = hex(0x24D640)
        static let okBottom = hex(0x17B32F)
        static let okDome = SwiftUI.Color.white.opacity(0.28)

        static let text = hex(0xF2F5F7)
        static let textMuted = hex(0x9AA5AE)
        static let textTertiary = hex(0x7F8A92)

        static let accent = hex(0x1CF038)
        static let power = hex(0xF0384A)
        static let warning = hex(0xEC7E00)
        static let error = hex(0xE23B4A)
        static let errorText = hex(0xF2A3AA)

        static let tabBar = hex(0x0C1418).opacity(0.94)
        static let sheetTop = hex(0x1A242A)
        static let sheetBottom = hex(0x121A1F)
        static let scrim = hex(0x030709).opacity(0.62)
        static let divider = SwiftUI.Color.white.opacity(0.05)

        /// Avdelaren inne i styrringen, mellan OK och ovalens kant.
        static let padDivider = hex(0x0E1519)

        private static func hex(_ value: UInt32) -> SwiftUI.Color {
            SwiftUI.Color(
                red: Double((value >> 16) & 0xFF) / 255,
                green: Double((value >> 8) & 0xFF) / 255,
                blue: Double(value & 0xFF) / 255
            )
        }
    }

    /// Bakgrundens lodräta gradient, 0 / 55 / 100 procent.
    static var background: LinearGradient {
        LinearGradient(stops: [
            .init(color: Color.bgTop, location: 0),
            .init(color: Color.bgMid, location: 0.55),
            .init(color: Color.bgBottom, location: 1)
        ], startPoint: .top, endPoint: .bottom)
    }

    // MARK: - Typografi (Archivo)

    /// Vikterna i facit är 400 till 900. Alla sex Archivo-filer ligger i
    /// `App/Resources/Fonts` och är anmälda i `UIAppFonts`, och deras
    /// PostScript-namn är lästa ur TTF-filernas name-tabell, inte gissade:
    /// Archivo-Regular, -Medium, -SemiBold, -Bold, -ExtraBold, -Black.
    ///
    /// Storlekarna är fasta punkter enligt facit. Appen begränsar
    /// Dynamic Type sedan v1, så `Font.custom(_:size:)` används utan
    /// `relativeTo`.
    enum Font {
        static let appTitle = archivo(26, .black, tracking: -0.5)
        static let brandLabel = archivo(11, .bold, tracking: 0.8)
        static let screenTitle = archivo(28, .black, tracking: -0.5)
        static let sheetTitle = archivo(22, .black)
        static let cardTitle = archivo(17, .heavy)
        static let body = archivo(15, .regular)
        static let row = archivo(16, .semibold)
        static let label = archivo(13, .bold)
        static let caption = archivo(12, .regular)
        static let ok = archivo(22, .black)

        /// Radhöjderna ur facit, för text som kan brytas.
        static let appTitleLine: CGFloat = 28 - 26
        static let screenTitleLine: CGFloat = 32 - 28
        static let sheetTitleLine: CGFloat = 26 - 22
        static let bodyLine: CGFloat = 21 - 15
        static let captionLine: CGFloat = 17 - 12

        /// Spärrningen ligger i `tracking`, som sätts av den som ritar.
        static func tracking(for font: Spec) -> CGFloat { font.tracking }

        struct Spec {
            var size: CGFloat
            var weight: SwiftUI.Font.Weight
            var tracking: CGFloat
        }

        static let appTitleSpec = Spec(size: 26, weight: .black, tracking: -0.5)
        static let brandLabelSpec = Spec(size: 11, weight: .bold, tracking: 0.8)
        static let screenTitleSpec = Spec(size: 28, weight: .black, tracking: -0.5)

        /// Vikt till filnamn. Archivo har ingen Heavy-fil; 800 heter
        /// ExtraBold.
        private static func face(_ weight: SwiftUI.Font.Weight) -> String {
            switch weight {
            case .black: return "Archivo-Black"
            case .heavy: return "Archivo-ExtraBold"
            case .bold: return "Archivo-Bold"
            case .semibold: return "Archivo-SemiBold"
            case .medium: return "Archivo-Medium"
            default: return "Archivo-Regular"
            }
        }

        private static func archivo(_ size: CGFloat,
                                    _ weight: SwiftUI.Font.Weight,
                                    tracking: CGFloat = 0) -> SwiftUI.Font {
            // Siffror alltid tabulära, enligt facit.
            SwiftUI.Font.custom(face(weight), size: size)
                .monospacedDigit()
        }
    }

    // MARK: - Mått

    enum Space {
        static let margin: CGFloat = 20
        static let base: CGFloat = 4
    }

    enum Radius {
        static let key: CGFloat = 18
        static let card: CGFloat = 20
        static let sheet: CGFloat = 34
        static let tabBar: CGFloat = 31
        /// Pill är höjd/2 och räknas av den som ritar.
        static func pill(_ height: CGFloat) -> CGFloat { height / 2 }
    }

    enum Size {
        static let minHit: CGFloat = 44
        static let tvCard: CGFloat = 64
        static let navKey: CGFloat = 52
        static let utilKey: CGFloat = 50
        static let mediaKey: CGFloat = 50
        static let ovalPad = CGSize(width: 350, height: 250)
        static let okOval = CGSize(width: 136, height: 92)
        static let rocker: CGFloat = 56
        static let tabBar: CGFloat = 62
        static let nowPlaying: CGFloat = 58
        static let primaryButton: CGFloat = 52
        static let sheetClose: CGFloat = 40
        static let power: CGFloat = 48

        /// Minsta ringen, iPhone SE. Ringen blir lägre men aldrig smalare.
        static let ovalPadMin = CGSize(width: 335, height: 200)
    }

    // MARK: - Rörelse

    enum Motion {
        static let pressScale: CGFloat = 0.978
        /// Nedtryck 45 ms ease-out. Direktiv 15 kräver 40 till 60 ms.
        static let pressIn: Animation = .easeOut(duration: 0.045)
        /// Återgång 70 ms. Direktiv 15 kräver 60 till 80 ms.
        ///
        /// Build 25 hade en fjäder på 0,28 s, alltså 280 ms, plus en
        /// obligatorisk hålltid på 200 ms som sköt upp släppet OCH spärrade
        /// nästa tryck. Båda är borta: ingen animation får fördröja ett
        /// kommando eller blockera det följande.
        static let release: Animation = .easeOut(duration: 0.070)
        static let tilt: Double = 3

        enum Glow {
            static let radius: CGFloat = 22
            static let spread: CGFloat = 6
            static let opacity: Double = 0.5
            /// Facit anger 560 ms. Kortad till 220 ms, eftersom glödens
            /// oskärpa nu lever kvar under hela uttoningen: vid snabb
            /// knapptryckning skulle 560 ms lägga flera oskärpor på varandra.
            static let fadeOut: Animation = .easeOut(duration: 0.220)
            /// Glöden förskjuts utåt från tryckt ände på en vippa.
            static let rockerOffset: CGFloat = 12
        }

        enum Repeat {
            static let delay: Double = 0.400
            static let interval: Double = 0.120
        }

        static let sheetIn: Animation = .easeOut(duration: 0.220)
        static let sheetOut: Animation = .easeIn(duration: 0.180)
        static let tab: Animation = .easeInOut(duration: 0.150)
        static let status: Animation = .easeInOut(duration: 0.180)
    }

    // MARK: - Tangentens ytor

    /// Lagren som ger en tangent sitt djup. Top-down: inga synliga
    /// sidokanter, ingen tjocklek under knappen. Djupet görs bara med ljus
    /// och skugga på ytan.
    enum KeySurface {
        static let innerTop = SwiftUI.Color.white.opacity(0.16)
        static let innerTopWidth: CGFloat = 1
        static let innerBottom = SwiftUI.Color.black.opacity(0.40)
        static let innerBottomWidth: CGFloat = 2
        static let innerRim = SwiftUI.Color.white.opacity(0.03)
        static let outline = SwiftUI.Color.black.opacity(0.45)

        static let shadowNear = SwiftUI.Color.black.opacity(0.5)
        static let shadowNearRadius: CGFloat = 2
        static let shadowNearY: CGFloat = 1
        static let shadowFar = SwiftUI.Color.black.opacity(0.55)
        static let shadowFarRadius: CGFloat = 14
        static let shadowFarY: CGFloat = 5

        /// Gröna knappar: samma uppbyggnad, andra kanter.
        static let okInnerTop = SwiftUI.Color.white.opacity(0.50)
        static let okInnerBottom = SwiftUI.Color.black.opacity(0.25)

        static var gradient: LinearGradient {
            LinearGradient(stops: [
                .init(color: Color.keyTop, location: 0),
                .init(color: Color.keyMid, location: 0.55),
                .init(color: Color.keyBottom, location: 1)
            ], startPoint: .top, endPoint: .bottom)
        }

        static var pressedGradient: LinearGradient {
            LinearGradient(colors: [Color.keyPressedTop, Color.keyPressedBottom],
                           startPoint: .top, endPoint: .bottom)
        }

        static var okGradient: LinearGradient {
            LinearGradient(stops: [
                .init(color: Color.okTop, location: 0),
                .init(color: Color.okMid, location: 0.55),
                .init(color: Color.okBottom, location: 1)
            ], startPoint: .top, endPoint: .bottom)
        }

        /// Den kupade glansen ovanpå gradienten. Ellips 90 x 60 procent av
        /// ytan, med ljuset i överkanten.
        static func dome(_ color: SwiftUI.Color) -> RadialGradient {
            RadialGradient(stops: [
                .init(color: color, location: 0),
                .init(color: color.opacity(0), location: 1)
            ], center: UnitPoint(x: 0.5, y: 0.08), startRadius: 0, endRadius: 90)
        }
    }

    // MARK: - Status

    /// Färg har en betydelse, och aldrig färg utan text.
    enum Status: Equatable {
        /// Fungerar eller bekräftat.
        case ok
        /// Väntar, eller kan inte just nu.
        case waiting
        /// Fel.
        case error
        /// Frånkopplat.
        case off

        var color: SwiftUI.Color {
            switch self {
            case .ok: return Color.accent
            case .waiting: return Color.warning
            case .error: return Color.error
            case .off: return Color.textTertiary
            }
        }
    }
}
