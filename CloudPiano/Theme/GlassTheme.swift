import SwiftUI

/// 8 套高对比度液态毛玻璃主题（1:1 复刻 Android GlassThemes）
struct GlassPalette {
    let index: Int
    let name: String
    let isDark: Bool
    let bgTop: Color
    let bgBottom: Color
    let surfaceElevated: Color
    let surfaceChip: Color
    let borderTop: Color
    let borderBottom: Color
    let textPrimary: Color
    let textSecondary: Color
    let accent: Color
    let accentSoft: Color
    let onAccent: Color
    let danger: Color
}

enum GlassThemes {
    static let count = 8

    static func build(index: Int, alpha: Double = 0.86) -> GlassPalette {
        let a = min(max(alpha, 0.55), 0.96)
        let idx = ((index % count) + count) % count
        switch idx {
        case 0:
            return GlassPalette(
                index: 0, name: "极光墨青", isDark: true,
                bgTop: Color(hex: 0x14212A), bgBottom: Color(hex: 0x0A1116),
                surfaceElevated: Color.white.opacity(0.08 * a + 0.02),
                surfaceChip: Color.white.opacity(0.13),
                borderTop: Color.white.opacity(0.30),
                borderBottom: Color(hex: 0x5CEAD0).opacity(0.34),
                textPrimary: Color(hex: 0xF0FAF8),
                textSecondary: Color(hex: 0x93ADA9),
                accent: Color(hex: 0x5CEAD0),
                accentSoft: Color(hex: 0x5CEAD0).opacity(0.22),
                onAccent: Color(hex: 0x04241E),
                danger: Color(hex: 0xFF6B6B)
            )
        case 1:
            return GlassPalette(
                index: 1, name: "晴空雪白", isDark: false,
                bgTop: Color(hex: 0xFAFCFF), bgBottom: Color(hex: 0xE8F1FA),
                surfaceElevated: Color(hex: 0x0D2847).opacity(0.06),
                surfaceChip: Color(hex: 0x0D2847).opacity(0.10),
                borderTop: Color.white.opacity(0.92),
                borderBottom: Color(hex: 0x1D6BFF).opacity(0.28),
                textPrimary: Color(hex: 0x0F1D30),
                textSecondary: Color(hex: 0x526680),
                accent: Color(hex: 0x1D6BFF),
                accentSoft: Color(hex: 0x1D6BFF).opacity(0.15),
                onAccent: Color.white,
                danger: Color(hex: 0xD9383A)
            )
        case 2:
            return GlassPalette(
                index: 2, name: "樱花奶冻", isDark: false,
                bgTop: Color(hex: 0xFFF5F8), bgBottom: Color(hex: 0xFDE2EC),
                surfaceElevated: Color(hex: 0x5C112D).opacity(0.06),
                surfaceChip: Color(hex: 0x5C112D).opacity(0.10),
                borderTop: Color.white.opacity(0.90),
                borderBottom: Color(hex: 0xE83E78).opacity(0.30),
                textPrimary: Color(hex: 0x33101D),
                textSecondary: Color(hex: 0x7D4B5E),
                accent: Color(hex: 0xE83E78),
                accentSoft: Color(hex: 0xE83E78).opacity(0.16),
                onAccent: Color.white,
                danger: Color(hex: 0xD9383A)
            )
        case 3:
            return GlassPalette(
                index: 3, name: "赛博霓虹", isDark: true,
                bgTop: Color(hex: 0x1C0E2E), bgBottom: Color(hex: 0x0D0618),
                surfaceElevated: Color(hex: 0xEBD4FF).opacity(0.10),
                surfaceChip: Color(hex: 0xEBD4FF).opacity(0.15),
                borderTop: Color(hex: 0xF2D9FF).opacity(0.36),
                borderBottom: Color(hex: 0xD946EF).opacity(0.40),
                textPrimary: Color(hex: 0xFAF2FF),
                textSecondary: Color(hex: 0xBBA3D0),
                accent: Color(hex: 0xD946EF),
                accentSoft: Color(hex: 0xD946EF).opacity(0.25),
                onAccent: Color.white,
                danger: Color(hex: 0xFF6B81)
            )
        case 4:
            return GlassPalette(
                index: 4, name: "熔岩赤曜", isDark: true,
                bgTop: Color(hex: 0x2B1214), bgBottom: Color(hex: 0x16080A),
                surfaceElevated: Color(hex: 0xFFDCD4).opacity(0.10),
                surfaceChip: Color(hex: 0xFFDCD4).opacity(0.14),
                borderTop: Color(hex: 0xFFDFD6).opacity(0.34),
                borderBottom: Color(hex: 0xFF5A36).opacity(0.40),
                textPrimary: Color(hex: 0xFFF3F0),
                textSecondary: Color(hex: 0xCFA59D),
                accent: Color(hex: 0xFF5A36),
                accentSoft: Color(hex: 0xFF5A36).opacity(0.25),
                onAccent: Color.white,
                danger: Color(hex: 0xFF9F43)
            )
        case 5:
            return GlassPalette(
                index: 5, name: "翡翠森绿", isDark: true,
                bgTop: Color(hex: 0x0E261C), bgBottom: Color(hex: 0x07140F),
                surfaceElevated: Color(hex: 0xD4FFE8).opacity(0.09),
                surfaceChip: Color(hex: 0xD4FFE8).opacity(0.13),
                borderTop: Color(hex: 0xDCFFEC).opacity(0.32),
                borderBottom: Color(hex: 0x34D399).opacity(0.36),
                textPrimary: Color(hex: 0xEDFFF5),
                textSecondary: Color(hex: 0x93BEA9),
                accent: Color(hex: 0x34D399),
                accentSoft: Color(hex: 0x34D399).opacity(0.24),
                onAccent: Color(hex: 0x042617),
                danger: Color(hex: 0xFF6B6B)
            )
        case 6:
            return GlassPalette(
                index: 6, name: "焦糖暖纸", isDark: false,
                bgTop: Color(hex: 0xFFFAF0), bgBottom: Color(hex: 0xF5E8D0),
                surfaceElevated: Color(hex: 0x4A2E0B).opacity(0.06),
                surfaceChip: Color(hex: 0x4A2E0B).opacity(0.10),
                borderTop: Color.white.opacity(0.88),
                borderBottom: Color(hex: 0xC26A1B).opacity(0.32),
                textPrimary: Color(hex: 0x2B1B0A),
                textSecondary: Color(hex: 0x785D40),
                accent: Color(hex: 0xC26A1B),
                accentSoft: Color(hex: 0xC26A1B).opacity(0.16),
                onAccent: Color.white,
                danger: Color(hex: 0xC9382E)
            )
        default:
            return GlassPalette(
                index: 7, name: "深海幽蓝", isDark: true,
                bgTop: Color(hex: 0x0C1E38), bgBottom: Color(hex: 0x061021),
                surfaceElevated: Color(hex: 0xD4EEFF).opacity(0.09),
                surfaceChip: Color(hex: 0xD4EEFF).opacity(0.14),
                borderTop: Color(hex: 0xDDF2FF).opacity(0.34),
                borderBottom: Color(hex: 0x38BDF8).opacity(0.38),
                textPrimary: Color(hex: 0xF0F9FF),
                textSecondary: Color(hex: 0x8EB1CE),
                accent: Color(hex: 0x38BDF8),
                accentSoft: Color(hex: 0x38BDF8).opacity(0.24),
                onAccent: Color(hex: 0x042236),
                danger: Color(hex: 0xFF6B6B)
            )
        }
    }
}

