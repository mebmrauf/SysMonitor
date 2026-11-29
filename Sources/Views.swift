import SwiftUI
import AppKit
import ServiceManagement

// MARK: - Formatting & themes

func bytes(_ b: Double) -> String { ByteCountFormatter.string(fromByteCount: Int64(b), countStyle: .binary) }
/// Splits a rate in bytes/sec into (number, unit) using the user's chosen unit (default MB/s).
func rateParts(_ bytesPerSec: Double) -> (String, String) {
    let unit = UserDefaults.standard.string(forKey: "speedUnit") ?? "MBps"
    let value: Double, label: String
    switch unit {
    case "Mbps": value = bytesPerSec * 8 / 1e6; label = "Mb/s"
    case "KBps": value = bytesPerSec / 1e3; label = "KB/s"
    default:     value = bytesPerSec / 1e6; label = "MB/s"
    }
    let num = value < 10 ? String(format: "%.2f", value) : value < 100 ? String(format: "%.1f", value) : String(format: "%.0f", value)
    return (num, label)
}
func formatRate(_ bytesPerSec: Double) -> String {
    let p = rateParts(bytesPerSec)
    return "\(p.0) \(p.1)"
}
let speedUnits: [(key: String, label: String)] = [("MBps", "MB/s"), ("Mbps", "Mb/s"), ("KBps", "KB/s")]

struct Theme {
    let a: [Color]   // CPU / primary
    let b: [Color]   // Memory / secondary
    let swatch: Color
}

let themeNames = ["ocean", "sunset", "forest", "grape", "mono"]
func theme(_ n: String) -> Theme {
    switch n {
    case "sunset": return Theme(a: [.orange, .red], b: [.yellow, .pink], swatch: .orange)
    case "forest": return Theme(a: [.mint, .green], b: [.teal, .cyan], swatch: .green)
    case "mono":   return Theme(a: [Color(white: 0.95), Color(white: 0.6)], b: [Color(white: 0.75), Color(white: 0.45)], swatch: .gray)
    case "grape":  return Theme(a: [.purple, .indigo], b: [.pink, .orange], swatch: .purple)
    default:       return Theme(a: [.cyan, .blue], b: [.purple, .pink], swatch: .cyan)
    }
}

func levelColors(_ v: Double, _ base: [Color]) -> [Color] {
    v > 0.9 ? [.orange, .red] : v > 0.75 ? [.yellow, .orange] : base
}

// MARK: - Glass styling

struct Glass: ViewModifier {
    var radius: CGFloat = 18
    func body(content: Content) -> some View {
        content
            .padding(12)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .background(LinearGradient(colors: [.white.opacity(0.10), .white.opacity(0.02)], startPoint: .topLeading, endPoint: .bottomTrailing),
                        in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous)
                .strokeBorder(LinearGradient(colors: [.white.opacity(0.55), .white.opacity(0.06), .white.opacity(0.25)],
                                             startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 0.8))
            .shadow(color: .black.opacity(0.18), radius: 8, y: 4)
    }
}
extension View { func glass(_ r: CGFloat = 18) -> some View { modifier(Glass(radius: r)) } }

struct GlassButton: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 11, weight: .medium, design: .rounded))
            .padding(.horizontal, 12).padding(.vertical, 6)
            .background(.ultraThinMaterial, in: Capsule())
            .overlay(Capsule().strokeBorder(.white.opacity(0.3), lineWidth: 0.6))
            .opacity(configuration.isPressed ? 0.6 : 1)
    }
}

struct SectionTitle: View {
    let icon: String, text: String, color: Color
    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: icon).font(.system(size: 11, weight: .bold)).foregroundStyle(color)
            Text(text).font(.system(size: 12, weight: .semibold, design: .rounded))
        }
    }
}

// MARK: - Charts

