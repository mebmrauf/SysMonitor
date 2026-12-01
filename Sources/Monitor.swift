import SwiftUI
import AppKit
import Darwin
import CoreWLAN
import UserNotifications

enum SpeedTest {
    case idle, running
    case done(down: Double, up: Double, rtt: Double?)
    case failed(String)
}

struct Stats {
    var cpu = 0.0
    var memUsed = 0.0, memTotal = 1.0
    var down = 0.0, up = 0.0   // bytes/sec
}

struct ProcItem: Identifiable {
    var id: String { name }
    let name: String
    var cpu: Double      // percent
    var rss: Double      // bytes
    var pids: [Int32]
}

final class Monitor: ObservableObject {
    static let histLen = 40

    @Published var s = Stats()
    @Published var downHistory = [Double](repeating: 0, count: histLen)
    @Published var upHistory = [Double](repeating: 0, count: histLen)
    @Published var temp: Double? = nil
    @Published var fans: [(rpm: Double, max: Double)] = []
    @Published var thermal: ProcessInfo.ThermalState = .nominal
    @Published var topCPU: [ProcItem] = []
    @Published var topMem: [ProcItem] = []
    @Published var localIP: String? = nil
    @Published var publicIP: String? = nil
    @Published var wifiRSSI: Int? = nil
    @Published var wifiRate: Double? = nil
    @Published var test: SpeedTest = .idle
    @Published var loginEnabled = false
    @Published var showSettings = false
    @Published var contentHeight: CGFloat = 400

    private var prevTicks: [UInt32]? = nil
    private var prevNet: (UInt64, UInt64)? = nil
    private var lastTime = Date()
    private var timer: Timer?
    private var tick = 0
    private var lastPublicFetch = Date.distantPast
    private var lastAlert = Date.distantPast

