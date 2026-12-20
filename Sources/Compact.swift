import SwiftUI

/// What the slim island shows around the notch, most urgent first.
enum Glance: Hashable {
    case notice, update, call, accessory, gauge, power, quickTimer, clock, event, music, video, idle, none

    static func current(activities: Activities, music: Music, video: BrowserVideo, devices: Devices,
                        agenda: Agenda, updater: Updater, prefs: Preferences, now: Date = Date()) -> Glance {
        if activities.notice != nil { return .notice }
        if updater.announcing, updater.available != nil { return .update }
        if devices.call != nil { return .call }
        if devices.accessory != nil { return .accessory }
        if devices.gauge != nil { return .gauge }
        if activities.power != nil { return .power }
        if activities.quickTimer != nil { return .quickTimer }
        if activities.clock?.running == true { return .clock }
        if agenda.imminent(now: now) != nil { return .event }
        if activities.musicLiveActivity, music.track?.playing == true { return .music }
        if video.current?.playing == true { return .video }
        if prefs.idleGlance { return .idle }
        return .none
    }

    /// Extra width beside the notch so the content never hides under it.
    var extraWidth: CGFloat {
        switch self {
        case .notice, .update: 60
        case .call: 72
        case .accessory, .gauge, .event: 96
        case .power: 84
        case .quickTimer, .clock: 64
        case .idle: 56
        case .music, .video, .none: 0
        }
    }
}

struct CompactActivityView: View {
    @ObservedObject var activities: Activities
    @ObservedObject var music: Music
    @ObservedObject var video: BrowserVideo
    @ObservedObject var devices: Devices
    @ObservedObject var agenda: Agenda
    @ObservedObject var weather: Weather
    @ObservedObject var updater: Updater
    @ObservedObject var prefs: Preferences
    var hasNotch: Bool

    private var glance: Glance {
        .current(activities: activities, music: music, video: video, devices: devices,
                 agenda: agenda, updater: updater, prefs: prefs)
    }

    var body: some View {
        let glance = glance
        TimelineView(.periodic(from: .now, by: 1)) { context in
            HStack(spacing: 8) {
                if hasNotch && activities.compactShifted {
                    // Menus on the left: everything moves to the right of the camera.
                    Spacer(minLength: 0)
                    leading(glance, now: context.date)
                    trailing(glance, now: context.date)
                } else {
                    leading(glance, now: context.date)
                    if hasNotch { Spacer(minLength: 0) } else { middle(glance).frame(maxWidth: .infinity) }
                    trailing(glance, now: context.date)
                }
            }
        }
        .padding(.horizontal, 11)
        .padding(.top, hasNotch ? 0 : 1)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .id(glance)
        .transition(.lift)
        .animation(Hilo.spring, value: glance)
        .accessibilityElement(children: .combine)
    }

    // MARK: Leading

