import SwiftUI
import AppKit

// 已挂载的磁盘:工具栏的「磁盘」菜单列出启动盘、其它内置盘、外接硬盘和网络卷,点一下就扫描。
// 扫描器遍历时本来就会跳过别的卷的挂载点,所以直接把某个卷的挂载点当根目录扫描即可。

enum VolumeKind: Int {
    case startup, internalDisk, external, network

    var title: String {
        switch self {
        case .startup: return tr("启动磁盘", "Startup disk")
        case .internalDisk: return tr("内置磁盘", "Internal")
        case .external: return tr("外接磁盘", "External")
        case .network: return tr("网络卷", "Network")
        }
    }

    var icon: String {
        switch self {
        case .startup, .internalDisk: return "internaldrive"
        case .external: return "externaldrive"
        case .network: return "network"
        }
    }
}

struct VolumeInfo: Identifiable, Equatable {
    let url: URL
    let name: String
    let kind: VolumeKind
    let total: Int64
    let available: Int64
    var id: String { url.path }
    var used: Int64 { max(0, total - available) }
}

enum VolumeCatalog {
    /// 磁盘类型:挂载点是 `/` 的是启动盘;不是本地的(SMB / NFS / AFP……)是网络卷;
    /// 本地的再按“内置 / 外接”分
    static func classify(isStartup: Bool, isLocal: Bool, isInternal: Bool) -> VolumeKind {
        if isStartup { return .startup }
        if !isLocal { return .network }
        return isInternal ? .internalDisk : .external
    }

    /// 排序:启动盘、内置、外接、网络;同类按名字
    static func sorted(_ v: [VolumeInfo]) -> [VolumeInfo] {
        v.sorted {
            $0.kind.rawValue != $1.kind.rawValue
                ? $0.kind.rawValue < $1.kind.rawValue
                : $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
    }

    /// 菜单里的「已用」要和容量条一致:可清除空间不算已用。
    /// available 用「重要用途可用」(空闲 + 可清除);读不到时退回空闲。两者都夹在 0…total 里。
    static func measured(total: Int64, free: Int64, important: Int64?) -> (used: Int64, available: Int64) {
        let t = max(total, 0)
        let f = min(max(free, 0), t)
        let available = min(max(important ?? f, f), t)
        return (max(0, t - available), available)
    }

    /// 读出当前挂载的、用户看得到的卷。读容量对失联的网络卷可能会卡,所以只在后台调用
    static func list() -> [VolumeInfo] {
        let keys: [URLResourceKey] = [.volumeNameKey, .volumeTotalCapacityKey, .volumeAvailableCapacityKey,
                                      .volumeAvailableCapacityForImportantUsageKey,
                                      .volumeIsLocalKey, .volumeIsInternalKey, .volumeIsBrowsableKey]
        let urls = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: keys,
                                                         options: [.skipHiddenVolumes]) ?? []
        var out: [VolumeInfo] = []
        for u in urls {
            guard let v = try? u.resourceValues(forKeys: Set(keys)),
                  v.volumeIsBrowsable != false,
                  !u.path.hasPrefix("/System/Volumes"), !u.path.hasPrefix("/private") else { continue }
            let kind = classify(isStartup: u.path == "/", isLocal: v.volumeIsLocal ?? true,
                                isInternal: v.volumeIsInternal ?? false)
            let total = Int64(v.volumeTotalCapacity ?? 0)
            let free = Int64(v.volumeAvailableCapacity ?? 0)
            let important = v.volumeAvailableCapacityForImportantUsage.map { Int64($0) }
            let space = measured(total: total, free: free, important: important)
            out.append(VolumeInfo(url: u, name: v.volumeName ?? u.lastPathComponent, kind: kind,
                                  total: total, available: space.available))
        }
        return sorted(out)
    }
}

/// 已挂载磁盘的列表。插拔磁盘时自动刷新(读磁盘信息放在后台)
@MainActor
final class VolumeStore: ObservableObject {
    @Published var volumes: [VolumeInfo] = []
    private var observers: [NSObjectProtocol] = []
    private var loading = false
    private var again = false

    init() {
        refresh()
        let nc = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didMountNotification, NSWorkspace.didUnmountNotification,
                     NSWorkspace.didRenameVolumeNotification] {
            observers.append(nc.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.refresh() }
            })
        }
    }

    deinit {
        for o in observers { NSWorkspace.shared.notificationCenter.removeObserver(o) }
    }

    func refresh() {
        // 正在读的时候又有插拔:这一轮读完再读一次,免得停在旧列表上
        if loading { again = true; return }
        loading = true
        Task.detached(priority: .utility) { [weak self] in
            let list = await runBlocking(qos: .utility) { VolumeCatalog.list() }
            await self?.finish(list)
        }
    }

    private func finish(_ list: [VolumeInfo]) {
        if volumes != list { volumes = list }
        loading = false
        if again { again = false; refresh() }
    }
}

/// 工具栏里的「磁盘」菜单
struct VolumesMenu: View {
    @ObservedObject var store: VolumeStore
    @ObservedObject var vm: ViewModel
    var iconOnly: Bool

    var body: some View {
        Menu {
            if store.volumes.isEmpty {
                Text(tr("没有找到磁盘", "No volumes found"))
            }
            ForEach(store.volumes) { v in
                Button {
                    vm.scan(v.url)
                } label: {
                    Label(title(v), systemImage: v.kind.icon)
                }
                .disabled(vm.scanning)
            }
            Divider()
            Text(tr("网络卷扫描可能很慢。", "Scanning a network volume can be slow."))
        } label: {
            if iconOnly {
                Image(systemName: "externaldrive")
            } else {
                Label(tr("磁盘", "Volumes"), systemImage: "externaldrive").lineLimit(1).fixedSize()
            }
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .help(tr("扫描外接硬盘、网络卷等其它磁盘", "Scan external drives, network volumes and other disks"))
        .onAppear { store.refresh() }
    }

    private func title(_ v: VolumeInfo) -> String {
        let usage = v.total > 0
            ? tr("已用 \(formatSize(v.used)) / \(formatSize(v.total))",
                 "\(formatSize(v.used)) of \(formatSize(v.total)) used")
            : ""
        return "\(v.name) · \(v.kind.title)" + (usage.isEmpty ? "" : " · " + usage)
    }
}
