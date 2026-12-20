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
                    hint("calendar.badge.plus", "Active le calendrier dans les réglages pour voir tes prochains rendez-vous.")
                    Button("Réglages", action: openSettings).buttonStyle(GlassPillStyle()).padding(.leading, 24)
                } else if agenda.access == .denied {
                    hint("lock.fill", "Autorise Hilo dans Réglages Système › Confidentialité › Calendriers.")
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
                Text(weather.enabled ? (weather.problem ?? "Météo en chargement…") : "Active la météo dans les réglages.")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(silver)
                    .fixedSize(horizontal: false, vertical: true)
                    .lineLimit(3)
                if !weather.enabled {
                    Button("Réglages", action: openSettings).buttonStyle(GlassPillStyle()).padding(.top, 3)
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
        .frame(maxWidth: .infinity, minHeight: 82)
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
