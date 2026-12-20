import AppKit
import SwiftUI

/// Hilo's settings window. Toggles stored on the models are bridged with explicit bindings.
struct SettingsView: View {
    @ObservedObject var prefs: Preferences
    @ObservedObject var music: Music
    @ObservedObject var video: BrowserVideo
    @ObservedObject var activities: Activities
    @ObservedObject var devices: Devices
    @ObservedObject var agenda: Agenda
    @ObservedObject var weather: Weather
    @ObservedObject var updater: Updater
    let changed: () -> Void
    let chooseBrowser: (BrowserVideo.Browser?) -> Void
    let toggleMessages: () -> Void
    @State private var city = ""

    var body: some View {
        TabView {
            appearance.tabItem { Label("Apparence", systemImage: "paintbrush.fill") }
            island.tabItem { Label("Encoche", systemImage: "capsule.fill") }
            sources.tabItem { Label("Sources", systemImage: "music.note.list") }
            today.tabItem { Label("Aujourd’hui", systemImage: "calendar") }
            updates.tabItem { Label("Mises à jour", systemImage: "arrow.down.circle.fill") }
        }
        .frame(width: 520, height: 440)
        .onAppear { city = weather.city }
    }

    private func toggle(_ get: @escaping () -> Bool, _ set: @escaping (Bool) -> Void) -> Binding<Bool> {
        Binding(get: get, set: { set($0); changed() })
    }

    // MARK: Appearance

    private var appearance: some View {
        Form {
            Section {
                Picker("Thème", selection: $prefs.theme) {
                    ForEach(Preferences.Theme.allCases) { Text(LocalizedStringKey($0.label)).tag($0) }
                }
                .pickerStyle(.segmented)
                if prefs.theme == .tinted {
                    ColorPicker("Couleur", selection: Binding(get: { Color(nsColor: prefs.tint) },
                                                              set: { prefs.tint = NSColor($0) }), supportsOpacity: false)
                }
                VStack(alignment: .leading) {
                    Text(prefs.theme == .glass ? "Transparence du verre" : "Intensité")
                    HStack {
                        Image(systemName: "circle.dotted")
                        Slider(value: $prefs.depth, in: 0...1)
                        Image(systemName: "circle.fill")
                    }
                    .foregroundStyle(.secondary)
                }
            } header: {
                ThemePreview(prefs: prefs)
            }
            Section("Taille") {
                Picker("Largeur de l’encoche ouverte", selection: Binding(get: { prefs.size },
                                                                          set: { prefs.size = $0; changed() })) {
                    ForEach(Preferences.Size.allCases) { Text(LocalizedStringKey($0.label)).tag($0) }
                }
                .pickerStyle(.segmented)
            }
            Section("Raccourci clavier") {
                Picker("Ouvrir Hilo", selection: Binding(get: { prefs.shortcut }, set: { prefs.shortcut = $0; changed() })) {
                    ForEach(Preferences.Shortcut.allCases) { Text(LocalizedStringKey($0.label)).tag($0) }
                }
            }
        }
        .formStyle(.grouped)
    }

    // MARK: Island behaviour

    private var island: some View {
        Form {
            Section("Encoche compacte") {
                Toggle("Activité musicale permanente", isOn: toggle({ activities.musicLiveActivity }, { activities.musicLiveActivity = $0 }))
                Toggle("Heure et météo quand rien ne joue", isOn: toggle({ prefs.idleGlance }, { prefs.idleGlance = $0 }))
                Toggle("Jauges de volume et de luminosité", isOn: toggle({ devices.gaugesEnabled }, { devices.gaugesEnabled = $0 }))
                Toggle("AirPods et casques Bluetooth", isOn: toggle({ devices.accessoriesEnabled }, { devices.accessoriesEnabled = $0 }))
                Toggle("Appels et visio (micro, caméra)", isOn: toggle({ devices.callsEnabled }, { devices.callsEnabled = $0 }))
                Toggle("Charge et batterie faible", isOn: toggle({ activities.powerAlertsEnabled }, { activities.powerAlertsEnabled = $0 }))
            }
            Section("Alertes") {
                Toggle("Alertes depuis Raccourcis", isOn: toggle({ activities.externalNoticesEnabled }, { activities.externalNoticesEnabled = $0 }))
                Toggle("Aperçus automatiques de Messages", isOn: Binding(get: { activities.messagesEnabled },
                                                                          set: { _ in toggleMessages() }))
            }
        }
        .formStyle(.grouped)
    }

    // MARK: Sources