    @ViewBuilder private func leading(_ glance: Glance, now: Date) -> some View {
        switch glance {
        case .notice:
            if let notice = activities.notice {
                Image(systemName: notice.kind.symbol + ".fill")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(noticeColor(notice))
                    .symbolEffect(.bounce, options: .repeat(2), value: notice.title)
            }
        case .update:
            Image(systemName: "sparkles").font(.system(size: 12, weight: .bold)).foregroundStyle(.yellow)
                .symbolEffect(.pulse, options: .repeating)
        case .call:
            if let call = devices.call {
                HStack(spacing: 4) {
                    Circle().fill(call.camera ? .green : .orange).frame(width: 7, height: 7)
                        .shadow(color: call.camera ? .green : .orange, radius: 4)
                    Image(systemName: call.camera ? "video.fill" : "mic.fill")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(call.camera ? .green : .orange)
                }
            }
        case .accessory:
            if let accessory = devices.accessory {
                Image(systemName: accessory.icon)
                    .font(.system(size: 13, weight: .semibold))
                    .symbolEffect(.bounce, value: accessory.name)
            }
        case .gauge:
            if let gauge = devices.gauge {
                Image(systemName: gauge.icon)
                    .font(.system(size: 12, weight: .semibold))
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: 20)
            }
        case .power:
            if let power = activities.power {
                Image(systemName: power.kind == .pluggedIn ? "bolt.fill" : "exclamationmark.triangle.fill")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(power.kind == .pluggedIn ? Hilo.charge : Hilo.danger)
                    .symbolEffect(.bounce, value: power.level)
            }
        case .quickTimer:
            if let timer = activities.quickTimer {
                TimerRing(progress: 1 - timer.remaining(at: now) / timer.total, color: Hilo.warning)
                    .frame(width: 15, height: 15)
            }
        case .clock:
            Image(systemName: activities.clock?.symbol ?? "timer")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Hilo.warning)
                .symbolEffect(.pulse, options: .repeating)
        case .event:
            if let event = agenda.imminent(now: now) {
                RoundedRectangle(cornerRadius: 1.5).fill(Color(nsColor: event.color)).frame(width: 3, height: 15)
                Image(systemName: "calendar").font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Color(nsColor: event.color))
            }
        case .music:
            Cover(image: music.artwork?.image, size: 21)
                .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                .shadow(color: (music.artwork?.tint.map { Color(nsColor: $0) } ?? .clear).opacity(0.7), radius: 5)
        case .video:
            VideoThumbnail(image: video.artwork?.image)
                .frame(width: 30, height: 18)
                .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
        case .idle:
            Text(now, format: .dateTime.hour().minute())
                .font(.system(size: 12, weight: .semibold, design: .rounded).monospacedDigit())
                .contentTransition(.numericText())
        case .none:
            EmptyView()
        }
    }

    // MARK: Middle (only without a notch)

    @ViewBuilder private func middle(_ glance: Glance) -> some View {
        let text: String? = switch glance {
        case .music: music.track?.title
        case .video: video.current?.title
        case .notice: activities.notice?.heading
        case .update: updater.available.map { "Hilo \($0.version) disponible" }
        case .call: devices.call?.app
        case .accessory: devices.accessory?.name
        case .power: activities.power?.kind == .pluggedIn ? "En charge" : "Batterie faible"
        case .quickTimer: "Minuteur"
        case .clock: activities.clock?.title
        case .event: agenda.imminent()?.title
        case .gauge: devices.gauge?.kind == .brightness ? "Luminosité" : "Volume"
        case .idle: weather.report?.place
        case .none: nil
        }
        if let text {
            Marquee(text: text, font: .system(size: 11, weight: .semibold), speed: 22)
        }
    }

    // MARK: Trailing

    @ViewBuilder private func trailing(_ glance: Glance, now: Date) -> some View {
        switch glance {
        case .notice:
            if let notice = activities.notice, hasNotch {
                Text(notice.kind == .message ? "Message" : notice.kind == .call ? "Appel" : "Alerte")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(noticeColor(notice))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
        case .update:
            Text("Mise à jour").font(.system(size: 10.5, weight: .semibold)).foregroundStyle(.yellow).lineLimit(1)
        case .call:
            if let call = devices.call {
                Text(Hilo.time(now.timeIntervalSince(call.since)))
                    .font(.system(size: 11.5, weight: .semibold, design: .rounded).monospacedDigit())
                    .foregroundStyle(call.camera ? .green : .orange)
                    .contentTransition(.numericText())
            }
        case .accessory:
            if let accessory = devices.accessory {
                if let level = accessory.lowestBattery {
                    BatteryGlyph(level: level, charging: false)
                } else {
                    Text("Connecté").font(.system(size: 10.5, weight: .semibold)).foregroundStyle(silver)
                }
            }
        case .gauge:
            if let gauge = devices.gauge {
                GaugeBar(level: gauge.muted ? 0 : gauge.level, color: gauge.kind == .brightness ? .yellow : .white)
                    .frame(width: 58)
            }
        case .power:
            if let power = activities.power {
                BatteryGlyph(level: power.level, charging: power.kind == .pluggedIn)
            }
        case .quickTimer:
            if let timer = activities.quickTimer {
                Text(Hilo.time(timer.remaining(at: now).rounded(.up)))
                    .font(.system(size: 12, weight: .semibold, design: .rounded).monospacedDigit())
                    .foregroundStyle(Hilo.warning)
                    .contentTransition(.numericText(countsDown: true))
            }
        case .clock:
            if let clock = activities.clock {
                Text(clock.value)
                    .font(.system(size: 12, weight: .semibold, design: .rounded).monospacedDigit())
                    .foregroundStyle(Hilo.warning)
                    .contentTransition(.numericText(countsDown: !clock.isStopwatch))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }
        case .event:
            if let event = agenda.imminent(now: now) {
                Text(event.start > now ? "dans \(max(1, Int(event.start.timeIntervalSince(now) / 60))) min" : "maintenant")
                    .font(.system(size: 11, weight: .semibold, design: .rounded).monospacedDigit())
                    .foregroundStyle(Color(nsColor: event.color))
                    .lineLimit(1)
            }
        case .music:
            AudioBars(playing: music.track?.playing == true, color: Hilo.accent(music.artwork?.tint), height: 12)
        case .video:
            AudioBars(playing: video.current?.playing == true, color: Hilo.accent(video.artwork?.tint), count: 3, height: 11)
        case .idle:
            if let report = weather.report {
                HStack(spacing: 3) {
                    Image(systemName: report.symbol).symbolRenderingMode(.multicolor)
                    Text("\(report.temperature)°").monospacedDigit()
                }
                .font(.system(size: 11.5, weight: .semibold, design: .rounded))
            } else {
                Text(now, format: .dateTime.weekday(.abbreviated).day())
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .foregroundStyle(silver)
            }
        case .none:
            EmptyView()
        }
    }

    private func noticeColor(_ notice: ActivityNotice) -> Color {
        notice.kind == .message ? .cyan : notice.kind == .call ? .green : .orange
    }
}

struct GaugeBar: View {
    let level: Double
    let color: Color

    var body: some View {
        GeometryReader { bar in
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.2))
                Capsule().fill(color).frame(width: max(4, bar.size.width * level.clamped(0, 1)))
                    .shadow(color: color.opacity(0.6), radius: 3)
            }
        }
        .frame(height: 5)
        .animation(Hilo.snappy, value: level)
    }
}

struct TimerRing: View {
    let progress: Double
    let color: Color

    var body: some View {
        ZStack {
            Circle().stroke(color.opacity(0.25), lineWidth: 2.5)
            Circle().trim(from: 0, to: max(0.001, 1 - progress))
                .stroke(color, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.linear(duration: 1), value: progress)
        }
    }
}