/// 全局主题控制器（带水波纹扩散动画状态）
final class ThemeController: ObservableObject {
    static let shared = ThemeController()

    @Published var themeIndex: Int = AppConfig.shared.glassTheme
    @Published var rippleColor: Color = .clear
    @Published var rippleOrigin: CGPoint = .zero
    @Published var rippleScale: CGFloat = 0
    @Published var rippleOpacity: Double = 0

    var palette: GlassPalette {
        GlassThemes.build(index: themeIndex, alpha: Double(AppConfig.shared.glassAlpha))
    }

    func switchTheme(to newIndex: Int, origin: CGPoint = CGPoint(x: UIScreen.main.bounds.width - 36, y: 64)) {
        let idx = ((newIndex % GlassThemes.count) + GlassThemes.count) % GlassThemes.count
        guard idx != themeIndex else { return }
        let nextPal = GlassThemes.build(index: idx)

        rippleOrigin = origin
        rippleColor = nextPal.accent
        rippleScale = 0.02
        rippleOpacity = 0.45

        withAnimation(.easeOut(duration: 0.48)) {
            rippleScale = 1.0
            rippleOpacity = 0.0
        }
        withAnimation(.easeInOut(duration: 0.30)) {
            themeIndex = idx
            AppConfig.shared.glassTheme = idx
        }
    }

    func cycleNext(origin: CGPoint = CGPoint(x: UIScreen.main.bounds.width - 36, y: 64)) {
        switchTheme(to: (themeIndex + 1) % GlassThemes.count, origin: origin)
    }
}

/// 液态玻璃卡片容器
struct GlassCard<Content: View>: View {
    let palette: GlassPalette
    var cornerRadius: CGFloat = 20
    @ViewBuilder let content: () -> Content

    var body: some View {
        content()
            .background(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(palette.surfaceElevated)
                    .overlay(
                        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                            .stroke(
                                LinearGradient(
                                    colors: [palette.borderTop, palette.borderBottom],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                ),
                                lineWidth: 1
                            )
                    )
            )
    }
}

/// 灵动弹性点击按钮样式
struct BouncyButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.94 : 1.0)
            .opacity(configuration.isPressed ? 0.88 : 1.0)
            .animation(.spring(response: 0.24, dampingFraction: 0.62), value: configuration.isPressed)
    }
}

extension Color {
    init(hex: UInt32, alpha: Double = 1.0) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255.0,
            green: Double((hex >> 8) & 0xFF) / 255.0,
            blue: Double(hex & 0xFF) / 255.0,
            opacity: alpha
        )
    }
}