struct LineChart: View {
    let series: [[Double]]
    let colors: [[Color]]
    let maxValue: Double
    var body: some View {
        GeometryReader { g in
            ZStack {
                ForEach(0..<series.count, id: \.self) { idx in
                    let data = series[idx]
                    let c = colors[idx]
                    Path { p in
                        p.move(to: CGPoint(x: 0, y: g.size.height))
                        for (i, v) in data.enumerated() { p.addLine(to: pt(i, v, data.count, g.size)) }
                        p.addLine(to: CGPoint(x: g.size.width, y: g.size.height)); p.closeSubpath()
                    }.fill(LinearGradient(colors: [c[0].opacity(0.28), .clear], startPoint: .top, endPoint: .bottom))
                    Path { p in
                        for (i, v) in data.enumerated() {
                            i == 0 ? p.move(to: pt(i, v, data.count, g.size)) : p.addLine(to: pt(i, v, data.count, g.size))
                        }
                    }.stroke(LinearGradient(colors: c, startPoint: .leading, endPoint: .trailing),
                             style: StrokeStyle(lineWidth: 1.7, lineCap: .round, lineJoin: .round))
                }
            }
        }
    }
    func pt(_ i: Int, _ v: Double, _ n: Int, _ size: CGSize) -> CGPoint {
        let f = maxValue > 0 ? min(v / maxValue, 1) : 0
        return CGPoint(x: size.width * CGFloat(i) / CGFloat(max(n - 1, 1)), y: size.height * (1 - CGFloat(f)))
    }
}

func netScale(_ a: [Double], _ b: [Double]) -> Double { max(100_000, (a + b).max() ?? 0) }

// MARK: - Components

struct Ring: View {
    let title: String, value: Double, sub: String, colors: [Color]
    var body: some View {
        let c = levelColors(value, colors)
        let pct = Int(value * 100)
        VStack(spacing: 8) {
            ZStack {
                Circle().stroke(.white.opacity(0.12), lineWidth: 9)
                Circle().trim(from: 0, to: CGFloat(min(max(value, 0.001), 1)))
                    .stroke(LinearGradient(colors: c, startPoint: .topLeading, endPoint: .bottomTrailing),
                            style: StrokeStyle(lineWidth: 9, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                VStack(spacing: 0) {
                    Text("\(pct)")
                        .font(.system(size: 26, weight: .semibold, design: .rounded)).monospacedDigit()
                        .contentTransition(.numericText(value: Double(pct)))
                    Text("%").font(.system(size: 10, weight: .medium, design: .rounded)).foregroundStyle(.secondary)
                }
            }
            .frame(width: 84, height: 84)
            .animation(.smooth(duration: 0.7), value: value)
            VStack(spacing: 1) {
                Text(title).font(.system(size: 12, weight: .semibold, design: .rounded))
                Text(sub).font(.system(size: 10, design: .rounded)).foregroundStyle(.secondary)
            }
        }.frame(maxWidth: .infinity).glass()
    }
}

struct Pill: View {
    let icon: String, text: String, color: Color
    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: icon).font(.system(size: 10, weight: .bold)).foregroundStyle(color)
            Text(text).font(.system(size: 11, weight: .medium, design: .rounded).monospacedDigit())
                .contentTransition(.numericText())
        }
        .frame(maxWidth: .infinity).padding(.vertical, 7)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(Capsule().strokeBorder(.white.opacity(0.25), lineWidth: 0.6))
    }
}

struct NetworkCard: View {
    @ObservedObject var m: Monitor
    @AppStorage("speedUnit") var unitPref = "MBps"  // re-render when unit changes
    let th: Theme
    let compact: Bool
    var body: some View {
        let s = m.s
        VStack(spacing: 10) {
            HStack {
                SectionTitle(icon: "network", text: "Network", color: th.a[0])
                Spacer()
                if let r = m.wifiRSSI {
                    HStack(spacing: 4) {
                        Image(systemName: "wifi", variableValue: min(max(Double(r + 90) / 50, 0.1), 1)).font(.system(size: 11))
                        Text(m.wifiSSID ?? "Wi-Fi").font(.system(size: 10, design: .rounded))
                        Text("\(r) dBm").font(.system(size: 10, design: .rounded)).foregroundStyle(.secondary)
                    }
                }
            }
            HStack(spacing: 8) {
                Pill(icon: "arrow.down", text: formatRate(s.down), color: th.a[0])
                Pill(icon: "arrow.up", text: formatRate(s.up), color: th.b[1])
            }
            if !compact {
                LineChart(series: [m.downHistory, m.upHistory], colors: [th.a, th.b],
                          maxValue: netScale(m.downHistory, m.upHistory))
                    .frame(height: 38)
                VStack(alignment: .leading, spacing: 3) {
                    infoRow("Local IP", m.localIP ?? "—")
                    infoRow("Public IP", m.publicIP ?? "—")
                    if let r = m.wifiRate { infoRow("Link speed", formatRate(r * 1e6 / 8)) }
                }
            }
        }.glass()
    }
    func infoRow(_ k: String, _ v: String) -> some View {
        HStack {
            Text(k).font(.system(size: 10.5, design: .rounded)).foregroundStyle(.secondary)
            Spacer()
            Text(v).font(.system(size: 10.5, weight: .medium, design: .rounded).monospacedDigit()).textSelection(.enabled)
        }
    }
}

