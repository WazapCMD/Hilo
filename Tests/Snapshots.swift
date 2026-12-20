import AppKit
import SwiftUI

/// Renders Hilo's views to PNG files for design review: ./Scripts/snapshots.sh <folder>
@main
struct Snapshots {
    @MainActor static func main() {
        let folder = URL(fileURLWithPath: CommandLine.arguments.dropFirst().first ?? "snapshots")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let suite = "fr.nael.hilo.snapshots"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)

        let music = Music()
        music.setDemo(true)
        let video = BrowserVideo()
        let activities = Activities(defaults: defaults)
        let devices = Devices(defaults: defaults)
        let shelf = Shelf(defaults: defaults, pasteboard: NSPasteboard(name: .init("hilo.snapshots")))
        let agenda = Agenda(defaults: defaults)
        let weather = Weather(defaults: defaults)
        let updater = Updater()
        let prefs = Preferences(defaults: defaults)
        let notch: CGFloat = 38

        func island(_ tab: IslandTab, depth: CGFloat, compact: Bool = false, width: CGFloat = 440,
                    band: CGFloat = notch, hasNotch: Bool = true) -> some View {
            activities.selectedTab = tab
            activities.compact = compact
            return IslandView(music: music, activities: activities, video: video, devices: devices, shelf: shelf,
                              agenda: agenda, weather: weather, updater: updater, prefs: prefs,
                              notchHeight: band, hasNotch: hasNotch,
                              openNotes: {}, readNote: {}, openClock: {}, authorizeClock: {}, controlStopwatch: { _ in },
                              openMessages: {}, openSpotify: {}, retrySpotify: {}, quitDemo: {}, openAutomation: {},
                              openBrowser: {}, showStage: {}, showVideoStage: {}, openSettings: {}, acceptsDrops: false)
                .frame(width: width, height: band + depth)
        }

        func save<V: View>(_ name: String, _ view: V, wallpaper: Bool = true) {
            let framed = ZStack(alignment: .top) {
                if wallpaper {
                    // Hilo's icon colours: lagoon to night blue, with a touch of palm green.
                    LinearGradient(colors: [Color(red: 0.16, green: 0.72, blue: 0.80), Color(red: 0.05, green: 0.30, blue: 0.52),
                                            Color(red: 0.12, green: 0.42, blue: 0.30)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing)
                }
                view
            }
            .environment(\.colorScheme, .dark)
            let renderer = ImageRenderer(content: framed)
            renderer.scale = 2
            guard let image = renderer.cgImage else { print("échec \(name)"); return }
            let bitmap = NSBitmapImageRep(cgImage: image)
            try? bitmap.representation(using: .png, properties: [:])?.write(to: folder.appendingPathComponent(name + ".png"))
            print(name, image.width / 2, "x", image.height / 2)
        }

        save("1-musique", island(.music, depth: 194).padding(30))

        // Mac sans encoche : l'île pend du bord de l'écran, au milieu d'une barre des menus de 25 pt.
        func noNotch<V: View>(_ view: V, height: CGFloat) -> some View {
            ZStack(alignment: .top) {
                VStack(spacing: 0) {
                    HStack(spacing: 18) {
                        Image(systemName: "applelogo"); Text("Finder").bold(); Text("Fichier"); Text("Édition"); Text("Présentation")
                        Spacer()
                        Image(systemName: "wifi"); Image(systemName: "battery.75percent"); Text("dim. 20 déc. 21:58")
                    }
                    .font(.system(size: 13, weight: .medium)).foregroundStyle(.white)
                    .padding(.horizontal, 14).frame(height: 25).background(.black.opacity(0.18))
                    Spacer()
                }
                view
            }
            .frame(width: 1000, height: height)
        }
        save("19-sans-encoche-compact", noNotch(island(.music, depth: 4, compact: true, width: 220, band: 29, hasNotch: false), height: 90))
        save("20-sans-encoche-ouvert", noNotch(island(.music, depth: 194, band: 29, hasNotch: false), height: 260))
        save("2-compact-musique", island(.music, depth: 0, compact: true, width: 337).padding(30))
        activities.updatePower(PowerState(level: 54, pluggedIn: false, charging: false))
        activities.updatePower(PowerState(level: 76, pluggedIn: true, charging: true))
        save("3-compact-charge", ZStack { island(.music, depth: 0, compact: true, width: 408); NotchShape(ear: 8, radius: 10).fill(Color.red.opacity(0.5)).frame(width: 225, height: 38) }.padding(30))
        activities.checkDeadlines(now: .distantFuture)
        save("4-temps-vide", island(.clocks, depth: 170).padding(30))
        save("11-aujourdhui", island(.today, depth: 152).padding(30))
        save("12-etagere-vide", island(.shelf, depth: 180).padding(30))
        shelf.add([URL(fileURLWithPath: "/Applications/Safari.app"), URL(fileURLWithPath: "/System/Library/CoreServices/Finder.app")])
        save("13-etagere", island(.shelf, depth: 200).padding(30))
        shelf.mode = .clipboard
        save("17-presse-papiers-vide", island(.shelf, depth: 156).padding(30))
        let now = Date()
        for (offset, text) in ["https://github.com/WazapCMD/Hilo", "lea.martin@exemple.fr", "06 12 34 56 78",
                               "Rendez-vous à 20 h au Vieux-Port, on prend la navette.", "Liste : pain, tomates, basilic"].enumerated() {
            shelf.ingest(text, at: now.addingTimeInterval(Double(offset * 90 - 900)))
        }
        save("18-presse-papiers", island(.shelf, depth: 124 + 3 * 29).padding(30))
        shelf.mode = .files
        activities.startQuickTimer(minutes: 5)
        save("14-minuteur", island(.clocks, depth: 126).padding(30))
        save("15-compact-minuteur", island(.music, depth: 4, compact: true, width: 388).padding(30))
        activities.cancelQuickTimer()
        save("16-compact-repos", island(.music, depth: 4, compact: true, width: 380).padding(30))
        activities.clock = AppleClockActivity(title: "Chronomètre", symbol: "stopwatch", value: "02:41,37", running: true)
        activities.clockAuthorized = true
        save("5-temps-chrono", island(.clocks, depth: 126).padding(30))
        activities.notePreview = "Acheter du pain, appeler Léa pour le week-end à Cassis et finir la maquette de Hilo avant vendredi."
        save("6-note", island(.notes, depth: 150).padding(30))
        defaults.set(true, forKey: "ilotExternalNotices")
        activities.accept(URL(string: "ilot://activity?kind=message&title=On%20se%20retrouve%20%C3%A0%2020h%20au%20Vieux-Port%20%3F&seconds=60")!)
        save("7-alerte", island(.notices, depth: 158).padding(30))
        music.setDemo(false)
        save("8-musique-vide", island(.music, depth: 146).padding(30))
        music.setDemo(true)
        save("9-accueil", WelcomeView(explore: {}, finish: {}), wallpaper: false)
        save("10-plein-ecran", StageView(music: music, automatic: false, close: {}).frame(width: 1280, height: 800), wallpaper: false)
        defaults.removePersistentDomain(forName: suite)
    }
}
