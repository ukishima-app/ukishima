// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Jakob Benkner

import Combine
import Darwin
import Foundation
import IOKit.ps

/// CPU, memory, battery, disk and network for the dock's system widgets.
/// Samples every two seconds while at least one such widget shows.
@MainActor
final class UkishimaSystemMetrics: ObservableObject {
    static let shared = UkishimaSystemMetrics()

    /// 0…1.
    @Published private(set) var cpu: Double = 0
    @Published private(set) var memory: Double = 0
    @Published private(set) var cpuHistory: [Double] = []
    @Published private(set) var memoryHistory: [Double] = []
    /// 0…1, nil without a battery.
    @Published private(set) var battery: Double?
    @Published private(set) var charging = false
    @Published private(set) var diskFree: Int64 = 0
    @Published private(set) var diskTotal: Int64 = 0
    /// Bytes per second.
    @Published private(set) var download: Double = 0
    @Published private(set) var upload: Double = 0
    @Published private(set) var downloadHistory: [Double] = []
    @Published private(set) var uploadHistory: [Double] = []

    private var users = 0
    private var timer: Timer?
    private var lastTicks: (busy: UInt64, total: UInt64)?
    private var lastNetwork: (received: UInt64, sent: UInt64, at: Date)?

    static let historyLength = 40
    private static let interval: TimeInterval = 2

    /// A widget that shows metrics asks for them while it is on screen.
    func retain() {
        users += 1
        guard timer == nil else { return }
        sample()
        let timer = Timer(timeInterval: Self.interval, repeats: true) { _ in
            MainActor.assumeIsolated { UkishimaSystemMetrics.shared.sample() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func release() {
        users = max(0, users - 1)
        guard users == 0 else { return }
        timer?.invalidate()
        timer = nil
        lastTicks = nil
        lastNetwork = nil
    }

    private func sample() {
        if let value = Self.cpuLoad(since: &lastTicks) {
            cpu = value
            cpuHistory = Self.append(value, to: cpuHistory)
        }
        if let value = Self.memoryUse() {
            memory = value
            memoryHistory = Self.append(value, to: memoryHistory)
        }
        (battery, charging) = Self.batteryLevel()
        if let space = Self.diskSpace() { (diskFree, diskTotal) = space }
        if let counters = Self.networkBytes() {
            let now = Date()
            if let last = lastNetwork {
                let seconds = max(0.5, now.timeIntervalSince(last.at))
                // A counter that ran over, or an interface that went away, counts as no traffic.
                let received = counters.received >= last.received ? counters.received - last.received : 0
                let sent = counters.sent >= last.sent ? counters.sent - last.sent : 0
                download = Double(received) / seconds
                upload = Double(sent) / seconds
                downloadHistory = Self.append(download, to: downloadHistory)
                uploadHistory = Self.append(upload, to: uploadHistory)
            }
            lastNetwork = (counters.received, counters.sent, now)
        }
    }

    private static func append(_ value: Double, to list: [Double]) -> [Double] {
        Array((list + [value]).suffix(historyLength))
    }

    // MARK: - Readings

    private static func cpuLoad(since last: inout (busy: UInt64, total: UInt64)?) -> Double? {
        var info = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        let user = UInt64(info.cpu_ticks.0), system = UInt64(info.cpu_ticks.1)
        let idle = UInt64(info.cpu_ticks.2), nice = UInt64(info.cpu_ticks.3)
        let busy = user + system + nice
        let total = busy + idle
        defer { last = (busy, total) }
        guard let previous = last, total > previous.total else { return nil }
        return Double(busy - previous.busy) / Double(total - previous.total)
    }

    private static func memoryUse() -> Double? {
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &stats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        let page = Double(getpagesize())
        // What Activity Monitor calls memory used: app memory, wired and compressed.
        let used = (Double(stats.internal_page_count) - Double(stats.purgeable_count)
                    + Double(stats.wire_count) + Double(stats.compressor_page_count)) * page
        let total = Double(ProcessInfo.processInfo.physicalMemory)
        return total > 0 ? min(1, max(0, used / total)) : nil
    }

    private static func batteryLevel() -> (Double?, Bool) {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return (nil, false) }
        for source in sources {
            guard let description = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
                  (description[kIOPSTypeKey] as? String) == kIOPSInternalBatteryType,
                  let current = description[kIOPSCurrentCapacityKey] as? Int,
                  let maximum = description[kIOPSMaxCapacityKey] as? Int, maximum > 0 else { continue }
            let charging = (description[kIOPSIsChargingKey] as? Bool) ?? false
            return (Double(current) / Double(maximum), charging)
        }
        return (nil, false)
    }

    private static func diskSpace() -> (Int64, Int64)? {
        let values = try? URL(fileURLWithPath: "/").resourceValues(forKeys: [
            .volumeAvailableCapacityForImportantUsageKey, .volumeTotalCapacityKey,
        ])
        guard let free = values?.volumeAvailableCapacityForImportantUsage,
              let total = values?.volumeTotalCapacity else { return nil }
        return (free, Int64(total))
    }

    /// Bytes through every active, non-loopback interface since start.
    private static func networkBytes() -> (received: UInt64, sent: UInt64)? {
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0, let first = list else { return nil }
        defer { freeifaddrs(list) }
        var received: UInt64 = 0, sent: UInt64 = 0
        var pointer: UnsafeMutablePointer<ifaddrs>? = first
        while let entry = pointer {
            let flags = Int32(entry.pointee.ifa_flags)
            if let address = entry.pointee.ifa_addr, address.pointee.sa_family == UInt8(AF_LINK),
               flags & IFF_UP != 0, flags & IFF_LOOPBACK == 0,
               let data = entry.pointee.ifa_data?.assumingMemoryBound(to: if_data.self) {
                received += UInt64(data.pointee.ifi_ibytes)
                sent += UInt64(data.pointee.ifi_obytes)
            }
            pointer = entry.pointee.ifa_next
        }
        return (received, sent)
    }

    // MARK: - Text

    static func bytes(_ value: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: value, countStyle: .file)
    }

    static func rate(_ value: Double) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(value), countStyle: .file) + "/s"
    }
}