    init() {
        _ = readCPU()
        prevNet = readNet()
        lastTime = Date()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in self?.update() }
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.onTick() }
    }

    private func onTick() {
        tick += 1
        let d = UserDefaults.standard.double(forKey: "interval")
        let interval = max(1, Int(d == 0 ? 2 : d))
        if tick % interval == 0 { update() }
    }

    func update() {
        let now = Date()
        let dt = max(now.timeIntervalSince(lastTime), 0.2)
        lastTime = now

        var n = Stats()
        n.cpu = readCPU()
        (n.memUsed, n.memTotal) = readMem()
        let net = readNet()
        if let p = prevNet {
            n.down = Double(net.0 &- p.0) / dt
            n.up = Double(net.1 &- p.1) / dt
        }
        prevNet = net
        s = n
        push(&downHistory, n.down); push(&upHistory, n.up)

        temp = SMC.shared.temperature()
        fans = SMC.shared.fans()
        thermal = ProcessInfo.processInfo.thermalState
        checkAlert()

        refreshProcesses()
        if tick % 10 == 0 || localIP == nil { refreshNetworkInfo() }
    }

    private func push(_ a: inout [Double], _ v: Double) { a.append(v); a.removeFirst() }

    // MARK: sensors

    private func readCPU() -> Double {
        var count: natural_t = 0
        var info: processor_info_array_t?
        var infoCount: mach_msg_type_number_t = 0
        guard host_processor_info(mach_host_self(), PROCESSOR_CPU_LOAD_INFO, &count, &info, &infoCount) == KERN_SUCCESS, let info else { return 0 }
        defer { vm_deallocate(mach_task_self_, vm_address_t(bitPattern: info), vm_size_t(infoCount) * vm_size_t(MemoryLayout<integer_t>.size)) }
        var ticks: [UInt32] = []
        for i in 0..<Int(count) { for k in 0..<4 { ticks.append(UInt32(bitPattern: info[i * 4 + k])) } }
        defer { prevTicks = ticks }
        guard let p = prevTicks, p.count == ticks.count else { return 0 }
        var busy = 0.0, total = 0.0
        for i in 0..<Int(count) {
            let u = Double(ticks[i*4] &- p[i*4]), sy = Double(ticks[i*4+1] &- p[i*4+1])
            let id = Double(ticks[i*4+2] &- p[i*4+2]), ni = Double(ticks[i*4+3] &- p[i*4+3])
            busy += u + sy + ni; total += u + sy + ni + id
        }
        return total > 0 ? busy / total : 0
    }

    private func readMem() -> (Double, Double) {
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
        let r = withUnsafeMutablePointer(to: &stats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
            }
        }
        let total = Double(ProcessInfo.processInfo.physicalMemory)
        guard r == KERN_SUCCESS else { return (0, total) }
        // Matches Activity Monitor's "Memory Used": App Memory + Wired + Compressed
        let appPages = max(0, Int64(stats.internal_page_count) - Int64(stats.purgeable_count))
        let usedPages = Double(appPages) + Double(stats.wire_count) + Double(stats.compressor_page_count)
        let used = usedPages * Double(vm_kernel_page_size)
        return (min(used, total), total)
    }

    private func readNet() -> (UInt64, UInt64) {
        var ifap: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifap) == 0, let first = ifap else { return (0, 0) }
        defer { freeifaddrs(ifap) }
        var rx: UInt64 = 0, tx: UInt64 = 0
        var p: UnsafeMutablePointer<ifaddrs>? = first
        while let c = p {
            let name = String(cString: c.pointee.ifa_name)
            if let a = c.pointee.ifa_addr, a.pointee.sa_family == UInt8(AF_LINK), name.hasPrefix("en"),
               let data = c.pointee.ifa_data {
                let d = data.assumingMemoryBound(to: if_data.self).pointee
                rx += UInt64(d.ifi_ibytes); tx += UInt64(d.ifi_obytes)
            }
            p = c.pointee.ifa_next
        }
        return (rx, tx)
    }

    // MARK: network info

    private func refreshNetworkInfo() {
        localIP = findLocalIP()
        let iface = CWWiFiClient.shared().interface()
        let rssi = iface?.rssiValue() ?? 0
        wifiRSSI = rssi == 0 ? nil : rssi
        let rate = iface?.transmitRate() ?? 0
        wifiRate = rate > 0 ? rate : nil

        if Date().timeIntervalSince(lastPublicFetch) > 600 {
            lastPublicFetch = Date()
            var req = URLRequest(url: URL(string: "https://api.ipify.org")!)
            req.timeoutInterval = 8
            URLSession.shared.dataTask(with: req) { [weak self] data, _, _ in
                let ip = data.flatMap { String(data: $0, encoding: .utf8) }?.trimmingCharacters(in: .whitespacesAndNewlines)
                DispatchQueue.main.async { self?.publicIP = (ip?.isEmpty == false) ? ip : nil }
            }.resume()
        }
    }

    private func findLocalIP() -> String? {
        var ifap: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifap) == 0, let first = ifap else { return nil }
        defer { freeifaddrs(ifap) }
        var p: UnsafeMutablePointer<ifaddrs>? = first
        while let c = p {
            let name = String(cString: c.pointee.ifa_name)
            if let a = c.pointee.ifa_addr, a.pointee.sa_family == UInt8(AF_INET), name.hasPrefix("en") {
                var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                if getnameinfo(a, socklen_t(a.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 {
                    let ip = String(cString: host)
                    if !ip.hasPrefix("169.254") { return ip }
                }
            }
            p = c.pointee.ifa_next
        }
        return nil
    }

    // MARK: processes

    private func refreshProcesses() {
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let cpu = Monitor.listProcesses(sort: "-r") { $0.cpu }
            let mem = Monitor.listProcesses(sort: "-m") { $0.rss }
            DispatchQueue.main.async { self?.topCPU = cpu; self?.topMem = mem }
        }
    }

    private static func listProcesses(sort: String, key: (ProcItem) -> Double) -> [ProcItem] {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/ps")
        p.arguments = ["-Aceo", "pid=,pcpu=,rss=,comm=", sort]
        let out = Pipe()
        p.standardOutput = out
        p.standardError = Pipe()
        guard (try? p.run()) != nil else { return [] }
        let data = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        var map: [String: ProcItem] = [:]
        for line in String(decoding: data, as: UTF8.self).split(separator: "\n") {
            let parts = line.split(separator: " ", maxSplits: 3, omittingEmptySubsequences: true)
            guard parts.count == 4, let pid = Int32(parts[0]), let cpu = Double(parts[1]), let rss = Double(parts[2]) else { continue }
            let name = String(parts[3]).trimmingCharacters(in: .whitespaces)
            if name == "ps" { continue }
            var item = map[name] ?? ProcItem(name: name, cpu: 0, rss: 0, pids: [])
            item.cpu += cpu; item.rss += rss * 1024; item.pids.append(pid)
            map[name] = item
        }
        return Array(map.values.sorted { key($0) > key($1) }.prefix(5))
    }

    func quit(_ item: ProcItem) {
        let alert = NSAlert()
        alert.messageText = "Quit \"\(item.name)\"?"
        alert.informativeText = "This sends a quit signal to \(item.pids.count) process\(item.pids.count == 1 ? "" : "es"). Unsaved work may be lost."
        alert.addButton(withTitle: "Quit Process")
        alert.addButton(withTitle: "Cancel")
        alert.alertStyle = .warning
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertFirstButtonReturn {
            for pid in item.pids { kill(pid, SIGTERM) }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in self?.refreshProcesses() }
        }
    }

    // MARK: temperature alerts

    private func checkAlert() {
        let d = UserDefaults.standard
        guard d.bool(forKey: "tempAlerts") else { return }
        let threshold = d.double(forKey: "tempThreshold") == 0 ? 90 : d.double(forKey: "tempThreshold")
        let hot = (temp ?? 0) >= threshold
        let throttled = thermal == .serious || thermal == .critical
        guard (hot || throttled), Date().timeIntervalSince(lastAlert) > 600 else { return }
        lastAlert = Date()
        let center = UNUserNotificationCenter.current()
        center.requestAuthorization(options: [.alert, .sound]) { granted, _ in
            guard granted else { return }
            let c = UNMutableNotificationContent()
            c.title = "Your Mac is running hot"
            c.body = hot ? String(format: "Hottest sensor: %.0f°C. Close heavy apps to cool down.", self.temp ?? 0)
                         : "macOS is throttling performance due to heat."
            c.sound = .default
            center.add(UNNotificationRequest(identifier: UUID().uuidString, content: c, trigger: nil))
        }
    }

    // MARK: speed test

    func runSpeedTest() {
        if case .running = test { return }
        test = .running
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/networkQuality")
            p.arguments = ["-c", "-s", "-M", "20"]
            let out = Pipe()
            let err = Pipe()
            p.standardOutput = out
            p.standardError = err
            var result: SpeedTest
            do {
                try p.run()
                let data = out.fileHandleForReading.readDataToEndOfFile()
                let errData = err.fileHandleForReading.readDataToEndOfFile()
                p.waitUntilExit()
                // Trim any non-JSON prefix just in case
                let jsonData: Data
                if let idx = data.firstIndex(of: UInt8(ascii: "{")) {
                    jsonData = data[idx...]
                } else {
                    jsonData = data
                }
                if let j = try? JSONSerialization.jsonObject(with: jsonData) as? [String: Any],
                   let dl = (j["dl_throughput"] as? NSNumber)?.doubleValue,
                   let ul = (j["ul_throughput"] as? NSNumber)?.doubleValue,
                   dl > 0 || ul > 0 {
                    result = .done(down: dl, up: ul, rtt: (j["base_rtt"] as? NSNumber)?.doubleValue)
                } else {
                    let msg = String(decoding: errData, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
                    result = .failed(msg.isEmpty ? "No result. Check your connection." : msg)
                }
            } catch {
                result = .failed("Test failed: \(error.localizedDescription)")
            }
            DispatchQueue.main.async { self?.test = result }
        }
    }
}
