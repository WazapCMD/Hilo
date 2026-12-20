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
    @ObservedObject var shelf: Shelf
    @ObservedObject var stats: ListeningStats
    let changed: () -> Void
    let chooseBrowser: (BrowserVideo.Browser?) -> Void
    let toggleMessages: () -> Void
    @State private var city = ""
    @State private var launchAtLogin = LoginItem.enabled
    @State private var loginMessage: String?

    var body: some View {
        TabView {
            general.tabItem { Label("Général", systemImage: "gearshape.fill") }
            appearance.tabItem { Label("Apparence", systemImage: "paintbrush.fill") }
            island.tabItem { Label("Encoche", systemImage: "capsule.fill") }
            sources.tabItem { Label("Sources", systemImage: "music.note.list") }
            today.tabItem { Label("Aujourd’hui", systemImage: "calendar") }
            PermissionsPane().tabItem { Label("Autorisations", systemImage: "lock.shield.fill") }
            listening.tabItem { Label("Écoute", systemImage: "chart.bar.fill") }
            updates.tabItem { Label("Mises à jour", systemImage: "arrow.down.circle.fill") }
        }
        .frame(width: 680, height: 480)
        .onAppear { city = weather.city }
    }

    private func toggle(_ get: @escaping () -> Bool, _ set: @escaping (Bool) -> Void) -> Binding<Bool> {
        Binding(get: get, set: { set($0); changed() })
    }

    // MARK: General

    private var general: some View {
        Form {
            Section {
                Toggle("Ouvrir Hilo à l’ouverture de session", isOn: Binding(get: { launchAtLogin }, set: { on in
                    loginMessage = LoginItem.set(on)
                    launchAtLogin = LoginItem.enabled
                    changed()
                }))
                if let loginMessage {
                    Text(loginMessage).font(.callout).foregroundStyle(.orange)
                }
            } header: {
                Text("Démarrage")
            }
            Section {
                Toggle("Historique du presse-papiers", isOn: toggle({ shelf.clipboardEnabled }, { shelf.clipboardEnabled = $0 }))
                Toggle("Statistiques d’écoute", isOn: toggle({ stats.enabled }, { stats.enabled = $0 }))
            } header: {
                Text("Confidentialité")
            } footer: {
                Text("Les 10 derniers textes copiés restent en mémoire et disparaissent quand Hilo quitte ; les mots de passe ne sont jamais gardés. Les statistiques restent sur ce Mac.")
            }
            Section {
                LabeledContent("Version", value: updater.currentVersion)
                HStack {
                    Button("Signaler un problème…") { NSWorkspace.shared.open(BugReport.url()) }
                    Button("Site de Hilo") { NSWorkspace.shared.open(URL(string: "https://wazapcmd.github.io/Hilo/")!) }
                    Button("Code source") { NSWorkspace.shared.open(URL(string: "https://github.com/\(Updater.repository)")!) }
                }
            } header: {
                Text("Assistance")
            }
        }
        .formStyle(.grouped)
        .onAppear { launchAtLogin = LoginItem.enabled }
    }

    // MARK: Listening

    private var listening: some View {
        let week = stats.summary()
        return Form {
            if !stats.enabled {
                Section {
                    Text("Les statistiques sont désactivées. Active-les dans l’onglet Général.").foregroundStyle(.secondary)
                }
            } else if week.plays == 0 {
                Section {
                    VStack(spacing: 8) {
                        Image(systemName: "chart.bar.xaxis").font(.system(size: 30)).foregroundStyle(.secondary)
                        Text("Pas encore d’écoute cette semaine").font(.headline)
                        Text("Un morceau compte après 30 secondes d’écoute dans Spotify ou Musique.")
                            .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 20)
                }
            } else {
                Section {
                    HStack(spacing: 12) {
                        StatTile(value: "\(week.minutes)", label: "minutes", icon: "clock.fill", tint: .pink)
                        StatTile(value: "\(week.plays)", label: "écoutes", icon: "play.fill", tint: .purple)
                        StatTile(value: "\(week.artists.count)", label: "artistes", icon: "person.2.fill", tint: .blue)
                    }
                    WeekBars(days: week.days)
                } header: {
                    Text("Les 7 derniers jours")
                }
                Section("Artistes les plus écoutés") {
                    ForEach(Array(week.artists.enumerated()), id: \.offset) { index, artist in
                        RankRow(rank: index + 1, title: artist.name, detail: nil, plays: artist.plays)
                    }
                }
                Section("Morceaux les plus écoutés") {
                    ForEach(Array(week.tracks.enumerated()), id: \.offset) { index, track in
                        RankRow(rank: index + 1, title: track.title, detail: track.artist, plays: track.plays)
                    }
                }
            }
            if stats.enabled, !stats.plays.isEmpty {
                Section {
                    Button("Effacer l’historique d’écoute", role: .destructive) { stats.reset() }
                } footer: {
                    Text("Hilo garde 60 jours d’écoute, uniquement sur ce Mac.")
                }
            }
        }
        .formStyle(.grouped)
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

/// Live view of what macOS grants Hilo, refreshed every two seconds.
struct PermissionsPane: View {
    @State private var repaired: Permission?

    var body: some View {
        TimelineView(.periodic(from: .now, by: 2)) { _ in
            Form {
                Section {
                    ForEach(Permission.allCases) { permission in row(permission, permission.status) }
                } footer: {
                    Text("Si un interrupteur est activé dans Réglages Système mais que Hilo reste bloqué, clique sur Réparer : Hilo efface l’ancienne autorisation (souvent liée à une version précédente) et macOS la redemande.")
                }
            }
            .formStyle(.grouped)
        }
    }

    private func row(_ permission: Permission, _ status: Permission.Status) -> some View {
        HStack(spacing: 10) {
            Image(systemName: permission.icon).frame(width: 20).foregroundStyle(.secondary)
            Text(LocalizedStringKey(permission.title))
            Spacer()
            switch status {
            case .granted:
                Label("Autorisé", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
            case .notInstalled:
                Text("Non installé").foregroundStyle(.secondary)
            case .appClosed:
                Text("App fermée").foregroundStyle(.secondary)
                Button("Autoriser") { permission.request() }
            case .notAsked:
                Button("Autoriser") { permission.request() }.buttonStyle(.borderedProminent)
            case .denied:
                Label("Bloqué", systemImage: "xmark.octagon.fill").foregroundStyle(.orange)
                Button(repaired == permission ? "Réparé" : "Réparer") {
                    if permission.service != "Location" { permission.reset() }
                    repaired = permission
                    permission.request()
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .labelStyle(.titleAndIcon)
        .font(.callout)
    }
}

private struct StatTile: View {
    let value: String
    let label: String
    let icon: String
    let tint: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Image(systemName: icon).font(.system(size: 12, weight: .semibold)).foregroundStyle(tint)
            Text(value).font(.system(size: 24, weight: .bold, design: .rounded)).monospacedDigit()
            Text(LocalizedStringKey(label)).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(tint.opacity(0.1), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}

private struct WeekBars: View {
    let days: [Double]

    var body: some View {
        let peak = max(1, days.max() ?? 1)
        HStack(alignment: .bottom, spacing: 8) {
            ForEach(Array(days.enumerated()), id: \.offset) { offset, minutes in
                VStack(spacing: 4) {
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(LinearGradient(colors: [.pink, .purple], startPoint: .top, endPoint: .bottom))
                        .frame(height: max(3, 60 * minutes / peak))
                        .opacity(minutes > 0 ? 1 : 0.25)
                        .help("\(Int(minutes.rounded())) min")
                    Text(day(offset)).font(.caption2).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
            }
        }
        .frame(height: 82, alignment: .bottom)
    }

    private func day(_ offset: Int) -> String {
        let date = Calendar.current.date(byAdding: .day, value: offset - (days.count - 1), to: Date()) ?? Date()
        return date.formatted(.dateTime.weekday(.narrow))
    }
}

private struct RankRow: View {
    let rank: Int
    let title: String
    let detail: String?
    let plays: Int

    var body: some View {
        HStack(spacing: 10) {
            Text("\(rank)").font(.system(.body, design: .rounded).weight(.bold)).foregroundStyle(.secondary).frame(width: 18)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).lineLimit(1)
                if let detail { Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
            }
            Spacer()
            Text("\(plays) ×").font(.callout.monospacedDigit()).foregroundStyle(.secondary)
        }
    }
}

private extension String {
    func ifEmpty(_ fallback: String) -> String { isEmpty ? fallback : self }
}
