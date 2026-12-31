import Darwin
import Foundation
import IOKit

struct SystemProcessCounters: Sendable {
    let app: String
    let start: UInt64
    let cpu: UInt64
    let footprint: UInt64
    let energy: UInt64?
    let disk: SystemBytes

    func value(for resource: SystemResource, since previous: Self?, seconds: Double?,
               secondsPerTick: Double) -> Double? {
        if resource == .memory { return Double(footprint) }
        guard let previous, let seconds, previous.start == start, previous.app == app else { return nil }
        switch resource {
        case .cpu:
            return systemDelta(cpu, previous.cpu).map { Double($0) * secondsPerTick / seconds }
        case .energy:
            guard let energy, let baseline = previous.energy else { return nil }
            return systemDelta(energy, baseline).map { Double($0) / 1e9 / seconds }
        case .disk:
            return disk.rate(since: previous.disk, seconds: seconds)?.total
        case .memory, .network:
            return nil
        }
    }
}

struct SystemSnapshot: Sendable {
    let time: SystemSampleTime
    let cpu: [CPUTicks]?
    let memory: SystemMemory?
    let energy: SystemEnergy?
    let freeDiskSpace: UInt64?
    let disks: [UInt64: SystemBytes]?
    let interfaces: [String: SystemBytes]?
    let processes: [Int32: SystemProcessCounters]

    func reading(for resource: SystemResource, since previous: Self?, maximumInterval: Double = 4.5) -> SystemReading {
        let seconds = previous.flatMap { time.interval(since: $0.time, maximum: maximumInterval) }
        switch resource {
        case .cpu:
            guard let cpu else { return .unavailable }
            guard seconds != nil, let baseline = previous?.cpu,
                  let load = CPUTicks.load(current: cpu, previous: baseline) else { return .waitingForBaseline }
            return .cpu(load)
        case .memory:
            return memory.map(SystemReading.memory) ?? .unavailable
        case .energy:
            return energy.map(SystemReading.energy) ?? .unavailable
        case .disk:
            guard let disks else { return .unavailable }
            guard let seconds, let baseline = previous?.disks,
                  let rate = SystemBytes.combinedRate(current: disks, previous: baseline, seconds: seconds)
            else { return .waitingForBaseline }
            return .disk(rate, freeSpace: freeDiskSpace)
        case .network:
            guard let interfaces else { return .unavailable }
            guard let seconds, let baseline = previous?.interfaces,
                  let rate = SystemBytes.combinedRate(current: interfaces, previous: baseline, seconds: seconds)
            else { return .waitingForBaseline }
            return .network(rate)
        }
    }

    func ranking(for resource: SystemResource, since previous: Self?, maximumInterval: Double = 4.5) -> SystemRanking {
        let seconds = previous.flatMap { time.interval(since: $0.time, maximum: maximumInterval) }
        if resource != .memory && seconds == nil { return .loading }
        return SystemRanking.group(processes.compactMap { pid, counters in
            counters.value(for: resource, since: previous?.processes[pid], seconds: seconds,
                           secondsPerTick: SystemSampler.secondsPerTick).map { (counters.app, $0) }
        })
    }
}

enum SystemSampler {
    static let secondsPerTick: Double = {
        var timebase = mach_timebase_info_data_t()
        mach_timebase_info(&timebase)
        return Double(timebase.numer) / Double(timebase.denom) / 1e9
    }()

    static func now() -> SystemSampleTime {
        SystemSampleTime(continuous: Double(mach_continuous_time()) * secondsPerTick,
                         awake: Double(mach_absolute_time()) * secondsPerTick)
    }

    static func capture(resources: Set<SystemResource> = Set(SystemResource.allCases),
                        expanded: Bool = true, includeApps: Bool = true) -> SystemSnapshot {
        let time = now()
        let cpu = resources.contains(.cpu) ? cpu() : nil
        let memory = resources.contains(.memory) ? memory(includePressure: expanded) : nil
        let energy = resources.contains(.energy) ? energy(includeHealth: expanded) : nil
        let disks = resources.contains(.disk) ? diskCounters() : nil
        let free = expanded && resources.contains(.disk) ? freeDiskSpace() : nil
        let interfaces = resources.contains(.network) ? interfaceCounters() : nil
        let apps = includeApps && !Task.isCancelled ? processes() : [:]
        return SystemSnapshot(time: time, cpu: cpu, memory: memory, energy: energy, freeDiskSpace: free,
                              disks: disks, interfaces: interfaces, processes: apps)
    }

