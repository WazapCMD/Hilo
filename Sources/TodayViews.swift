import AppKit
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Today: weather + calendar

struct TodayContent: View {
    @ObservedObject var agenda: Agenda
    @ObservedObject var weather: Weather
    let openSettings: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            weatherCard
                .frame(width: 128)
            VStack(alignment: .leading, spacing: 6) {
                if !agenda.enabled {
                    hint("calendar.badge.plus", "Affiche tes prochains rendez-vous ici. Ils ne quittent pas ton Mac.")
                    Button("Activer le calendrier") { agenda.enabled = true }
                        .buttonStyle(GlassPillStyle(prominent: true)).padding(.leading, 24)
                } else if agenda.access == .denied {
                    hint("lock.fill", "macOS bloque l’accès aux calendriers.")
                    Button("Autoriser…") { Permission.calendar.request() }
                        .buttonStyle(GlassPillStyle(prominent: true)).padding(.leading, 24)
                } else if agenda.access == .unknown {
                    hint("hand.raised.fill", "Réponds à la demande de macOS pour afficher ton agenda.")
                } else if agenda.events.isEmpty {
                    hint("checkmark.circle.fill", "Rien de prévu d’ici demain soir. Profite !")
                } else {
                    ForEach(agenda.events.prefix(3)) { event in
                        EventRow(event: event)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .onTapGesture { if agenda.enabled { agenda.openCalendar() } }
        }
    }

    @ViewBuilder private var weatherCard: some View {
        VStack(alignment: .leading, spacing: 2) {
            if let report = weather.report {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Image(systemName: report.symbol)
                        .symbolRenderingMode(.multicolor)
                        .font(.system(size: 22))
                    Text("\(report.temperature)°")
                        .font(.system(size: 30, weight: .light, design: .rounded))
                        .contentTransition(.numericText(value: Double(report.temperature)))
                }
                Text(report.summary).font(.system(size: 11.5, weight: .semibold)).lineLimit(1)
                Text("\(report.place) · ↑\(report.high)° ↓\(report.low)°")
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(silver)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            } else {
                Image(systemName: "cloud.sun.fill").symbolRenderingMode(.multicolor).font(.system(size: 22))
                Text(weather.enabled ? (weather.problem ?? "Météo en chargement…") : "Météo locale")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(silver)
                    .fixedSize(horizontal: false, vertical: true)
                    .lineLimit(3)
                if !weather.enabled {
                    Button("Activer") { weather.enabled = true }
                        .buttonStyle(GlassPillStyle(prominent: true)).padding(.top, 3)
                } else if weather.problem != nil {
                    HStack(spacing: 4) {
                        if Permission.location.status == .denied {
                            Button("Autoriser") { Permission.location.request() }.buttonStyle(GlassPillStyle(prominent: true))
                        }
                        Button("Ville…", action: openSettings).buttonStyle(GlassPillStyle())
                    }
                    .padding(.top, 3)
                }
            }
        }
        .padding(11)
        .frame(maxWidth: .infinity, minHeight: 84, alignment: .topLeading)
        .background {
            RoundedRectangle(cornerRadius: 15, style: .continuous)
                .fill(LinearGradient(colors: weather.report?.isDay == false
                                     ? [Color(red: 0.12, green: 0.14, blue: 0.35).opacity(0.65), .black.opacity(0.2)]
                                     : [Color(red: 0.25, green: 0.55, blue: 0.95).opacity(0.45), Color(red: 0.3, green: 0.7, blue: 1).opacity(0.15)],
                                     startPoint: .top, endPoint: .bottom))
        }
        .overlay { RoundedRectangle(cornerRadius: 15, style: .continuous).strokeBorder(.white.opacity(0.14), lineWidth: 0.75) }
    }

    private func hint(_ icon: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: icon).foregroundStyle(.white.opacity(0.75))
            Text(LocalizedStringKey(text)).foregroundStyle(.white.opacity(0.85)).fixedSize(horizontal: false, vertical: true)
        }
        .font(.system(size: 12, weight: .medium))
        .padding(.top, 4)
    }
}

private struct EventRow: View {
    let event: AgendaEvent

