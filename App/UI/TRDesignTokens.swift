import SwiftUI

// Tokens ur leveransen från Claude Design:
// design/fran-claude-design/tech-rabbit-remote-leverans/tokens.json
//
// De ligger som ett eget namnrum, TR.D, i appens befintliga tokensystem.
// Inget befintligt värde i TR.Colors, TR.Size, TR.Radius eller TR.Font är
// ändrat: skärmar som inte är ombyggda än (Inställningar, panelerna,
// kaninskärmen) ritar vidare på de gamla värdena tills de byggs om i
// direktiv 35.
//
// Enheter: pt för iPhone 390 × 844. Färger #RRGGBBAA.
extension TR {
    enum D {

        // MARK: - Färger

        struct Palette {
            var backgroundBase: Color
            var textPrimary: Color
            var textSecondary: Color
            var icon: Color
            var statusOnDot: Color
            var statusOnText: Color
            var statusOffDot: Color
            var statusOffText: Color
            var connectText: Color
            var connectFill: Color
            var connectStroke: Color
            var accent: Color
            var accentText: Color
            var tabActive: Color
            var tabIconActive: Color
            var tabInactive: Color
            var powerIcon: Color
            var danger: Color

            /// Den gröna Touch-knappens linjer och skugga skiljer per tema.
            var touchInnerTop: Color
            var touchInnerBottom: Color
            var touchShadow: Color
            var touchShadowRadius: CGFloat
            var touchShadowY: CGFloat

            /// Strömknappens yta och kant.
            var powerFill: [Gradient.Stop]
            var powerCenter: UnitPoint
            var powerStroke: Color
            var powerShadow: Color

            static let light = Palette(
                backgroundBase: Color(hex: 0xEEF1F6),
                textPrimary: Color(hex: 0x111417),
                textSecondary: Color(hex: 0x646C75),
                icon: Color(hex: 0x16191C),
                statusOnDot: Color(hex: 0x1FB24E),
                statusOnText: Color(hex: 0x157535),
                statusOffDot: Color(hex: 0x646C75),
                statusOffText: Color(hex: 0x646C75),
                connectText: Color(hex: 0x157535),
                connectFill: Color(hex: 0x34C759, opacity: 0x24 / 255),
                connectStroke: Color(hex: 0x34C759, opacity: 0),
                accent: Color(hex: 0x1FB24E),
                accentText: Color(hex: 0x1E9E46),
                tabActive: Color(hex: 0x157535),
                tabIconActive: Color(hex: 0x1FB24E),
                tabInactive: Color(hex: 0x646C75),
                powerIcon: Color(hex: 0xE8323A),
                danger: Color(hex: 0xE8323A),
                touchInnerTop: Color(hex: 0xFFFFFF, opacity: 0x99 / 255),
                touchInnerBottom: Color(hex: 0x0A5A14, opacity: 0x38 / 255),
                touchShadow: Color(hex: 0x146E28, opacity: 0x38 / 255),
                touchShadowRadius: 7,
                touchShadowY: 6,
                powerFill: [
                    .init(color: Color(hex: 0xFFFFFF), location: 0),
                    .init(color: Color(hex: 0xFBE9EA), location: 0.55),
                    .init(color: Color(hex: 0xF4D6D8), location: 1)
                ],
                powerCenter: UnitPoint(x: 0.40, y: 0.35),
                powerStroke: Color(hex: 0xFFFFFF, opacity: 0xE6 / 255),
                powerShadow: Color(hex: 0xE8323A, opacity: 0x29 / 255)
            )

            static let dark = Palette(
                backgroundBase: Color(hex: 0x0B1319),
                textPrimary: Color(hex: 0xF2F5F7),
                textSecondary: Color(hex: 0x9AA5AE),
                icon: Color(hex: 0xF2F5F7),
                statusOnDot: Color(hex: 0x2BE36F),
                statusOnText: Color(hex: 0x3EE57C),
                statusOffDot: Color(hex: 0x8C96A0),
                statusOffText: Color(hex: 0xC9D0D6),
                connectText: Color(hex: 0x3EE57C),
                connectFill: Color(hex: 0x2BE36F, opacity: 0x1F / 255),
                connectStroke: Color(hex: 0x2BE36F, opacity: 0x61 / 255),
                accent: Color(hex: 0x2BE36F),
                accentText: Color(hex: 0x3EE57C),
                tabActive: Color(hex: 0x3EE57C),
                tabIconActive: Color(hex: 0x2BE36F),
                tabInactive: Color(hex: 0x9AA5AE),
                powerIcon: Color(hex: 0xF0284F),
                danger: Color(hex: 0xF0284F),
                touchInnerTop: Color(hex: 0xFFFFFF, opacity: 0x8C / 255),
                touchInnerBottom: Color(hex: 0x0A5A14, opacity: 0x47 / 255),
                touchShadow: Color.black.opacity(0x73 / 255),
                touchShadowRadius: 9,
                touchShadowY: 8,
                powerFill: [
                    .init(color: Color(hex: 0x2A2F35), location: 0),
                    .init(color: Color(hex: 0x15191D), location: 0.7)
                ],
                powerCenter: UnitPoint(x: 0.35, y: 0.30),
                powerStroke: Color(hex: 0xFFFFFF, opacity: 0x14 / 255),
                powerShadow: Color.black.opacity(0x80 / 255)
            )

            static func of(_ scheme: ColorScheme) -> Palette {
                scheme == .dark ? .dark : .light
            }
        }

        // MARK: - Den gröna Touch-knappen (samma i båda teman)

