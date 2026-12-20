import AppKit
import SwiftUI

/// `--showcase`: a scripted tour of Hilo on a clean desktop, used to film the website video.
/// Runs on its own settings so nothing of the user's (files, clipboard, preferences) shows or changes.
enum Showcase {
    static let active = CommandLine.arguments.contains("--showcase")
    static let suite = "fr.nael.hilo.showcase"

    /// The settings store for this run: the user's own outside a showcase.
    static let store: UserDefaults = {
        guard active, let defaults = UserDefaults(suiteName: suite) else { return .standard }
        defaults.removePersistentDomain(forName: suite)
        let values: [String: Any] = [
            "hiloTheme": "black", "hiloSize": "standard", "hiloAutoUpdate": false, "hiloIdleGlance": false,
            "hiloGauges": false, "hiloAccessories": false, "hiloCalls": false, "hiloPowerAlerts": false,
            "hiloMusicLiveActivity": true, "hiloClipboard": true, "hiloStatsEnabled": false,
            "hiloShortcut": "off", "hiloCalendar": false, "hiloWeather": false
        ]
        for (key, value) in values { defaults.set(value, forKey: key) }
        return defaults
    }()

    static let clips = [
        "Liste : pain, tomates, basilic",
        "06 12 34 56 78",
        "Rendez-vous à 20 h au Vieux-Port, on prend la navette.",
        "https://github.com/WazapCMD/Hilo"
    ]

    static let files = ["/Applications/Safari.app", "/System/Applications/Notes.app", "/System/Applications/Music.app"]
        .map { URL(fileURLWithPath: $0) }
        .filter { FileManager.default.fileExists(atPath: $0.path) }
}

/// A plain desktop in the website's colours, with a quiet menu bar, behind the island.
struct ShowcaseDesktop: View {
    let menuHeight: CGFloat
    let notchWidth: CGFloat

    var body: some View {
        ZStack(alignment: .top) {
            Color(red: 0.902, green: 0.898, blue: 0.882)
            HStack(spacing: 0) {
                HStack(spacing: 20) {
                    Image(systemName: "applelogo").font(.system(size: 14, weight: .medium))
                    Text("Hilo").fontWeight(.bold)
                    Text("Fichier")
                    Text("Édition")
                    Text("Présentation")
                    Text("Fenêtre")
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Color.clear.frame(width: notchWidth + 40)
                HStack(spacing: 18) {
                    Image(systemName: "capsule.fill")
                    Image(systemName: "wifi")
                    Image(systemName: "battery.75percent")
                    Text(Date(), format: .dateTime.weekday(.abbreviated).day().month(.abbreviated).hour().minute())
                }
                .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(Color(red: 0.067, green: 0.067, blue: 0.067))
            .padding(.horizontal, 18)
            .frame(height: menuHeight)
            .background(Color(red: 0.957, green: 0.953, blue: 0.937).opacity(0.85))
        }
        .ignoresSafeArea()
    }
}