    var body: some View {
        HStack(spacing: 9) {
            RoundedRectangle(cornerRadius: 2).fill(Color(nsColor: event.color)).frame(width: 3.5, height: 28)
            VStack(alignment: .leading, spacing: 1) {
                Text(event.title).font(.system(size: 12.5, weight: .semibold)).lineLimit(1)
                Text(subtitle).font(.system(size: 10.5, weight: .medium)).foregroundStyle(silver).lineLimit(1)
            }
            Spacer(minLength: 0)
            TimelineView(.everyMinute) { context in
                if !event.allDay, event.start > context.date, event.start.timeIntervalSince(context.date) < 3600 {
                    Text("\(max(1, Int(event.start.timeIntervalSince(context.date) / 60))) min")
                        .font(.system(size: 10.5, weight: .bold, design: .rounded))
                        .padding(.horizontal, 7).padding(.vertical, 3)
                        .background(Color(nsColor: event.color).opacity(0.3), in: Capsule())
                }
            }
        }
    }

    private var subtitle: String {
        let day = Calendar.current.isDateInToday(event.start) ? "Aujourd’hui" : "Demain"
        let time = event.allDay ? "Toute la journée"
            : event.start.formatted(date: .omitted, time: .shortened) + " – " + event.end.formatted(date: .omitted, time: .shortened)
        return [day, time, event.location].compactMap { $0 }.joined(separator: " · ")
    }
}

// MARK: - Shelf

struct ShelfContent: View {
    @ObservedObject var shelf: Shelf

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if shelf.clipboardEnabled {
                ModeSwitch(selection: $shelf.mode, clips: shelf.clips.count, files: shelf.items.count)
            }
            if shelf.mode == .clipboard, shelf.clipboardEnabled {
                ClipboardList(shelf: shelf)
            } else {
                files
            }
        }
        .animation(Hilo.spring, value: shelf.mode)
    }

    @ViewBuilder private var files: some View {
        VStack(alignment: .leading, spacing: 8) {
            if shelf.items.isEmpty {
                dropZone
            } else {
                ViewThatFits(in: .horizontal) {
                    items
                    ScrollView(.horizontal, showsIndicators: false) { items }
                }
                HStack(spacing: 6) {
                    Button { shelf.airDrop() } label: { Label("AirDrop", systemImage: "airplayaudio") }
                        .buttonStyle(GlassPillStyle(prominent: true))
                    Button { withAnimation(Hilo.spring) { shelf.clear() } } label: { Label("Vider", systemImage: "trash") }
                        .buttonStyle(GlassPillStyle())
                    Spacer()
                    Text("Glisse un fichier hors de l’étagère pour le déposer ailleurs.")
                        .font(.system(size: 10.5))
                        .foregroundStyle(silver.opacity(0.8))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
            }
        }
        .animation(Hilo.spring, value: shelf.items)
    }

    private var items: some View {
        HStack(spacing: 8) {
            ForEach(shelf.items, id: \.self) { url in
                ShelfItem(url: url, shelf: shelf)
            }
        }
        .padding(.vertical, 2)
    }

    private var dropZone: some View {
        let targeted = shelf.dropTargeted
        return VStack(spacing: 6) {
            Image(systemName: targeted ? "tray.and.arrow.down.fill" : "tray.and.arrow.down")
                .font(.system(size: 22, weight: .medium))
                .symbolEffect(.bounce, value: targeted)
                .contentTransition(.symbolEffect(.replace))
            Text(targeted ? "Lâche pour garder ici" : "Glisse des fichiers sur l’encoche pour les garder sous la main")
                .font(.system(size: 12, weight: .medium))
                .multilineTextAlignment(.center)
        }
        .foregroundStyle(targeted ? .white : .white.opacity(0.75))
        .frame(maxWidth: .infinity, minHeight: shelf.clipboardEnabled ? 64 : 82)
        .background {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(.white.opacity(targeted ? 0.14 : 0.05))
        }
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(.white.opacity(targeted ? 0.6 : 0.22), style: StrokeStyle(lineWidth: 1.2, dash: [6, 5]))
        }
        .scaleEffect(targeted ? 1.02 : 1)
        .animation(Hilo.snappy, value: targeted)
    }
}

/// Fichiers | Presse-papiers switch at the top of the shelf.
private struct ModeSwitch: View {
    @Binding var selection: Shelf.Mode
    let clips: Int
    let files: Int
    @Namespace private var glow

    var body: some View {
        HStack(spacing: 2) {
            option(.files, "Fichiers", icon: "doc.on.doc", count: files)
            option(.clipboard, "Presse-papiers", icon: "list.clipboard", count: clips)
        }
        .padding(2)
        .background(.black.opacity(0.18), in: Capsule())
        .overlay { Capsule().strokeBorder(.white.opacity(0.07), lineWidth: 0.75) }
    }