    private var sources: some View {
        Form {
            Section {
                LabeledContent("Lecteurs") {
                    Text(Player.allCases.filter(\.isInstalled).map(\.name).joined(separator: " · ").ifEmpty("Aucun installé"))
                        .foregroundStyle(.secondary)
                }
                Toggle("Paroles synchronisées (LRCLIB)", isOn: toggle({ music.lyricsEnabled }, { music.lyricsEnabled = $0 }))
            } header: {
                Text("Musique")
            } footer: {
                Text("Hilo suit automatiquement Spotify ou Musique, selon celui qui joue.")
            }
            Section {
                Picker("Navigateur", selection: Binding(get: { video.browser }, set: { chooseBrowser($0) })) {
                    Text("Désactivé").tag(BrowserVideo.Browser?.none)
                    ForEach(BrowserVideo.Browser.allCases, id: \.self) { Text($0.name).tag(Optional($0)) }
                }
            } header: {
                Text("Vidéo et audio du navigateur")
            } footer: {
                Text("YouTube, YouTube Music, Deezer, SoundCloud, Spotify Web, Netflix… Le navigateur doit autoriser le JavaScript depuis les événements Apple.")
            }
        }
        .formStyle(.grouped)
    }

    // MARK: Today

    private var today: some View {
        Form {
            Section {
                Toggle("Afficher mes prochains événements", isOn: toggle({ agenda.enabled }, { agenda.enabled = $0 }))
                if agenda.enabled, agenda.access == .denied {
                    Button("Ouvrir les réglages Calendriers…") {
                        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars")!)
                    }
                }
            } header: {
                Text("Calendrier")
            } footer: {
                Text("Un compte à rebours apparaît autour de l’encoche dix minutes avant chaque rendez-vous. Rien ne quitte ton Mac.")
            }
            Section {
                Toggle("Afficher la météo", isOn: toggle({ weather.enabled }, { weather.enabled = $0 }))
                HStack {
                    TextField("Ville (vide = position du Mac)", text: $city)
                        .onSubmit { weather.city = city }
                    Button("Valider") { weather.city = city }
                }
                .disabled(!weather.enabled)
            } header: {
                Text("Météo")
            } footer: {
                Text("Fournie par Open-Meteo. Hilo envoie une position arrondie au kilomètre, ou la ville saisie.")
            }
        }
        .formStyle(.grouped)
    }

    // MARK: Updates

    private var updates: some View {
        Form {
            Section {
                LabeledContent("Version installée", value: updater.currentVersion)
                LabeledContent("État") { Text(status).foregroundStyle(.secondary) }
                HStack {
                    Button("Rechercher maintenant") { updater.check() }.disabled(updater.busy)
                    if updater.available != nil {
                        Button("Mettre à jour", action: updater.install).buttonStyle(.borderedProminent)
                    }
                }
                Toggle("Vérifier automatiquement", isOn: $prefs.autoUpdate)
            } footer: {
                Text("Les mises à jour viennent de github.com/\(Updater.repository). Hilo vérifie le fichier avant de le remplacer, puis redémarre.")
            }
        }
        .formStyle(.grouped)
    }

    private var status: String {
        switch updater.state {
        case .idle: "Pas encore vérifié"
        case .checking: "Vérification…"
        case .upToDate: "Hilo est à jour"
        case .available(let release): "Hilo \(release.version) est disponible"
        case .downloading(let progress): "Téléchargement \(Int(progress * 100)) %"
        case .installing: "Installation…"
        case .failed(let message): message
        }
    }
}

private struct ThemePreview: View {
    @ObservedObject var prefs: Preferences

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.95, green: 0.55, blue: 0.35), Color(red: 0.35, green: 0.45, blue: 0.95)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            UnevenRoundedRectangle(bottomLeadingRadius: 20, bottomTrailingRadius: 20, style: .continuous)
                .fill(fill)
                .background(.ultraThinMaterial, in: UnevenRoundedRectangle(bottomLeadingRadius: 20, bottomTrailingRadius: 20))
                .overlay {
                    HStack(spacing: 10) {
                        Cover(image: nil, size: 36)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Minuit sur la corniche").font(.rounded(12, .semibold))
                            Text("Marseille après minuit").font(.system(size: 10)).foregroundStyle(silver)
                        }
                        Spacer()
                        AudioBars(playing: true, color: .white, height: 12)
                    }
                    .padding(.horizontal, 14)
                    .foregroundStyle(.white)
                }
                .frame(width: 300, height: 62)
                .frame(maxHeight: .infinity, alignment: .top)
        }
        .frame(height: 86)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .padding(.bottom, 6)
        .animation(.easeInOut(duration: 0.25), value: prefs.theme)
    }

    private var fill: AnyShapeStyle {
        switch prefs.theme {
        case .glass: AnyShapeStyle(.black.opacity(0.08 + prefs.depth * 0.6))
        case .black: AnyShapeStyle(.black)
        case .tinted: AnyShapeStyle(Color(nsColor: prefs.tint).opacity(0.35 + prefs.depth * 0.5))
        }
    }
}

private extension String {
    func ifEmpty(_ fallback: String) -> String { isEmpty ? fallback : self }
}
