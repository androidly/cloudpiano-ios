import SwiftUI

@main
struct CloudPianoApp: App {
    @StateObject private var theme = ThemeController.shared
    @StateObject private var player = PlayerEngine.shared
    @StateObject private var midi = MidiEngine.shared
    @StateObject private var config = AppConfig.shared

    var body: some Scene {
        WindowGroup {
            ZStack {
                RootTabView()
                    .environmentObject(theme)
                    .environmentObject(player)
                    .environmentObject(midi)
                    .environmentObject(config)
                    .preferredColorScheme(theme.palette.isDark ? .dark : .light)

                // 全屏主题水波纹冲击波扩散层
                GeometryReader { geo in
                    let maxRadius = hypot(geo.size.width, geo.size.height) * 1.15
                    Circle()
                        .fill(theme.rippleColor)
                        .frame(width: maxRadius * 2, height: maxRadius * 2)
                        .scaleEffect(theme.rippleScale)
                        .opacity(theme.rippleOpacity)
                        .position(theme.rippleOrigin)
                        .allowsHitTesting(false)
                }
                .ignoresSafeArea()
            }
            .onAppear {
                player.loadLibrary()
                midi.refreshDestinations()
            }
        }
    }
}
