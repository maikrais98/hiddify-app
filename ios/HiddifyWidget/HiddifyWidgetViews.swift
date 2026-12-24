//
//  HiddifyWidgetViews.swift
//  HiddifyWidget
//
//  Eclipse faces for Home and the Lock Screen. WidgetKit redraws these on timeline reload.

import SwiftUI

// MARK: - Data

/// What a widget shows: the app's snapshot, with fallbacks for a widget added before the app ran.
struct WidgetData {
    var snapshot: WidgetSnapshot

    /// off, connecting, disconnecting, waiting, error, on, unavailable
    var status: String { snapshot.status ?? "off" }
    var running: Bool { ["on", "waiting", "error"].contains(status) }
    var busy: Bool { status == "connecting" || status == "disconnecting" }
    var rtl: Bool { snapshot.rtl ?? false }

    func label(_ key: String) -> String { snapshot.l?[key] ?? Self.defaultLabels[key] ?? key }

    var statusText: String {
        if let text = snapshot.statusText, !text.isEmpty { return text }
        return label(["off", "connecting", "disconnecting"].contains(status) ? status : "on")
    }

    var profile: String? { snapshot.profile }
    var proxy: String? { snapshot.proxy }
    var proxyFaded: Bool { snapshot.proxyStale ?? false }

    /// The line over the proxy's name, as the app's proxy card: "VLESS · REALITY · Lowest ping".
    var proxyDetail: String? {
        let parts = [snapshot.type, snapshot.group].compactMap { $0 }.filter { !$0.isEmpty }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// The delay shown: only while the core runs and once it was measured.
    var ping: Int? {
        guard running, let ping = snapshot.ping, ping > 0 else { return nil }
        return ping
    }

    var pingTimeout: Bool { (ping ?? 0) >= 65000 }

    var pingColor: Color {
        guard let ping else { return Palette.secondary }
        if pingTimeout || ping >= 1500 { return Palette.bad }
        return ping >= 800 ? Palette.mid : Palette.good
    }

    /// The Eclipse power button state.
    var look: Palette.Look {
        switch status {
        case "on": return pingTimeout ? .degraded : .on
        case "error": return .error
        case "waiting": return .degraded
        case "connecting", "disconnecting": return .busy
        default: return .off
        }
    }

    /// What a tap on the power button does.
    var actionText: String { status == "unavailable" ? statusText : label(running || busy ? "disconnect" : "connect") }

    // taps, handled by lib/features/home_widget/home_widget_links.dart
    var homeURL: URL { Self.link("home") }
    var toggleURL: URL {
        if profile == nil { return Self.link("add") }
        return status == "unavailable" ? homeURL : Self.link(running || busy ? "disconnect" : "connect")
    }
    var profilesURL: URL { Self.link(profile == nil ? "add" : "profiles") }
    var proxiesURL: URL { Self.link("proxies") }
    /// The 2x2's only tap before iOS 17, the toggle; from 17 its power button toggles and the rest
    /// opens the app.
    var smallFaceURL: URL {
        if #available(iOS 17.0, *), profile != nil { return homeURL }
        return toggleURL
    }

    private static func link(_ action: String) -> URL { URL(string: "hiddify://widget/\(action)")! }

    private static let defaultLabels = [
        "off": "Tap to connect",
        "connecting": "Connecting…",
        "disconnecting": "Disconnecting…",
        "on": "Connected",
        "profile": "Profile",
        "proxy": "Active proxy",
        "connect": "Connect",
        "disconnect": "Disconnect",
        "timeout": "Timeout",
        "insecure": "Not secure",
        "addProfile": "Add profile",
        "ping": "Ping",
    ]

    /// For the widget gallery and the placeholder.
    static let sample: WidgetData = {
        var s = WidgetSnapshot()
        s.status = "on"
        s.statusText = "Подключено"
        s.ping = 24
        s.profile = "Akonit Premium"
        s.proxy = "Хельсинки"
        s.flag = "🇫🇮"
        s.usage = 0.38
        s.usageText = "11,4 ГБ / 30 ГБ"
        s.remainText = "Осталось 18 дней"
        s.l = ["off": "Нажмите для подключения", "on": "Подключено", "ping": "Пинг"]
        return WidgetData(snapshot: s)
    }()
}

// MARK: - Look

enum Palette {
    static let canvas = Color(hex: 0x08060D)
    static let carbon = Color(hex: 0x19171F)
    static let outline = Color.white.opacity(0.095)
    static let pink = Color(hex: 0xFF78BA)
    static let text = Color(hex: 0xFFFAFA)
    static let secondary = Color(hex: 0xDED9E4)
    static let muted = Color(hex: 0xC0BDC8)
    static let good = Color(hex: 0x8DE0B5)
    static let mid = Color(hex: 0xEAC586)
    static let bad = Color(hex: 0xF1A6A0)

