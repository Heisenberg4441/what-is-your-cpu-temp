import Foundation
import IOKit

/// Reads die temperatures from the Apple SMC.
///
/// Only public IOKit entry points are used (`IOServiceOpen` / `IOConnectCallStructMethod`);
/// what is undocumented is selector 2 and the 80-byte request struct, which is the same
/// protocol every macOS temperature monitor has spoken since the Intel days. It needs no
/// root, no entitlement and triggers no permission prompt.
final class TemperatureReader {

    struct Readings {
        var cpu: Double?
        var gpu: Double?
    }

    /// A sensor we decided to poll, with its type/size resolved once up front.
    private struct Sensor {
        let key: UInt32
        let name: String
        let size: UInt32
        let type: UInt32
    }

    private var connection: io_connect_t = 0

    // Chosen during `prepare()`.
    private var cpuAggregate: Sensor?   // TCMb — the SMC's own CPU die average
    private var cpuCores: [Sensor] = [] // Tp**/Te** — fallback only, see `average(of:)`
    private var gpuCores: [Sensor] = [] // Tg**
    private var packageFallback: Sensor?// TCHP — coarse, but always live
    private var prepared = false

    init() {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"))
        guard service != 0 else { return }
        defer { IOObjectRelease(service) }
        IOServiceOpen(service, mach_task_self_, 0, &connection)
    }

    deinit {
        if connection != 0 { IOServiceClose(connection) }
    }

    // MARK: - Reading

    /// Enumerates every SMC key once and picks the ones worth polling.
    /// Costs ~1s (this machine reports ~3300 keys), so call it off the main thread.
    func prepare() {
        guard connection != 0, !prepared else { return }
        prepared = true

        for index in 0 ..< keyCount() {
            guard let key = key(atIndex: index), let info = keyInfo(key) else { continue }
            let name = fourCCString(key)
            guard name.hasPrefix("T"), isDecodable(info.type) else { continue }
            let sensor = Sensor(key: key, name: name, size: info.size, type: info.type)

            switch name {
            case "TCMb": cpuAggregate = sensor
            case "TCHP": packageFallback = sensor
            default:
                if name.hasPrefix("Tp") || name.hasPrefix("Te") { cpuCores.append(sensor) }
                else if name.hasPrefix("Tg") { gpuCores.append(sensor) }
            }
        }
    }

    func read() -> Readings {
        guard connection != 0 else { return Readings() }
        prepare()

        var readings = Readings()
        readings.cpu = cpuAggregate.flatMap(value(of:))
            ?? average(of: cpuCores)
            ?? packageFallback.flatMap(value(of:))
        readings.gpu = average(of: gpuCores)
        return readings
    }

    /// Every sensor we know about, for `--dump`.
    func dump() -> [(name: String, value: Double)] {
        prepare()
        let all = [cpuAggregate, packageFallback].compactMap { $0 } + cpuCores + gpuCores
        return all.compactMap { sensor in
            value(of: sensor).map { (sensor.name, $0) }
        }
    }

    private func value(of sensor: Sensor) -> Double? {
        guard let bytes = readBytes(sensor.key, size: sensor.size),
              let value = decode(bytes, type: sensor.type),
              isPlausible(value)
        else { return nil }
        return value
    }

    /// A power-gated core reports a sentinel rather than a reading: -4.0, 1.5, 0.0 and
    /// 5.2 all show up on this machine, and a parked P-cluster pins its keys to exactly
    /// 40.00. None of those are temperatures, so they are dropped.
    private func isPlausible(_ value: Double) -> Bool { value > 10 && value < 125 }
    private func isGated(_ value: Double) -> Bool { value == 40 }

    /// Only used when the SMC exposes no aggregate of its own, hence the gate filtering.
    private func average(of sensors: [Sensor]) -> Double? {
        let live = sensors.compactMap(value(of:)).filter { !isGated($0) }
        guard !live.isEmpty else { return nil }
        return live.reduce(0, +) / Double(live.count)
    }

    // MARK: - SMC protocol
    //
    // Request and reply are both an 80-byte struct. Rather than mirror the C layout in
    // Swift and hope the padding matches, fields are poked at their known offsets:
    //
    //   0  key (FourCC)      28 dataSize      32 dataType
    //   40 result            42 command       44 data32       48 payload[32]