struct TemperatureCard: View {
    @ObservedObject var m: Monitor
    let th: Theme
    var thermalText: (String, Color) {
        switch m.thermal {
        case .nominal: return ("Normal", .green)
        case .fair: return ("Warm", .yellow)
        case .serious: return ("Hot · throttling", .orange)
        case .critical: return ("Critical", .red)
        @unknown default: return ("Unknown", .gray)
        }
    }
    var body: some View {
        let t = m.temp
        let frac = t.map { min(max(($0 - 30) / 70, 0), 1) } ?? 0
        VStack(spacing: 10) {
            HStack {
                SectionTitle(icon: "thermometer.medium", text: "Temperature", color: .orange)
                Spacer()
                HStack(spacing: 5) {
                    Circle().fill(thermalText.1).frame(width: 7, height: 7)
                    Text(thermalText.0).font(.system(size: 10.5, weight: .medium, design: .rounded))
                }
            }
            if let t {
                HStack(alignment: .firstTextBaseline) {
                    Text("\(Int(t.rounded()))")
                        .font(.system(size: 30, weight: .semibold, design: .rounded)).monospacedDigit()
                        .contentTransition(.numericText(value: t))
                    Text("°C").font(.system(size: 13, weight: .medium, design: .rounded)).foregroundStyle(.secondary)
                    Spacer()
                    Text("hottest sensor").font(.system(size: 10, design: .rounded)).foregroundStyle(.secondary)
                }
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(.white.opacity(0.12))
                        Capsule().fill(LinearGradient(colors: levelColors(frac + 0.15, [.green, .yellow]), startPoint: .leading, endPoint: .trailing))
                            .frame(width: max(8, g.size.width * CGFloat(frac)))
                    }
                }.frame(height: 7).animation(.smooth(duration: 0.7), value: frac)
            } else {
                Text("Temperature sensors unavailable on this Mac.")
                    .font(.system(size: 10.5, design: .rounded)).foregroundStyle(.secondary)
            }
            ForEach(0..<m.fans.count, id: \.self) { i in
                HStack {
                    Image(systemName: "fan").font(.system(size: 11)).foregroundStyle(th.a[0])
                    Text(m.fans.count > 1 ? "Fan \(i + 1)" : "Fan").font(.system(size: 11, design: .rounded))
                    Spacer()
                    Text("\(Int(m.fans[i].rpm)) rpm").font(.system(size: 11, weight: .medium, design: .rounded).monospacedDigit())
                }
            }
        }.glass()
    }
}

struct ProcessCard: View {
    @ObservedObject var m: Monitor
    let th: Theme
    @AppStorage("procTab") var tab = "cpu"
    var body: some View {
        let items = tab == "cpu" ? m.topCPU : m.topMem
        VStack(spacing: 8) {
            HStack {
                SectionTitle(icon: "list.number", text: "Top Processes", color: th.b[0])
                Spacer()
                Picker("", selection: $tab) {
                    Text("CPU").tag("cpu"); Text("Memory").tag("mem")
                }.pickerStyle(.segmented).labelsHidden().frame(width: 120)
            }
            ForEach(items) { it in
                HStack(spacing: 8) {
                    Text(it.name).font(.system(size: 11.5, design: .rounded)).lineLimit(1)
                    Spacer()
                    Text(tab == "cpu" ? String(format: "%.1f%%", it.cpu) : bytes(it.rss))
                        .font(.system(size: 11, weight: .medium, design: .rounded).monospacedDigit())
                        .foregroundStyle(.secondary)
                    Button { m.quit(it) } label: {
                        Image(systemName: "xmark.circle.fill").font(.system(size: 13)).foregroundStyle(.secondary)
                    }.buttonStyle(.plain).help("Quit \(it.name)")
                }
            }
            if items.isEmpty { Text("Loading…").font(.system(size: 10.5, design: .rounded)).foregroundStyle(.secondary) }
        }.glass()
    }
}