    private func option(_ mode: Shelf.Mode, _ title: String, icon: String, count: Int) -> some View {
        let active = selection == mode
        return Button {
            withAnimation(Hilo.snappy) { selection = mode }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: icon).font(.system(size: 10, weight: .semibold))
                Text(LocalizedStringKey(title)).font(.system(size: 11, weight: .semibold))
                if count > 0 {
                    Text("\(count)")
                        .font(.system(size: 9.5, weight: .bold, design: .rounded).monospacedDigit())
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(.white.opacity(active ? 0.22 : 0.1), in: Capsule())
                        .contentTransition(.numericText(value: Double(count)))
                }
            }
            .foregroundStyle(active ? .white : silver)
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background {
                if active {
                    Capsule().fill(.white.opacity(0.16)).matchedGeometryEffect(id: "mode", in: glow)
                }
            }
            .contentShape(Capsule())
        }
        .buttonStyle(PressableStyle())
    }
}

/// The last texts copied on the Mac; a click copies one again.
struct ClipboardList: View {
    @ObservedObject var shelf: Shelf
    @State private var copied: UUID?
    @State private var page = 0
    static let visible = 3

    var body: some View {
        if shelf.clips.isEmpty {
            HStack(spacing: 10) {
                Image(systemName: "list.clipboard").font(.system(size: 20, weight: .medium))
                VStack(alignment: .leading, spacing: 2) {
                    Text("Rien de copié pour l’instant").font(.system(size: 12.5, weight: .semibold))
                    Text("Les 10 derniers textes copiés apparaîtront ici. Les mots de passe sont ignorés.")
                        .font(.system(size: 10.5)).foregroundStyle(silver)
                }
            }
            .foregroundStyle(.white.opacity(0.85))
            .frame(maxWidth: .infinity, minHeight: 64)
        } else {
            VStack(spacing: 4) {
                let pages = (shelf.clips.count + Self.visible - 1) / Self.visible
                let current = min(page, pages - 1)
                ForEach(Array(shelf.clips.dropFirst(current * Self.visible).prefix(Self.visible))) { clip in row(clip) }
                HStack(spacing: 8) {
                    if pages > 1 {
                        Button { withAnimation(Hilo.snappy) { page = max(0, current - 1) } } label: { Image(systemName: "chevron.left") }
                            .buttonStyle(PressableStyle()).disabled(current == 0).opacity(current == 0 ? 0.35 : 1)
                        Text("\(current + 1) / \(pages)").monospacedDigit()
                        Button { withAnimation(Hilo.snappy) { page = min(pages - 1, current + 1) } } label: { Image(systemName: "chevron.right") }
                            .buttonStyle(PressableStyle()).disabled(current == pages - 1).opacity(current == pages - 1 ? 0.35 : 1)
                    }
                    Spacer()
                    Button { withAnimation(Hilo.spring) { shelf.clearClips() } } label: { Label("Effacer", systemImage: "trash") }
                        .buttonStyle(.plain)
                }
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(silver)
            }
            .animation(Hilo.spring, value: shelf.clips)
        }
    }

    private func row(_ clip: Shelf.Clip) -> some View {
        Button { copy(clip) } label: {
            HStack(spacing: 8) {
                Image(systemName: copied == clip.id ? "checkmark.circle.fill" : icon(for: clip.text))
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(copied == clip.id ? Hilo.charge : silver)
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: 16)
                Text(clip.text.replacingOccurrences(of: "\n", with: " ⏎ "))
                    .font(.system(size: 11.5, weight: .medium))
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 6)
                Text(clip.date, format: .relative(presentation: .named, unitsStyle: .abbreviated))
                    .font(.system(size: 9.5, weight: .medium))
                    .foregroundStyle(silver.opacity(0.7))
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .help(String(clip.text.prefix(400)))
        .contextMenu {
            Button("Copier") { copy(clip) }
            Button("Retirer de l’historique") { shelf.removeClip(clip) }
        }
    }

    private func copy(_ clip: Shelf.Clip) {
        shelf.copy(clip)
        withAnimation(Hilo.snappy) { copied = shelf.clips.first?.id; page = 0 }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { withAnimation(Hilo.snappy) { copied = nil } }
    }