    enum Look {
        case off, busy, on, degraded, error

        var glyph: Color {
            switch self {
            case .off: return Palette.pink
            case .busy: return Palette.mid
            case .on: return Palette.text
            case .degraded: return Palette.mid
            case .error: return Palette.bad
            }
        }

        var rim: [Color] {
            switch self {
            case .on, .degraded, .error:
                return [0x817EA5, 0x897FE0, 0xB4A5FF, 0xFF85C4, 0xFFEBCE].map(Color.init(hex:))
            case .off, .busy:
                return [0x524E60, 0x64566B, 0x99748A].map(Color.init(hex:))
            }
        }

        var lit: Bool { self == .on || self == .degraded || self == .error }
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255
        )
    }
}

// MARK: - Font

private struct WidgetPersianKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    /// The app shows Persian in Shabnam (AppLocaleX.preferredFontFamily): the widget does too.
    var widgetPersian: Bool {
        get { self[WidgetPersianKey.self] }
        set { self[WidgetPersianKey.self] = newValue }
    }
}

/// The app's font at [size]: Shabnam for Persian, the system's otherwise. Shabnam has Persian
/// letters and digits only; Latin falls back to the system's, as in the app.
private struct WidgetFont: ViewModifier {
    let size: CGFloat
    let weight: Font.Weight
    @Environment(\.widgetPersian) private var persian

    func body(content: Content) -> some View {
        content.font(persian ? .custom("Shabnam FD-WOL", size: size * 1.04).weight(weight) : .system(size: size, weight: weight))
    }
}

extension View {
    /// A changed text fades into the new one when the widget redraws (iOS 16 and up).
    @ViewBuilder func fadesOnChange() -> some View {
        if #available(iOS 16.0, *) {
            contentTransition(.opacity)
        } else {
            self
        }
    }

    func wfont(_ size: CGFloat, _ weight: Font.Weight = .regular) -> some View {
        modifier(WidgetFont(size: size, weight: weight))
    }
}

// MARK: - Pieces

/// A tap target that opens the app at [destination]. Drawn as its label alone when the faces are
/// rendered to images for review (WIDGET_RENDER), where a Link draws nothing.
struct WidgetLink<Label: View>: View {
    let destination: URL
    @ViewBuilder let label: () -> Label

    var body: some View {
        #if WIDGET_RENDER
        label()
        #else
        Link(destination: destination, label: label)
        #endif
    }
}

/// The power button's tap target. From iOS 17 it connects or disconnects in the widget itself
/// (ToggleVPNIntent) and the app stays closed; before, and with no profile yet, it opens the app.
struct WidgetToggle<Label: View>: View {
    let data: WidgetData
    @ViewBuilder let label: () -> Label

    var body: some View {
        #if WIDGET_RENDER
        label()
        #else
        if #available(iOS 17.0, *), data.profile != nil {
            // the system dims the label from the tap until the intent is done and the widget
            // redrawn, so the tap shows at once
            Button(intent: ToggleVPNIntent()) { label().invalidatableContent() }.buttonStyle(.plain)
        } else {
            Link(destination: data.toggleURL, label: label)
        }
        #endif
    }
}