    private static func cpu() -> [CPUTicks]? {
        var count: natural_t = 0
        var length: mach_msg_type_number_t = 0
        var buffer: processor_info_array_t?
        let host = mach_host_self()
        defer { mach_port_deallocate(mach_task_self_, host) }
        guard host_processor_info(host, PROCESSOR_CPU_LOAD_INFO, &count, &buffer, &length) == KERN_SUCCESS,
              let buffer else { return nil }
        defer {
            vm_deallocate(mach_task_self_, vm_address_t(UInt(bitPattern: buffer)),
                          vm_size_t(Int(length) * MemoryLayout<integer_t>.stride))
        }
        let states = Int(CPU_STATE_MAX)
        guard Int(count) * states <= Int(length), count > 0 else { return nil }
        return (0..<Int(count)).map { index in
            let start = index * states
            func tick(_ offset: Int32) -> UInt64 {
                UInt64(UInt32(bitPattern: buffer[start + Int(offset)]))
            }
            return CPUTicks(user: tick(CPU_STATE_USER), nice: tick(CPU_STATE_NICE),
                            system: tick(CPU_STATE_SYSTEM), idle: tick(CPU_STATE_IDLE))
        }
    }

    private static func memory(includePressure: Bool) -> SystemMemory? {
        var stats = vm_statistics64_data_t()
        var count = mach_msg_type_number_t(MemoryLayout.size(ofValue: stats) / MemoryLayout<integer_t>.stride)
        let host = mach_host_self()
        defer { mach_port_deallocate(mach_task_self_, host) }
        let result = withUnsafeMutablePointer(to: &stats) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(host, HOST_VM_INFO64, $0, &count)
            }
        }
        let total = ProcessInfo.processInfo.physicalMemory
        guard result == KERN_SUCCESS, total > 0 else { return nil }
        let page = UInt64(vm_kernel_page_size)
        let app = systemDelta(UInt64(stats.internal_page_count), UInt64(stats.purgeable_count)) ?? 0
        var pressure: Int32 = 0
        var length = MemoryLayout.size(ofValue: pressure)
        let hasPressure = includePressure && sysctlbyname("kern.memorystatus_vm_pressure_level", &pressure, &length, nil, 0) == 0
        return SystemMemory(app: app * page, wired: UInt64(stats.wire_count) * page,
                            compressed: UInt64(stats.compressor_page_count) * page, total: total,
                            pressure: hasPressure ? pressure : nil)
    }

    private static func energy(includeHealth: Bool) -> SystemEnergy {
        let thermal = includeHealth ? ProcessInfo.processInfo.thermalState : .nominal
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        guard service != IO_OBJECT_NULL else { return SystemEnergy(battery: .noBattery, thermal: thermal) }
        defer { IOObjectRelease(service) }
        func number(_ key: String) -> NSNumber? {
            IORegistryEntryCreateCFProperty(service, key as CFString, kCFAllocatorDefault, 0)?
                .takeRetainedValue() as? NSNumber
        }
        let battery: BatteryPower
        if let voltage = number("Voltage"), let amperage = number("InstantAmperage") ?? number("Amperage") {
            battery = .measured(millivolts: voltage.int64Value, milliamps: amperage.int64Value)
        } else {
            battery = .unavailable
        }
        guard includeHealth else { return SystemEnergy(battery: battery, thermal: thermal) }
        let legacyCapacity = number("MaxCapacity")?.intValue
        let nominal = (number("NominalChargeCapacity") ?? number("AppleRawMaxCapacity"))?.intValue
            ?? legacyCapacity.flatMap { $0 > 100 ? $0 : nil }
        let health = BatteryHealth(nominalCapacity: nominal, designCapacity: number("DesignCapacity")?.intValue,
                                   cycleCount: number("CycleCount")?.intValue)
        return SystemEnergy(battery: battery, thermal: thermal, health: health)
    }

    private static func freeDiskSpace() -> UInt64? {
        let volume = URL(fileURLWithPath: "/System/Volumes/Data", isDirectory: true)
        guard let bytes = try? volume.resourceValues(forKeys: [.volumeAvailableCapacityKey]).volumeAvailableCapacity,
              bytes >= 0 else { return nil }
        return UInt64(bytes)
    }

    private static func diskCounters() -> [UInt64: SystemBytes]? {
        var iterator: io_iterator_t = IO_OBJECT_NULL
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOBlockStorageDriver"),
                                           &iterator) == KERN_SUCCESS else { return nil }
        defer { IOObjectRelease(iterator) }
        var counters: [UInt64: SystemBytes] = [:]
        var service = IOIteratorNext(iterator)
        while service != IO_OBJECT_NULL {
            defer {
                IOObjectRelease(service)
                service = IOIteratorNext(iterator)
            }
            var id: UInt64 = 0
            guard IORegistryEntryGetRegistryEntryID(service, &id) == KERN_SUCCESS,
                  let stats = IORegistryEntryCreateCFProperty(service, "Statistics" as CFString,
                                                             kCFAllocatorDefault, 0)?.takeRetainedValue() as? [String: NSNumber],
                  let read = stats["Bytes (Read)"], let written = stats["Bytes (Write)"] else { continue }
            counters[id] = SystemBytes(input: read.uint64Value, output: written.uint64Value)
        }
        return counters.isEmpty ? nil : counters
    }

    static func includesInterface(name: String, type: UInt8, flags: Int32) -> Bool {
        // Darwin publishes wired and Wi-Fi link counters on enN. Virtual Wi-Fi
        // interfaces such as awdl0 also report as Ethernet.
        type == IFT_ETHER && flags & IFF_LOOPBACK == 0
            && name.hasPrefix("en") && UInt16(name.dropFirst(2)) != nil
    }

    private static func interfaceCounters() -> [String: SystemBytes]? {
        var mib: [Int32] = [CTL_NET, PF_ROUTE, 0, AF_UNSPEC, NET_RT_IFLIST2, 0]
        var length = 0
        guard sysctl(&mib, UInt32(mib.count), nil, &length, nil, 0) == 0, length > 0 else { return nil }
        // Spare capacity lets interfaces appear between the sizing call and the read.
        var data = Data(count: length + 4096)
        length = data.count
        let result = data.withUnsafeMutableBytes { sysctl(&mib, UInt32(mib.count), $0.baseAddress, &length, nil, 0) }
        guard result == 0 else { return nil }
        return data.withUnsafeBytes { buffer in
            var counters: [String: SystemBytes] = [:]
            var offset = 0
            while offset + 4 <= length {
                let messageLength = Int(buffer.loadUnaligned(fromByteOffset: offset, as: UInt16.self))
                guard messageLength >= 4, messageLength <= length - offset else { return nil }
                defer { offset += messageLength }
                guard buffer[offset + 2] == RTM_VERSION, buffer[offset + 3] == RTM_IFINFO2,
                      messageLength >= MemoryLayout<if_msghdr2>.size else { continue }
                let header = buffer.loadUnaligned(fromByteOffset: offset, as: if_msghdr2.self)
                var nameBuffer = [CChar](repeating: 0, count: Int(IF_NAMESIZE))
                guard if_indextoname(UInt32(header.ifm_index), &nameBuffer) != nil else { continue }
                let name = String(cString: nameBuffer)
                guard includesInterface(name: name, type: header.ifm_data.ifi_type, flags: header.ifm_flags)
                else { continue }
                counters["\(header.ifm_index):\(name)"] = SystemBytes(input: header.ifm_data.ifi_ibytes,
                                                                      output: header.ifm_data.ifi_obytes)
            }
            return counters
        }
    }

    static func appPath(pid: Int32) -> String? {
        withUnsafeTemporaryAllocation(of: CChar.self, capacity: 4 * Int(MAXPATHLEN)) { path in
            // Most processes are in no app, and making text of all their paths takes longer than reading them.
            guard let start = path.baseAddress, proc_pidpath(pid, start, UInt32(path.count)) > 0, strcasestr(start, ".app/") != nil else { return nil }
            return outerAppPath(String(cString: start))
        }
    }

    /// Only this person's. macOS tells nothing about the others.
    static func ownProcesses() -> [Int32] {
        let size = proc_listpids(UInt32(PROC_UID_ONLY), getuid(), nil, 0)
        guard size > 0 else { return [] }
        var pids = [Int32](repeating: 0, count: Int(size) / MemoryLayout<Int32>.stride + 64)
        let read = pids.withUnsafeMutableBytes { proc_listpids(UInt32(PROC_UID_ONLY), getuid(), $0.baseAddress, Int32($0.count)) }
        return pids.prefix(max(0, Int(read)) / MemoryLayout<Int32>.stride).filter { $0 > 0 }
    }

    private static func processes() -> [Int32: SystemProcessCounters] {
        var counters: [Int32: SystemProcessCounters] = [:]
        for pid in ownProcesses() {
            if Task.isCancelled { break }
            guard let app = appPath(pid: pid) else { continue }
            counters[pid] = process(pid: pid, app: app)
        }
        return counters
    }

    static func process(pid: Int32, app: String) -> SystemProcessCounters? {
        var usage = rusage_info_current()
        let result = withUnsafeMutableBytes(of: &usage) {
            proc_pid_rusage(pid, RUSAGE_INFO_CURRENT, $0.baseAddress?.assumingMemoryBound(to: rusage_info_t?.self))
        }
        guard result == 0, usage.ri_proc_start_abstime > 0, usage.ri_proc_exit_abstime == 0 else { return nil }
        #if arch(arm64)
        let energy = usage.ri_energy_nj
        #else
        let energy: UInt64? = nil
        #endif
        return SystemProcessCounters(app: app, start: usage.ri_proc_start_abstime,
                                     cpu: usage.ri_user_time + usage.ri_system_time,
                                     footprint: usage.ri_phys_footprint, energy: energy,
                                     disk: SystemBytes(input: usage.ri_diskio_bytesread, output: usage.ri_diskio_byteswritten))
    }
}