    private func icon(for text: String) -> String {
        if text.hasPrefix("http://") || text.hasPrefix("https://") { return "link" }
        if text.contains("@"), !text.contains(" "), text.count < 80 { return "at" }
        if text.allSatisfy({ $0.isNumber || $0 == " " || $0 == "+" }) { return "number" }
        return "text.alignleft"
    }
}

private struct ShelfItem: View {
    let url: URL
    @ObservedObject var shelf: Shelf
    @State private var hovering = false

    var body: some View {
        VStack(spacing: 4) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                .resizable()
                .frame(width: 40, height: 40)
                .shadow(color: .black.opacity(0.35), radius: 4, y: 2)
            Text(url.lastPathComponent)
                .font(.system(size: 9.5, weight: .medium))
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(width: 62)
        }
        .padding(6)
        .background(.white.opacity(hovering ? 0.12 : 0.05), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(alignment: .topTrailing) {
            if hovering {
                Button { withAnimation(Hilo.spring) { shelf.remove(url) } } label: {
                    Image(systemName: "xmark.circle.fill").font(.system(size: 13)).symbolRenderingMode(.hierarchical)
                }
                .buttonStyle(PressableStyle())
                .offset(x: 4, y: -4)
                .transition(.scale)
            }
        }
        .scaleEffect(hovering ? 1.05 : 1)
        .onHover { inside in withAnimation(Hilo.snappy) { hovering = inside } }
        .onTapGesture(count: 2) { shelf.open(url) }
        .onDrag { NSItemProvider(contentsOf: url) ?? NSItemProvider() }
        .contextMenu {
            Button("Ouvrir") { shelf.open(url) }
            Button("Afficher dans le Finder") { shelf.reveal(url) }
            Button("Envoyer par AirDrop") { shelf.airDrop([url]) }
            Divider()
            Button("Retirer de l’étagère") { shelf.remove(url) }
        }
        .help(url.lastPathComponent)
    }
}

/// Accepts files dropped anywhere on the island.
struct ShelfDrop: ViewModifier {
    @ObservedObject var shelf: Shelf
    var enabled = true

    @ViewBuilder func body(content: Content) -> some View {
        if !enabled {
            content
        } else {
            drop(content)
        }
    }

    private func drop(_ content: Content) -> some View {
        content.onDrop(of: [UTType.fileURL], isTargeted: $shelf.dropTargeted) { providers in
            for provider in providers {
                _ = provider.loadObject(ofClass: URL.self) { url, _ in
                    guard let url else { return }
                    DispatchQueue.main.async { shelf.add([url]) }
                }
            }
            return !providers.isEmpty
        }
    }
}

// MARK: - Update

struct UpdateCard: View {
    @ObservedObject var updater: Updater

    var body: some View {
        HStack(alignment: .top, spacing: 11) {
            Image(systemName: "sparkles")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(.yellow)
                .symbolEffect(.pulse, options: .repeating)
                .frame(width: 38, height: 38)
                .background(.yellow.opacity(0.15), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            VStack(alignment: .leading, spacing: 5) {
                switch updater.state {
                case .available(let release):
                    Text("Hilo \(release.version) est disponible").font(.system(size: 13, weight: .semibold))
                    if !release.notes.isEmpty {
                        Text(release.notes).font(.system(size: 11)).foregroundStyle(silver).lineLimit(2)
                    }
                    Button("Mettre à jour", action: updater.install).buttonStyle(GlassPillStyle(prominent: true))
                case .downloading(let progress):
                    Text("Téléchargement…").font(.system(size: 13, weight: .semibold))
                    GaugeBar(level: progress, color: .yellow)
                case .installing:
                    Text("Installation… Hilo va redémarrer.").font(.system(size: 13, weight: .semibold))
                    ProgressView().controlSize(.small)
                case .failed(let message):
                    Text(message).font(.system(size: 12, weight: .medium)).fixedSize(horizontal: false, vertical: true)
                default:
                    Text("Recherche de mise à jour…").font(.system(size: 12, weight: .medium))
                }
            }
            Spacer(minLength: 0)
        }
        .padding(11)
        .background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 15, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 15, style: .continuous)
                .strokeBorder(LinearGradient(colors: [.yellow.opacity(0.4), .yellow.opacity(0.06)],
                                             startPoint: .top, endPoint: .bottom), lineWidth: 0.75)
        }
        .animation(Hilo.spring, value: updater.state)
    }
}