/// Static, overlapping glows keep the canvas legible and carry the Eclipse wave across each size.
struct EclipseBackground: View {
    let running: Bool

    var body: some View {
        GeometryReader { geometry in
            let height = geometry.size.height
            ZStack {
                Palette.canvas
                glow(0x425DD5, opacity: 0.62, at: UnitPoint(x: 0.04, y: 0.37), radius: height * 0.52)
                glow(0xB84558, opacity: 0.64, at: UnitPoint(x: 0.19, y: 0.46), radius: height * 0.44)
                glow(0x7759BD, opacity: 0.42, at: UnitPoint(x: 0.32, y: 0.66), radius: height * 0.51)
                glow(0x4C72DB, opacity: 0.51, at: UnitPoint(x: 1.04, y: 0.52), radius: height * 0.56)
                glow(0xB93E6B, opacity: 0.64, at: UnitPoint(x: 0.97, y: 0.77), radius: height * 0.50)
            }
        }
    }

    private func glow(_ hex: UInt32, opacity: Double, at center: UnitPoint, radius: CGFloat) -> some View {
        let tint = Color(hex: hex)
        return RadialGradient(
            colors: [tint.opacity(opacity), tint.opacity(opacity * 0.4), tint.opacity(0)],
            center: center, startRadius: 0, endRadius: radius
        )
        .opacity(running ? 1 : 0.24)
    }
}

private struct HomeMark: View {
    var body: some View {
        LumaLogo()
            .foregroundStyle(LinearGradient(
                colors: [Color(hex: 0xFFD997), Palette.pink, Color(hex: 0xAB80FF)],
                startPoint: .topTrailing, endPoint: .bottomLeading
            ))
            .frame(width: 15, height: 15)
    }
}

private struct EclipsePowerButton: View {
    let data: WidgetData
    let size: CGFloat

