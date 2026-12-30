import AppKit
import Observation

struct Disk: Identifiable, Equatable, Sendable {
    var url: URL
    var name: String
    var id: URL { url }
}

protocol DiskAccess: Sendable {
    func ejectable() -> [Disk]
    /// Ejects the whole device, every volume on it included.
    func eject(_ disk: Disk) async throws
}

struct SystemDisks: DiskAccess {
    func ejectable() -> [Disk] {
        let keys: Set<URLResourceKey> = [.volumeLocalizedNameKey, .volumeIsLocalKey, .volumeIsBrowsableKey, .volumeIsInternalKey, .volumeIsEjectableKey, .volumeIsRemovableKey]
        let volumes = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: Array(keys), options: .skipHiddenVolumes) ?? []
        return volumes.compactMap { url in
            guard url.path != "/", let values = try? url.resourceValues(forKeys: keys), values.volumeIsLocal == true, values.volumeIsBrowsable == true,
                  values.volumeIsInternal != true || values.volumeIsEjectable == true || values.volumeIsRemovable == true
            else { return nil }
            return Disk(url: url, name: values.volumeLocalizedName ?? url.lastPathComponent)
        }
    }

    func eject(_ disk: Disk) async throws {
        try await FileManager.default.unmountVolume(at: disk.url, options: [.allPartitionsAndEjectDisk, .withoutUI])
    }
}

@MainActor @Observable
final class DiskEjector {
    private(set) var disks: [Disk] = []
    private(set) var isEjecting = false
    /// Disks that would not go, usually because a file is open.
    private(set) var busy: [Disk] = []

    @ObservationIgnored private let access: any DiskAccess
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var isDemo = false

    init(access: any DiskAccess = SystemDisks()) { self.access = access }

    /// Listens only while something shows the disks.
    func setVisible(_ visible: Bool) {
        guard !isDemo, visible == observers.isEmpty else { return }
        let center = NSWorkspace.shared.notificationCenter
        observers.forEach(center.removeObserver)
        observers = []
        guard visible else { return busy = [] }
        let names = [NSWorkspace.didMountNotification, NSWorkspace.didUnmountNotification, NSWorkspace.didRenameVolumeNotification]
        observers = names.map { name in
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.refresh() }
            }
        }
        refresh()
    }

    func ejectAll() {
        guard !isDemo, !isEjecting, !disks.isEmpty else { return }
        isEjecting = true
        busy = []
        Task {
            (disks, busy) = await Self.eject(disks, with: access)
            isEjecting = false
        }
    }

    /// What is still there afterwards, and which of it would not go.
    static func eject(_ disks: [Disk], with access: any DiskAccess) async -> (left: [Disk], busy: [Disk]) {
        var failed: [Disk] = []
        for disk in disks {
            // An earlier eject may have taken this one along.
            guard await list(access).contains(disk) else { continue }
            do { try await access.eject(disk) } catch { failed.append(disk) }
        }
        let left = await list(access)
        return (left, failed.filter(left.contains))
    }

    private func refresh() {
        Task {
            disks = await Self.list(access)
            busy = busy.filter(disks.contains)
        }
    }

    /// A sleeping drive can take seconds to answer.
    static func list(_ access: any DiskAccess) async -> [Disk] {
        await Task.detached { access.ejectable() }.value
    }

    var detail: String {
        if isEjecting { return "Ejecting" }
        if !busy.isEmpty { return "\(Self.names(busy)) in use" }
        return disks.isEmpty ? "None connected" : Self.names(disks)
    }

    static func names(_ disks: [Disk]) -> String {
        disks.count > 2 ? "\(disks.count) disks" : disks.map(\.name).joined(separator: ", ")
    }

    func loadDemo() {
        isDemo = true
        disks = [Disk(url: URL(filePath: "/Volumes/a"), name: "T7 Backup"), Disk(url: URL(filePath: "/Volumes/b"), name: "Camera")]
    }
}