    private enum Command {
        static let readBytes: UInt8 = 5
        static let keyByIndex: UInt8 = 8
        static let keyInfo: UInt8 = 9
    }

    private func call(_ request: [UInt8]) -> [UInt8]? {
        var reply = [UInt8](repeating: 0, count: 80)
        var replySize = 80
        let result = request.withUnsafeBytes { input in
            reply.withUnsafeMutableBytes { output in
                IOConnectCallStructMethod(connection, 2,
                                          input.baseAddress!, 80,
                                          output.baseAddress!, &replySize)
            }
        }
        // Byte 40 is the SMC's own status; a non-zero value means the key was rejected.
        guard result == kIOReturnSuccess, reply[40] == 0 else { return nil }
        return reply
    }

    private func request(key: UInt32, command: UInt8, data32: UInt32 = 0, dataSize: UInt32 = 0) -> [UInt8] {
        var buffer = [UInt8](repeating: 0, count: 80)
        buffer.write(key, at: 0)
        buffer.write(dataSize, at: 28)
        buffer[42] = command
        buffer.write(data32, at: 44)
        return buffer
    }

    private func keyCount() -> UInt32 {
        let key = fourCC("#KEY")
        guard let info = keyInfo(key), let bytes = readBytes(key, size: info.size), bytes.count >= 4 else { return 0 }
        return UInt32(bytes[0]) << 24 | UInt32(bytes[1]) << 16 | UInt32(bytes[2]) << 8 | UInt32(bytes[3])
    }

    private func key(atIndex index: UInt32) -> UInt32? {
        call(request(key: 0, command: Command.keyByIndex, data32: index))?.read(at: 0)
    }

    private func keyInfo(_ key: UInt32) -> (size: UInt32, type: UInt32)? {
        guard let reply = call(request(key: key, command: Command.keyInfo)) else { return nil }
        return (reply.read(at: 28), reply.read(at: 32))
    }

    private func readBytes(_ key: UInt32, size: UInt32) -> [UInt8]? {
        guard size > 0, size <= 32,
              let reply = call(request(key: key, command: Command.readBytes, dataSize: size))
        else { return nil }
        return Array(reply[48 ..< 48 + Int(size)])
    }

    // MARK: - Decoding

    private func isDecodable(_ type: UInt32) -> Bool {
        ["flt ", "ioft", "sp78"].contains(fourCCString(type))
    }

    /// SMC payloads are big-endian, except `flt ` which is a native little-endian IEEE-754 float.
    private func decode(_ bytes: [UInt8], type: UInt32) -> Double? {
        switch fourCCString(type) {
        case "flt ":
            guard bytes.count >= 4 else { return nil }
            let bits = UInt32(bytes[0]) | UInt32(bytes[1]) << 8 | UInt32(bytes[2]) << 16 | UInt32(bytes[3]) << 24
            return Double(Float(bitPattern: bits))
        case "ioft":
            guard bytes.count >= 8 else { return nil }
            let raw = bytes.prefix(8).reduce(UInt64(0)) { $0 << 8 | UInt64($1) }
            return Double(raw) / 65536.0
        case "sp78":
            guard bytes.count >= 2 else { return nil }
            return Double(Int16(bitPattern: UInt16(bytes[0]) << 8 | UInt16(bytes[1]))) / 256.0
        default:
            return nil
        }
    }

    private func fourCC(_ string: String) -> UInt32 {
        string.utf8.prefix(4).reduce(UInt32(0)) { $0 << 8 | UInt32($1) }
    }

    private func fourCCString(_ value: UInt32) -> String {
        String(decoding: (0..<4).map { UInt8(truncatingIfNeeded: value >> (24 - 8 * $0)) }, as: UTF8.self)
    }
}

private extension Array where Element == UInt8 {
    mutating func write(_ value: UInt32, at offset: Int) {
        for byte in 0..<4 { self[offset + byte] = UInt8(truncatingIfNeeded: value >> (8 * byte)) }
    }

    func read(at offset: Int) -> UInt32 {
        (0..<4).reduce(UInt32(0)) { $0 | UInt32(self[offset + $1]) << (8 * $1) }
    }
}