    var body: some View {
        let look = data.look
        ZStack {
            Circle().fill(LinearGradient(
                colors: [0x191622, 0x100C17, 0x1B1020].map(Color.init(hex:)),
                startPoint: .top, endPoint: .bottom
            ))
            Circle().fill(RadialGradient(
                colors: [Color(hex: 0xFF9D96), Color(hex: 0xEF5590).opacity(0.33), .clear],
                center: UnitPoint(x: 0.32, y: 1.1), startRadius: 0, endRadius: size
            ))
            .opacity(look.lit ? 0.8 : 0.15)
            Circle().strokeBorder(LinearGradient(
                colors: look.rim, startPoint: .topTrailing, endPoint: .bottomLeading
            ), lineWidth: look.lit ? 1.4 : 1)
            Image(systemName: "power")
                .font(.system(size: size * 0.38, weight: .medium))
                .foregroundStyle(look.glyph)
        }
        .frame(width: size, height: size)
        .shadow(color: Palette.pink.opacity(look.lit ? 0.25 : 0.06), radius: size * 0.23, y: size * 0.10)
        .overlay {
            if data.busy {
                Circle()
                    .trim(from: 0, to: 0.64)
                    .stroke(Color(hex: 0xFF99C7), style: StrokeStyle(lineWidth: 2, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .padding(-size * 0.06)
                    .transition(.opacity)
            }
        }
        .overlay(alignment: .topLeading) {
            if data.snapshot.chain != nil {
                let badge = size * 0.34
                ChainBadge(data: data, size: badge)
                    .offset(x: size * 0.146 - badge / 2, y: size * 0.146 - badge / 2)
            }
        }
        .accessibilityHidden(true)
    }
}

private struct PowerToggle: View {
    let data: WidgetData
    let size: CGFloat

    var body: some View {
        WidgetToggle(data: data) {
            EclipsePowerButton(data: data, size: size)
                .frame(width: max(44, size), height: max(44, size))
                .contentShape(Rectangle())
        }
        .accessibilityLabel("\(data.actionText), \(data.statusText)")
    }
}

private struct StatusText: View {
    let data: WidgetData
    var size: CGFloat = 14
    var lines = 1

    var body: some View {
        Text(data.statusText)
            .fadesOnChange()
            .wfont(size, .semibold)
            .foregroundStyle(Palette.text)
            .lineLimit(lines)
            .minimumScaleFactor(0.8)
    }
}

private extension WidgetData {
    var pingText: String? {
        ping.map { pingTimeout ? label("timeout") : "\($0) ms" }
    }

    var chainSymbol: String? {
        guard let chain = snapshot.chain else { return nil }
        let state = snapshot.chainState ?? "off"
        if chain == "unblocker" {
            return state == "on" || state == "connecting" ? "door.left.hand.open" : "door.left.hand.closed"
        }
        switch state {
        case "on": return "checkmark.shield.fill"
        case "failed": return "xmark.shield.fill"
        default: return "shield.fill"
        }
    }

    var chainTint: Color {
        switch snapshot.chainState ?? "off" {
        case "failed": return Palette.bad
        case "waiting", "off": return Palette.muted
        default: return snapshot.chain == "unblocker" ? Palette.mid : Palette.good
        }
    }
}

private struct PingText: View {
    let data: WidgetData
    var size: CGFloat = 12

    var body: some View {
        if let ping = data.pingText {
            Text(ping)
                .wfont(size, .semibold)
                .monospacedDigit()
                .foregroundStyle(data.pingColor)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .accessibilityLabel("\(data.label("ping")) \(ping)")
        }
    }
}

private struct ChainBadge: View {
    let data: WidgetData
    let size: CGFloat

    var body: some View {
        if let symbol = data.chainSymbol {
            Image(systemName: symbol)
                .font(.system(size: size * 0.52, weight: .semibold))
                .foregroundStyle(data.chainTint)
                .frame(width: size, height: size)
                .background(Palette.carbon, in: Circle())
                .overlay(Circle().strokeBorder(data.chainTint.opacity(0.55), lineWidth: 1))
        }
    }
}

private extension View {
    func carbonCard(radius: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        return background(Palette.carbon, in: shape)
            .overlay(shape.strokeBorder(Palette.outline, lineWidth: 1).allowsHitTesting(false))
            .clipShape(shape)
    }
}

private struct ProfileDetails: View {
    let data: WidgetData
    var compact = false
    var showMark = false

    var body: some View {
        let warning = data.snapshot.subWarn ?? false
        VStack(alignment: .leading, spacing: compact ? 4 : 6) {
            HStack(spacing: 6) {
                if showMark { HomeMark() }
                if data.profile == nil {
                    Image(systemName: "plus").wfont(11, .semibold)
                }
                Text(data.profile ?? data.label("addProfile"))
                    .wfont(compact ? 13 : 16, .semibold)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Spacer(minLength: 0)
            }
            .foregroundStyle(Palette.text)

            if data.profile != nil, let usage = data.snapshot.usage, usage.isFinite {
                GeometryReader { geometry in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Palette.outline)
                        Capsule()
                            .fill(warning ? Palette.bad : Palette.pink)
                            .frame(width: geometry.size.width * min(max(usage, 0), 1))
                    }
                }
                .frame(height: 4)
                .accessibilityHidden(true)
            }
            if data.profile != nil {
                if #available(iOS 16.0, *), !compact {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 8) {
                            usageText.fixedSize(horizontal: true, vertical: false)
                            Spacer(minLength: 0)
                            remainingText.fixedSize(horizontal: true, vertical: false)
                        }
                        usageLines
                    }
                } else {
                    usageLines
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var usageLines: some View {
        VStack(alignment: .leading, spacing: 3) {
            usageText
            remainingText
        }
    }

    @ViewBuilder private var usageText: some View {
        if let usage = data.snapshot.usageText {
            Text(usage)
                .wfont(compact ? 11 : 12, .medium)
                .foregroundStyle(Palette.secondary)
                .environment(\.layoutDirection, .leftToRight)
                .lineLimit(1)
        }
    }

    @ViewBuilder private var remainingText: some View {
        if let remaining = data.snapshot.remainText {
            Text(remaining)
                .wfont(compact ? 10 : 12)
                .foregroundStyle(data.snapshot.subWarn == true ? Palette.bad : Palette.muted)
                .lineLimit(1)
        }
    }
}

private struct ProxyRow: View {
    let data: WidgetData
    var compact = false