struct SpeedTestCard: View {
    @ObservedObject var m: Monitor
    @AppStorage("speedUnit") var unitPref = "MBps"  // re-render when unit changes
    let th: Theme
    var body: some View {
        VStack(spacing: 10) {
            HStack {
                SectionTitle(icon: "speedometer", text: "Speed Test", color: .mint)
                Spacer()
                Button(action: { m.runSpeedTest() }) {
                    if case .running = m.test { Text("Testing…") } else { Text("Run test") }
                }.buttonStyle(GlassButton())
            }
            switch m.test {
            case .idle:
                Text("Measure your real download and upload speed.")
                    .font(.system(size: 10.5, design: .rounded)).foregroundStyle(.secondary)
            case .running:
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Running, takes about 15 seconds…").font(.system(size: 10.5, design: .rounded)).foregroundStyle(.secondary)
                }
            case .done(let d, let u, let rtt):
                HStack(spacing: 8) {
                    result("arrow.down", rateParts(d / 8), th.a[0])
                    result("arrow.up", rateParts(u / 8), th.b[1])
                    if let r = rtt { result("timer", (String(format: "%.0f", r), "ms"), .mint) }
                }
            case .failed(let msg):
                Text(msg).font(.system(size: 10.5, design: .rounded)).foregroundStyle(.red)
            }
        }.glass()
    }
    func result(_ icon: String, _ p: (String, String), _ c: Color) -> some View {
        VStack(spacing: 2) {
            Image(systemName: icon).font(.system(size: 10, weight: .bold)).foregroundStyle(c)
            Text(p.0).font(.system(size: 18, weight: .semibold, design: .rounded)).monospacedDigit()
            Text(p.1).font(.system(size: 9.5, design: .rounded)).foregroundStyle(.secondary)
        }.frame(maxWidth: .infinity)
    }
}

struct SettingsCard: View {
    @ObservedObject var m: Monitor
    @AppStorage("theme") var themeName = "ocean"
    @AppStorage("compact") var compact = false
    @AppStorage("interval") var interval = 2.0
    @AppStorage("speedUnit") var speedUnit = "MBps"
    @AppStorage("tempAlerts") var tempAlerts = false
    @AppStorage("tempThreshold") var tempThreshold = 90.0
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle(icon: "slider.horizontal.3", text: "Settings", color: .secondary)
            HStack {
                Text("Theme").font(.system(size: 11, design: .rounded))
                Spacer()
                HStack(spacing: 8) {
                    ForEach(themeNames, id: \.self) { n in
                        Button { themeName = n } label: {
                            Circle().fill(LinearGradient(colors: theme(n).a, startPoint: .topLeading, endPoint: .bottomTrailing))
                                .frame(width: 18, height: 18)
                                .overlay(Circle().strokeBorder(.white.opacity(themeName == n ? 0.95 : 0.25), lineWidth: themeName == n ? 2 : 0.6))
                        }.buttonStyle(.plain)
                    }
                }
            }
            Toggle("Compact mode", isOn: $compact)
            HStack {
                Text("Speed unit").font(.system(size: 11, design: .rounded))
                Spacer()
                Picker("", selection: $speedUnit) {
                    ForEach(speedUnits, id: \.key) { Text($0.label).tag($0.key) }
                }.pickerStyle(.segmented).labelsHidden().frame(width: 150)
            }
            HStack {
                Text("Update every").font(.system(size: 11, design: .rounded))
                Spacer()
                Picker("", selection: $interval) {
                    Text("1s").tag(1.0); Text("2s").tag(2.0); Text("5s").tag(5.0)
                }.pickerStyle(.segmented).labelsHidden().frame(width: 130)
            }
            Toggle("Alert when Mac runs hot", isOn: $tempAlerts)
            if tempAlerts {
                Stepper(value: $tempThreshold, in: 70...105, step: 5) {
                    Text("Alert at \(Int(tempThreshold))°C").font(.system(size: 11, design: .rounded))
                }
            }
            Toggle("Launch at login", isOn: Binding(
                get: { m.loginEnabled },
                set: { on in
                    do { if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() } } catch {}
                    m.loginEnabled = SMAppService.mainApp.status == .enabled
                }))
        }
        .font(.system(size: 11, design: .rounded))
        .toggleStyle(.switch).controlSize(.small)
        .glass()
    }
}

// MARK: - Panel

struct HeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