        /// Toning uppifrån och ned.
        static let touchStops: [Gradient.Stop] = [
            .init(color: Color(hex: 0x6DFF72), location: 0),
            .init(color: Color(hex: 0x45F350), location: 0.42),
            .init(color: Color(hex: 0x2FDB3C), location: 1)
        ]
        /// Ikoner och text på gröna knappar.
        static let touchIcon = Color(hex: 0x0A1A0D)
        static let touchStroke = Color(hex: 0xFFFFFF, opacity: 0x52 / 255)
        static let touchInnerTopHeight: CGFloat = 1.5
        static let touchInnerBottomHeight: CGFloat = 2
        /// Nedtryckt: toningen 6 % mörkare, alltså ett lager #0000000F över.
        static let touchPressedOverlay = Color.black.opacity(0x0F / 255)
        static let pressedScale: CGFloat = 0.96
        static let pressedInMS: Double = 0.070
        static let pressedOutMS: Double = 0.140
        static let disabledOpacity: Double = 0.38
        /// Ikonknapp utan yta.
        static let ghostPressedOpacity: Double = 0.55
        static let ghostPressedScale: CGFloat = 0.94

        // MARK: - Radier

        enum Radius {
            static let rocker: CGFloat = 38
            static let smallKey: CGFloat = 24
            static let dpad: CGFloat = 26
            static let media: CGFloat = 25
            static let power: CGFloat = 27.5
            static let connectDark: CGFloat = 15
            static let connectLight: CGFloat = 17
            static let tabUnderline: CGFloat = 2
        }

        // MARK: - Mått

        enum Size {
            static let rocker = CGSize(width: 75, height: 133)
            static let rockerPress = CGSize(width: 75, height: 52)
            static let smallKey = CGSize(width: 75, height: 47)
            static let dpad = CGSize(width: 89, height: 86)
            static let media = CGSize(width: 75, height: 49)
            static let ghostHit = CGSize(width: 60, height: 60)
            static let power: CGFloat = 55
            static let tvHit = CGSize(width: 48, height: 44)
            static let connectDark = CGSize(width: 76, height: 30)
            static let connectLight = CGSize(width: 80, height: 34)
            static let statusDot: CGFloat = 7
            static let tabUnderline = CGSize(width: 50, height: 4)
            static let tabGlyph: CGFloat = 35
            /// "123" har en bredare tryckyta än de runda ikonknapparna.
            static let numericHit = CGSize(width: 72, height: 60)
            static let minHit: CGFloat = 44
        }

        // MARK: - Avstånd

        enum Space {
            static let headerHeight: CGFloat = 52
            static let headerLeading: CGFloat = 22
            static let headerTrailing: CGFloat = 25
            static let headerGap: CGFloat = 15

            static let statusHeight: CGFloat = 34
            static let statusTop: CGFloat = 8
            static let statusLeading: CGFloat = 26
            static let statusTrailing: CGFloat = 24
            static let statusDotGap: CGFloat = 10

            /// Knappområdet: x 11 till 380 i 390-systemet.
            static let keysLeft: CGFloat = 11
            static let keysRight: CGFloat = 380
            static let keysWidth: CGFloat = keysRight - keysLeft      // 369
            static let keysTop: CGFloat = 11
            static let keysPadTop: CGFloat = 20
            static let keysPadSides: CGFloat = 16.5
            static let sectionGap: CGFloat = 18

            static let topGridColumn: CGFloat = 75
            static let topGridGap: CGFloat = 12
            static let topGridHeight: CGFloat = 133
            static let smallKeyGap: CGFloat = 29

            static let dpadColumn: CGFloat = 89
            static let dpadColumnGap: CGFloat = 12
            static let dpadRow: CGFloat = 86
            static let dpadRowGap: CGFloat = 12

            static let mediaGap: CGFloat = 11

            // Flikraden är 25 % större än förut. Y-värdena i byggdirektivets
            // tabell styr: ikonens överkant 733, etikettens 772, strecket
            // 801, radens överkant 728 och underkant 810. Därav 5 upptill,
            // 4 mellan ikon och etikett och 9 mellan etikett och streck.
            // Direktivets löptext säger 5 pt under etiketten; tabellens
            // y-värde ger 9, och tabellen gäller. Se rapporten.
            static let tabBarHeight: CGFloat = 82
            static let tabLeading: CGFloat = 12
            static let tabTrailing: CGFloat = 10
            static let tabPadTop: CGFloat = 5
            static let tabGlyphToText: CGFloat = 4
            static let tabTextToUnderline: CGFloat = 9
        }

        // MARK: - Typsnitt

        enum Font {
            static let tvName = SwiftUI.Font.system(size: 21, weight: .semibold)
            static let tvNameTracking: CGFloat = -0.3
            static let headerSubtitle = SwiftUI.Font.system(size: 13, weight: .regular)
            static let status = SwiftUI.Font.system(size: 16, weight: .regular)
            static let statusTracking: CGFloat = -0.1
            static let statusOff = SwiftUI.Font.system(size: 13, weight: .regular)
            static let connect = SwiftUI.Font.system(size: 16, weight: .medium)
            static let connectTracking: CGFloat = -0.2
            static let rockerLabel = SwiftUI.Font.system(size: 14, weight: .bold)
            static let ok = SwiftUI.Font.system(size: 22, weight: .bold)
            static let okTracking: CGFloat = -0.3
            static let numeric = SwiftUI.Font.system(size: 30, weight: .regular)
            static let numericTracking: CGFloat = -0.4
            static let tab = SwiftUI.Font.system(size: 16, weight: .medium)
            static let tabActive = SwiftUI.Font.system(size: 16, weight: .semibold)
            static let tabTracking: CGFloat = -0.1
        }
    }
}