    var body: some View {
        HStack(spacing: 6) {
            if let flag = data.snapshot.flag {
                Text(flag).wfont(compact ? 13 : 22)
            } else {
                Image(systemName: "globe")
                    .wfont(compact ? 12 : 18, .medium)
                    .foregroundStyle(Palette.muted)
            }
            VStack(alignment: .leading, spacing: 2) {
                if data.snapshot.insecure == true || (!compact && data.proxyDetail != nil) {
                    HStack(spacing: 5) {
                        if data.snapshot.insecure == true {
                            Label(data.label("insecure"), systemImage: "lock.open.fill")
                                .wfont(10, .semibold)
                                .foregroundStyle(Palette.bad)
                                .layoutPriority(1)
                        }
                        if !compact, let detail = data.proxyDetail {
                            Text(detail).wfont(11).foregroundStyle(Palette.secondary)
                        }
                    }
                }
                Text(data.proxy ?? data.label("proxy"))
                    .wfont(compact ? 11 : 15, .medium)
                    .foregroundStyle(data.proxyFaded || data.proxy == nil ? Palette.muted : Palette.text)
            }
            .lineLimit(1)
            Spacer(minLength: 0)
            if !compact {
                Image(systemName: "chevron.forward")
                    .wfont(10, .semibold)
                    .foregroundStyle(Palette.muted)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

private struct HopRow: View {
    let data: WidgetData
    var compact = false

    var body: some View {
        if let symbol = data.chainSymbol {
            HStack(spacing: 6) {
                if let flag = data.snapshot.chainFlag { Text(flag) }
                Image(systemName: symbol)
                Text(data.snapshot.chainName ?? "")
                if !compact, let ip = data.snapshot.chainIp {
                    Text(ip).environment(\.layoutDirection, .leftToRight)
                }
            }
            .wfont(compact ? 10 : 11, .semibold)
            .foregroundStyle(data.chainTint)
            .lineLimit(1)
        }
    }
}

private struct ProxyDetails: View {
    let data: WidgetData
    var compact = false

    var body: some View {
        let unblocker = data.snapshot.chain == "unblocker"
        VStack(alignment: .leading, spacing: compact ? 2 : 5) {
            if unblocker { HopRow(data: data, compact: compact) }
            ProxyRow(data: data, compact: compact)
            if !unblocker { HopRow(data: data, compact: compact) }
        }
    }
}

// MARK: - Home Screen

struct SmallFace: View {
    let data: WidgetData

    var body: some View {
        VStack(spacing: 0) {
            HomeMark().frame(maxWidth: .infinity, alignment: .leading)
            Spacer(minLength: 2)
            PowerToggle(data: data, size: 46)
            Spacer(minLength: 4)
            if data.ping != nil {
                if #available(iOS 16.0, *) {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 5) {
                            StatusText(data: data, size: 12).fixedSize()
                            Spacer(minLength: 0)
                            PingText(data: data, size: 11).fixedSize()
                        }
                        stackedStatus
                    }
                } else {
                    stackedStatus
                }
            } else {
                StatusText(data: data, size: 12, lines: 2)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            if let proxy = data.proxy {
                HStack(spacing: 4) {
                    if let flag = data.snapshot.flag { Text(flag) }
                    Text(proxy)
                        .foregroundStyle(data.proxyFaded ? Palette.muted : Palette.secondary)
                }
                .wfont(11)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 3)
            } else if let profile = data.profile {
                Text(profile)
                    .wfont(11)
                    .foregroundStyle(Palette.secondary)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 3)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var stackedStatus: some View {
        VStack(alignment: .leading, spacing: 1) {
            StatusText(data: data, size: 12)
            PingText(data: data, size: 11)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct MediumFace: View {
    let data: WidgetData

    var body: some View {
        HStack(spacing: 10) {
            VStack(spacing: 0) {
                HomeMark().frame(maxWidth: .infinity, alignment: .leading)
                Spacer(minLength: 2)
                PowerToggle(data: data, size: 52)
                Spacer(minLength: 4)
                StatusText(data: data, size: 13)
                PingText(data: data, size: 11).padding(.top, data.ping == nil ? 0 : 2)
            }
            .frame(width: 88)
            .frame(maxHeight: .infinity)

            VStack(alignment: .leading, spacing: 4) {
                WidgetLink(destination: data.profilesURL) { ProfileDetails(data: data, compact: true) }
                Rectangle().fill(Palette.outline).frame(height: 1).accessibilityHidden(true)
                WidgetLink(destination: data.proxiesURL) { ProxyDetails(data: data, compact: true) }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .carbonCard(radius: 16)
        }
    }
}

struct LargeFace: View {
    let data: WidgetData

    var body: some View {
        VStack(spacing: 8) {
            WidgetLink(destination: data.profilesURL) {
                ProfileDetails(data: data, showMark: true)
                    .padding(11)
                    .carbonCard(radius: 16)
            }
            .fixedSize(horizontal: false, vertical: true)
            .layoutPriority(1)

            Group {
                if #available(iOS 16.0, *) {
                    ViewThatFits(in: .vertical) {
                        connection(size: 76)
                        connection(size: 58)
                    }
                } else {
                    connection(size: 58)
                }
            }
            .frame(maxHeight: .infinity)

            WidgetLink(destination: data.proxiesURL) {
                ProxyDetails(data: data)
                    .padding(11)
                    .carbonCard(radius: 16)
            }
            .fixedSize(horizontal: false, vertical: true)
            .layoutPriority(1)
        }
    }

    private func connection(size: CGFloat) -> some View {
        VStack(spacing: 4) {
            PowerToggle(data: data, size: size)
            StatusText(data: data, size: 16)
            PingText(data: data)
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

// MARK: - Lock Screen

struct CircularFace: View {
    let data: WidgetData

    var body: some View {
        VStack(spacing: 3) {
            LumaLogo().frame(width: 17, height: 17)
            if let ping = data.pingText {
                Text(ping)
                    .wfont(11, .semibold)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .accessibilityLabel("\(data.label("ping")) \(ping)")
            }
        }
        .padding(.horizontal, 7)
    }
}

struct RectangularFace: View {
    let data: WidgetData

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 5) {
                LumaLogo().frame(width: 13, height: 13)
                Text(data.statusText).lineLimit(1).minimumScaleFactor(0.8)
            }
            .wfont(14, .semibold)

            if let location = data.proxy ?? data.profile {
                Text([data.snapshot.flag, location].compactMap { $0 }.joined(separator: " "))
                    .wfont(12)
                    .lineLimit(1)
            }
            if let ping = data.pingText {
                Text("\(data.label("ping")) · \(ping)")
                    .wfont(11)
                    .monospacedDigit()
                    .lineLimit(1)
                    .opacity(0.85)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct InlineFace: View {
    let data: WidgetData

    var body: some View {
        Label(
            [data.statusText, data.pingText].compactMap { $0 }.joined(separator: " · "),
            image: LumaLogo.assetName
        )
    }
}