struct ContentView: View {
    @ObservedObject var m: Monitor
    @AppStorage("theme") var themeName = "ocean"
    @AppStorage("compact") var compact = false

    var body: some View {
        let s = m.s
        let th = theme(themeName)
        let maxH = min(680, (NSScreen.main?.visibleFrame.height ?? 800) - 40)
        ZStack {
            Circle().fill(th.a[1].opacity(0.35)).frame(width: 190).blur(radius: 55).offset(x: -90, y: -140)
            Circle().fill(th.b[0].opacity(0.30)).frame(width: 190).blur(radius: 55).offset(x: 100, y: 40)
            Circle().fill(th.a[0].opacity(0.25)).frame(width: 160).blur(radius: 50).offset(x: -60, y: 190)

            VStack(spacing: 10) {
                HStack(spacing: 6) {
                    Image(systemName: "waveform.path.ecg").font(.system(size: 12, weight: .bold)).foregroundStyle(th.a[0])
                    Text("System Monitor").font(.system(size: 14, weight: .bold, design: .rounded))
                    Spacer()
                    Button { m.showSettings.toggle() } label: {
                        Image(systemName: m.showSettings ? "gearshape.fill" : "gearshape")
                            .font(.system(size: 14)).foregroundStyle(m.showSettings ? th.a[0] : .secondary)
                            .frame(width: 30, height: 26)
                            .contentShape(Rectangle())
                    }.buttonStyle(.plain)
                }.padding(.horizontal, 4)

                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 10) {
                        if m.showSettings { SettingsCard(m: m) }
                        HStack(spacing: 10) {
                            Ring(title: "CPU", value: s.cpu, sub: "\(ProcessInfo.processInfo.activeProcessorCount) cores", colors: th.a)
                            Ring(title: "Memory", value: s.memUsed / s.memTotal, sub: "\(bytes(s.memUsed)) used", colors: th.b)
                        }
                        if !compact {
                            LineChart(series: [m.cpuHistory], colors: [th.a], maxValue: 1)
                                .frame(height: 34).glass(14)
                        }
                        NetworkCard(m: m, th: th, compact: compact)
                        TemperatureCard(m: m, th: th)
                        if !compact {
                            ProcessCard(m: m, th: th)
                            SpeedTestCard(m: m, th: th)
                        }
                    }
                    .padding(.horizontal, 6)
                    .padding(.vertical, 8)
                    .background(GeometryReader { g in
                        Color.clear.preference(key: HeightKey.self, value: g.size.height)
                    })
                }
                .frame(height: min(max(m.contentHeight, 120), maxH - 100))
                .onPreferenceChange(HeightKey.self) { h in
                    DispatchQueue.main.async { if abs(m.contentHeight - h) > 1 { m.contentHeight = h } }
                }

                HStack {
                    Button("Activity Monitor") {
                        NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Utilities/Activity Monitor.app"))
                    }
                    Spacer()
                    Button("Quit") { NSApp.terminate(nil) }
                }.buttonStyle(GlassButton())
            }
            .padding(16)
        }
        .frame(width: 360)
        .clipped()
    }
}

// MARK: - Menu bar label (mini graph + speeds)

struct MenuBarLabelView: View {
    let down: [Double], up: [Double]
    let d: Double, u: Double
    var body: some View {
        HStack(spacing: 5) {
            LineChart(series: [down, up], colors: [[.black, .black], [.black.opacity(0.5), .black.opacity(0.5)]],
                      maxValue: netScale(down, up))
                .frame(width: 32, height: 13)
            VStack(alignment: .leading, spacing: -1) {
                Text("↓ \(formatRate(d))").frame(width: 66, alignment: .leading)
                Text("↑ \(formatRate(u))").frame(width: 66, alignment: .leading)
            }
            .font(.system(size: 9, weight: .medium, design: .rounded).monospacedDigit())
        }
        .foregroundStyle(.black)
        .padding(.vertical, 1)
    }
}

@MainActor func menuBarImage(_ m: Monitor) -> NSImage {
    let r = ImageRenderer(content: MenuBarLabelView(down: m.downHistory, up: m.upHistory, d: m.s.down, u: m.s.up))
    r.scale = NSScreen.main?.backingScaleFactor ?? 2
    let img = r.nsImage ?? NSImage(size: NSSize(width: 1, height: 1))
    img.isTemplate = true
    return img
}
