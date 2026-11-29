import Foundation
import IOKit

/// Minimal AppleSMC reader: hottest temperature sensor and fan speeds.
final class SMC {
    static let shared = SMC()

    struct Vers { var major: UInt8 = 0, minor: UInt8 = 0, build: UInt8 = 0, reserved: UInt8 = 0; var release: UInt16 = 0 }
    struct PLimit { var version: UInt16 = 0, length: UInt16 = 0; var cpu: UInt32 = 0, gpu: UInt32 = 0, mem: UInt32 = 0 }
    struct KeyInfo { var dataSize: UInt32 = 0, dataType: UInt32 = 0; var attr: UInt8 = 0, p0: UInt8 = 0, p1: UInt8 = 0, p2: UInt8 = 0 }
    typealias Bytes = (UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
                       UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
                       UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
                       UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8)
    struct Param {
        var key: UInt32 = 0
        var vers = Vers()
        var pLimit = PLimit()
        var keyInfo = KeyInfo()
        var result: UInt8 = 0, status: UInt8 = 0, data8: UInt8 = 0
        var data32: UInt32 = 0
        var bytes: Bytes = (0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0)
    }

    private var conn: io_connect_t = 0
    private(set) var available = false
    private(set) var tempKeys: [String] = []
    private(set) var fanCount = 0

    private init() {
        guard MemoryLayout<Param>.stride == 80 else { return }
        let svc = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"))
        guard svc != 0 else { return }
        defer { IOObjectRelease(svc) }
        guard IOServiceOpen(svc, mach_task_self_, 0, &conn) == KERN_SUCCESS else { return }
        available = true
        discover()
    }

    private func code(_ s: String) -> UInt32 { s.utf8.reduce(0) { ($0 << 8) | UInt32($1) } }
    private func name(_ c: UInt32) -> String {
        String(bytes: [UInt8((c >> 24) & 255), UInt8((c >> 16) & 255), UInt8((c >> 8) & 255), UInt8(c & 255)], encoding: .ascii) ?? ""
    }

    private func call(_ input: inout Param) -> Param? {
        var out = Param()
        var outSize = MemoryLayout<Param>.stride
        let r = IOConnectCallStructMethod(conn, 2, &input, MemoryLayout<Param>.stride, &out, &outSize)
        return r == KERN_SUCCESS ? out : nil
    }

    private func read(_ key: String) -> (type: String, bytes: [UInt8])? {
        var p = Param(); p.key = code(key); p.data8 = 9
        guard let info = call(&p), info.result == 0, info.keyInfo.dataSize > 0 else { return nil }
        var q = Param(); q.key = code(key); q.keyInfo.dataSize = info.keyInfo.dataSize; q.data8 = 5
        guard let o = call(&q), o.result == 0 else { return nil }
        let n = Int(min(info.keyInfo.dataSize, 32))
        let bytes = withUnsafeBytes(of: o.bytes) { Array($0.prefix(n)) }
        return (name(info.keyInfo.dataType), bytes)
    }

    private func number(_ key: String) -> Double? {
        guard let (t, b) = read(key) else { return nil }
        switch t {
        case "flt " where b.count >= 4:
            return Double(Float(bitPattern: UInt32(b[0]) | UInt32(b[1]) << 8 | UInt32(b[2]) << 16 | UInt32(b[3]) << 24))
        case "sp78" where b.count >= 2:
            return Double(Int16(bitPattern: UInt16(b[0]) << 8 | UInt16(b[1]))) / 256
        case "fpe2" where b.count >= 2:
            return Double((Int(b[0]) << 6) + (Int(b[1]) >> 2))
        case "ui8 " where b.count >= 1: return Double(b[0])
        case "ui16" where b.count >= 2: return Double(UInt16(b[0]) << 8 | UInt16(b[1]))
        case "ui32" where b.count >= 4:
            return Double(UInt32(b[0]) << 24 | UInt32(b[1]) << 16 | UInt32(b[2]) << 8 | UInt32(b[3]))
        default: return nil
        }
    }

    private func discover() {
        fanCount = Int(number("FNum") ?? 0)
        let total = Int(number("#KEY") ?? 0)
        var keys: [String] = []
        for i in 0..<total {
            var p = Param(); p.data8 = 8; p.data32 = UInt32(i)
            guard let o = call(&p) else { continue }
            let k = name(o.key)
            if k.hasPrefix("T"), let v = number(k), v > 5, v < 130 { keys.append(k) }
        }
        tempKeys = keys
    }

    /// Hottest plausible temperature sensor, in °C.
    func temperature() -> Double? {
        guard available else { return nil }
        var best: Double? = nil
        for k in tempKeys {
            if let v = number(k), v > 5, v < 130 { best = max(best ?? v, v) }
        }
        return best
    }

    /// (current, max) RPM per fan.
    func fans() -> [(rpm: Double, max: Double)] {
        guard available else { return [] }
        return (0..<fanCount).compactMap { i in
            guard let a = number("F\(i)Ac") else { return nil }
            return (a, number("F\(i)Mx") ?? 0)
        }
    }
}
