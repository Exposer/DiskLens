import SwiftUI
import AppKit

// 应用卸载:列出已安装的应用,以及它们留在 ~/Library 里的缓存、偏好设置、数据等残留。
// 只做“找出来 + 放进收集器”,真正删除仍然走收集器的确认流程,而且只会移到废纸篓。
//
// 安全原则:残留必须按 bundle id 精确匹配(文件名完全等于 bundle id,或在已知位置里的固定写法);
// 只按应用名字匹配上的标成“按名称匹配”,默认不勾选,请用户自己核对;
// 苹果自带应用(com.apple.*)不找残留,避免误删系统数据。

enum LeftoverKind: String, Sendable {
    case support, caches, prefs, container, groupContainer, logs
    case savedState, httpStorage, webkit, cookies, scripts, launchAgent

    var title: String {
        switch self {
        case .support: return tr("应用数据", "App data")
        case .caches: return tr("缓存", "Caches")
        case .prefs: return tr("偏好设置", "Preferences")
        case .container: return tr("沙盒容器", "Sandbox container")
        case .groupContainer: return tr("共享容器", "Group container")
        case .logs: return tr("日志", "Logs")
        case .savedState: return tr("窗口状态", "Saved state")
        case .httpStorage: return tr("网络存储", "HTTP storage")
        case .webkit: return tr("网页数据", "WebKit data")
        case .cookies: return tr("Cookie", "Cookies")
        case .scripts: return tr("应用脚本", "App scripts")
        case .launchAgent: return tr("登录项", "Launch agent")
        }
    }
}

struct Leftover: Identifiable, Sendable {
    let url: URL
    let kind: LeftoverKind
    let byName: Bool          // true = 只是名字对得上、或 bundle id 只是部分匹配,需要用户核对
    var isDir = true
    var size: Int64 = 0
    var id: String { url.path }
}

struct InstalledApp: Identifiable, Sendable {
    let url: URL
    let name: String          // 访达里显示的名字(文件名,不含 .app)
    let names: [String]       // 可用于按名称匹配的名字(文件名、CFBundleName、CFBundleDisplayName)
    let bundleID: String
    var appSize: Int64 = 0
    var leftovers: [Leftover] = []
    var id: String { url.path }
    var totalSize: Int64 { appSize + leftovers.reduce(0) { $0 + $1.size } }
}

enum AppLeftovers {
    /// 太泛的名字不拿来按名称匹配:~/Library/Application Support/Google 之类是好几个产品共用的厂商目录
    static let genericNames: Set<String> = [
        "apple", "google", "microsoft", "adobe", "mozilla", "cache", "caches", "logs", "data",
        "backup", "temp", "tmp", "support", "preferences", "library", "documents", "default"
    ]

    /// 这个应用要不要找残留:没有 bundle id、不是反向域名格式、或是苹果自带应用的,都不找
    static func searchesLeftovers(bundleID: String) -> Bool {
        bundleID.contains(".") && !bundleID.hasPrefix("com.apple.") && !bundleID.contains("/")
    }

    /// 名字能不能用来按名称匹配
    static func isUsableName(_ name: String) -> Bool {
        name.count >= 3 && !name.contains("/") && !name.hasPrefix(".")
            && !genericNames.contains(name.lowercased())
    }

    /// 一个条目和 bundle id 的匹配程度
    enum MatchStrength: Equatable {
        case none
        case exact      // 一定是这个应用的:默认勾选
        case partial    // 看起来相关但不能确定(比如兄弟应用 com.foo.App.canary):标成“请核对”,默认不勾选
    }

    /// 苹果的团队 ID:10 位大写字母 / 数字
    private static func isTeamID(_ s: Substring) -> Bool {
        s.count == 10 && s.allSatisfy { ($0.isASCII && $0.isUppercase) || $0.isNumber }
    }

    /// ~/Library/Group Containers 下的条目:`<id>`、`group.<id>`、`<团队ID>.<id>` 是精确匹配;
    /// 其它以 `.<id>` 结尾的只算部分匹配(可能是别的应用的 id 恰好以它结尾)
    static func groupContainerStrength(_ entry: String, bundleID: String) -> MatchStrength {
        if entry == bundleID || entry == "group." + bundleID { return .exact }
        let suffix = "." + bundleID
        guard entry.hasSuffix(suffix) else { return .none }
        return isTeamID(entry.dropLast(suffix.count)) ? .exact : .partial
    }

    /// ~/Library/LaunchAgents 下的 plist:`<id>.plist` 精确;`<id>.<后缀>.plist` 可能是兄弟应用
    /// (com.google.Chrome.canary 就以 com.google.Chrome 开头),只算部分匹配
    static func launchAgentStrength(_ entry: String, bundleID: String) -> MatchStrength {
        guard entry.hasSuffix(".plist") else { return .none }
        let stem = String(entry.dropLast(".plist".count))
        if stem == bundleID { return .exact }
        return stem.hasPrefix(bundleID + ".") ? .partial : .none
    }

    /// 在 `home` 下按固定位置找一个应用的残留。`exists` 和两份目录列表由调用方传入,所以这里不碰磁盘,可以单元测试。
    static func find(bundleID: String, names: [String], home: URL,
                     groupContainers: [String], launchAgents: [String],
                     exists: (URL) -> Bool) -> [Leftover] {
        guard searchesLeftovers(bundleID: bundleID) else { return [] }
        let lib = home.appendingPathComponent("Library", isDirectory: true)
        var out: [Leftover] = []
        var seen = Set<String>()
        func add(_ rel: String, _ kind: LeftoverKind, byName: Bool) {
            let u = lib.appendingPathComponent(rel)
            guard seen.insert(u.path).inserted, exists(u) else { return }
            out.append(Leftover(url: u, kind: kind, byName: byName))
        }
        // 按 bundle id:文件名必须完全一致
        add("Application Support/\(bundleID)", .support, byName: false)
        add("Caches/\(bundleID)", .caches, byName: false)
        add("Preferences/\(bundleID).plist", .prefs, byName: false)
        add("Containers/\(bundleID)", .container, byName: false)
        add("Saved Application State/\(bundleID).savedState", .savedState, byName: false)
        add("HTTPStorages/\(bundleID)", .httpStorage, byName: false)
        add("WebKit/\(bundleID)", .webkit, byName: false)
        add("Cookies/\(bundleID).binarycookies", .cookies, byName: false)
        add("Application Scripts/\(bundleID)", .scripts, byName: false)
        add("Logs/\(bundleID)", .logs, byName: false)
        // 部分匹配和按名字匹配一样标记,让用户核对、默认不勾选
        for g in groupContainers {
            let m = groupContainerStrength(g, bundleID: bundleID)
            if m != .none { add("Group Containers/\(g)", .groupContainer, byName: m == .partial) }
        }
        for l in launchAgents {
            let m = launchAgentStrength(l, bundleID: bundleID)
            if m != .none { add("LaunchAgents/\(l)", .launchAgent, byName: m == .partial) }
        }
        // 按名字:只看三个最常见的位置,而且标成“按名称匹配”
        for name in names where isUsableName(name) {
            add("Application Support/\(name)", .support, byName: true)
            add("Caches/\(name)", .caches, byName: true)
            add("Logs/\(name)", .logs, byName: true)
        }
        return out
    }

    // MARK: 磁盘部分

    private static func isDirectory(_ url: URL) -> Bool {
        (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory ?? false
    }

    /// 一个文件或文件夹占用的磁盘空间(文件夹要遍历)
    static func itemSize(_ url: URL, isDir: Bool) -> Int64 {
        if isDir { return HogScanner.size(of: url) }
        let v = try? url.resourceValues(forKeys: [.totalFileAllocatedSizeKey])
        return Int64(v?.totalFileAllocatedSize ?? 0)
    }

    private static func entries(of url: URL) -> [String] {
        (try? FileManager.default.contentsOfDirectory(atPath: url.path)) ?? []
    }

    /// 枚举 /Applications 和 ~/Applications(再往下一层,比如 /Applications/Utilities、厂商文件夹),并找出各自的残留。
    /// 这一步只做 stat,很快;大小另由 measure 统计。
    static func installedApps(home: URL = FileManager.default.homeDirectoryForCurrentUser) -> [InstalledApp] {
        let fm = FileManager.default
        let roots = [URL(fileURLWithPath: "/Applications", isDirectory: true),
                     home.appendingPathComponent("Applications", isDirectory: true)]
        var bundles: [URL] = []
        for root in roots {
            let keys: [URLResourceKey] = [.isDirectoryKey, .isSymbolicLinkKey]
            guard let top = try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: keys,
                                                        options: [.skipsHiddenFiles]) else { continue }
            for u in top {
                let v = try? u.resourceValues(forKeys: Set(keys))
                if v?.isSymbolicLink == true { continue }
                if u.pathExtension == "app" { bundles.append(u); continue }
                guard v?.isDirectory == true,
                      let sub = try? fm.contentsOfDirectory(at: u, includingPropertiesForKeys: keys,
                                                            options: [.skipsHiddenFiles]) else { continue }
                for s in sub where s.pathExtension == "app"
                    && (try? s.resourceValues(forKeys: [.isSymbolicLinkKey]))?.isSymbolicLink != true {
                    bundles.append(s)
                }
            }
        }
        let lib = home.appendingPathComponent("Library", isDirectory: true)
        let groups = entries(of: lib.appendingPathComponent("Group Containers"))
        let agents = entries(of: lib.appendingPathComponent("LaunchAgents"))

        var apps: [InstalledApp] = []
        var claimed = Set<String>()       // 已经分配过残留的 bundle id
        for b in bundles {
            let info = Bundle(url: b)?.infoDictionary ?? [:]
            let id = info["CFBundleIdentifier"] as? String ?? ""
            let stem = b.deletingPathExtension().lastPathComponent
            var names = [stem]
            for k in ["CFBundleName", "CFBundleDisplayName"] {
                if let n = info[k] as? String, !names.contains(n) { names.append(n) }
            }
            var left = find(bundleID: id, names: names, home: home, groupContainers: groups,
                            launchAgents: agents, exists: { fm.fileExists(atPath: $0.path) })
            for i in left.indices { left[i].isDir = isDirectory(left[i].url) }
            // 同一个应用装了两份(/Applications 和 ~/Applications)时,它们共用同一批残留:只算在第一份上,
            // 否则两份都带着同样的路径,勾选状态互相串、收集时也会重复
            if !id.isEmpty, !claimed.insert(id).inserted { left = [] }
            apps.append(InstalledApp(url: b, name: stem, names: names, bundleID: id, leftovers: left))
        }
        return apps.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    /// 统计每个应用及其残留的大小(多核并行,可能要几十秒)
    static func measure(_ apps: [InstalledApp]) -> [InstalledApp] {
        var out = apps
        let lock = NSLock()
        DispatchQueue.concurrentPerform(iterations: apps.count) { i in
            var a = apps[i]
            a.appSize = itemSize(a.url, isDir: true)
            for j in a.leftovers.indices {
                a.leftovers[j].size = itemSize(a.leftovers[j].url, isDir: a.leftovers[j].isDir)
            }
            lock.lock(); out[i] = a; lock.unlock()
        }
        return out
    }

    static func isRunning(_ app: InstalledApp) -> Bool {
        guard !app.bundleID.isEmpty else { return false }
        return NSWorkspace.shared.runningApplications.contains { $0.bundleIdentifier == app.bundleID }
    }

    /// 正在运行的应用的 bundle id。列表每一行都要判断“是否在运行”,
    /// 逐行去扫一遍运行中的进程很慢,所以每次绘制只取一次
    static func runningBundleIDs() -> Set<String> {
        Set(NSWorkspace.shared.runningApplications.compactMap { $0.bundleIdentifier })
    }
}

// MARK: - ViewModel

extension ViewModel {
    /// 默认勾选:应用本身 + 按 bundle id 精确匹配的残留;按名称匹配的默认不勾选。
    /// 测试里用:重新列出后 appChecked 的保留逻辑在 finishListingApps 里
    static func defaultChecked(for apps: [InstalledApp]) -> Set<String> {
        var s = Set<String>()
        for a in apps {
            s.insert(a.url.path)
            for l in a.leftovers where !l.byName { s.insert(l.url.path) }
        }
        return s
    }

    func loadApps() {
        guard !appsLoading else { appsReloadQueued = true; return }
        appsLoading = true
        Task.detached(priority: .utility) { [weak self] in
            let listed = await runBlocking(qos: .utility) { AppLeftovers.installedApps() }
            _ = await self?.finishListingApps(listed)
            let sized = await runBlocking(qos: .utility) { AppLeftovers.measure(listed) }
            await self?.finishSizingApps(sized)
        }
    }

    func finishListingApps(_ listed: [InstalledApp]) -> Set<String> {
        let fresh = Self.defaultChecked(for: listed)
        let oldDefaults = Self.defaultChecked(for: apps)
        let firstLoad = !appsListedOnce
        appsListedOnce = true
        if firstLoad || (appChecked == oldDefaults && !appChecked.isEmpty) {
            // 第一次载入,或没人改过勾选:直接用默认勾选。
            // 用户把所有项都取消后勾选为空,重新列出时要保持为空。
            appChecked = fresh
        } else {
            // 重新列出(清理后 / 手动刷新)时保留用户的勾选决定:被明确勾上或取消过的项照旧,
            // 新出现的项才用默认勾选。以前每次清理应用残留后 loadApps 把用户的勾选全部重置
            var next = fresh
            for id in appChecked where !oldDefaults.contains(id) { next.insert(id) }   // 用户明确勾上的
            for id in oldDefaults where !appChecked.contains(id) { next.remove(id) }   // 用户明确取消的
            appChecked = next
        }
        apps = listed
        return appChecked
    }

    private func finishSizingApps(_ sized: [InstalledApp]) {
        apps = sized.sorted { $0.totalSize > $1.totalSize }
        appsLoading = false
        if appsReloadQueued {
            appsReloadQueued = false
            loadApps()
        }
    }

    /// 这个应用当前勾选的项目(应用本身 + 勾选的残留),做成收集器里的节点
    func nodesForApp(_ app: InstalledApp) -> [Node] {
        var out: [Node] = []
        if appChecked.contains(app.url.path) {
            out.append(Node(url: app.url, name: app.name, isDir: true, size: app.appSize))
        }
        for l in app.leftovers where appChecked.contains(l.id) {
            out.append(Node(url: l.url, name: "\(app.name) · \(l.kind.title)", isDir: l.isDir, size: l.size))
        }
        return out
    }

    func collectApp(_ app: InstalledApp) {
        if AppLeftovers.isRunning(app) {
            errorMessage = tr("「\(app.name)」正在运行,请先退出它再卸载。",
                              "“\(app.name)” is running. Quit it before uninstalling.")
            return
        }
        collect(contentsOf: nodesForApp(app))
    }
}

// MARK: - 列表

struct AppListView: View {
    @ObservedObject var vm: ViewModel
    @State private var expanded: String?
    @State private var query = ""

    private var shown: [InstalledApp] {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return vm.apps }
        return vm.apps.filter {
            $0.name.localizedCaseInsensitiveContains(q) || $0.bundleID.localizedCaseInsensitiveContains(q)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            if vm.apps.isEmpty {
                if vm.appsLoading {
                    VStack(spacing: 10) {
                        ProgressView()
                        Text(tr("正在查找应用…", "Looking for apps…")).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    Text(tr("没有找到应用", "No apps found"))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        let running = AppLeftovers.runningBundleIDs()
                        ForEach(shown) { app in
                            row(app, running: running.contains(app.bundleID))
                            Divider()
                        }
                    }
                }
                Text(tr("只列出 /Applications 和 ~/Applications 里的应用。残留按 bundle id 精确匹配;按名称匹配和只部分匹配的默认不勾选,请核对后再放进收集器。苹果自带应用不查找残留。",
                        "Lists apps in /Applications and ~/Applications. Leftovers are matched by exact bundle id; name-only and partial matches start unchecked, so review them before adding. Apple's own apps are not searched for leftovers."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(6)
            }
        }
        .onAppear { if vm.apps.isEmpty && !vm.appsLoading { vm.loadApps() } }
    }

    private var header: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField(tr("搜索应用名或 bundle id", "Search app name or bundle id"), text: $query)
                .textFieldStyle(.plain)
            if vm.appsLoading && !vm.apps.isEmpty {
                ProgressView().controlSize(.small)
                    .help(tr("正在统计大小…", "Measuring sizes…"))
            }
            Button { vm.loadApps() } label: { Image(systemName: "arrow.clockwise") }
                .buttonStyle(.borderless)
                .disabled(vm.appsLoading)
                .help(tr("重新查找", "Look again"))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    private func icon(_ app: InstalledApp) -> NSImage {
        // 列表每次重绘都会为每一行要一次图标;NSWorkspace 没有自己的缓存,每次都去读磁盘上的
        // 资源文件。按路径记住 28×28 的版本,重绘时直接复用
        let key = app.url.path as NSString
        if let cached = Self.iconCache.object(forKey: key) { return cached }
        let i = NSWorkspace.shared.icon(forFile: app.url.path)
        i.size = NSSize(width: 28, height: 28)
        Self.iconCache.setObject(i, forKey: key)
        return i
    }

    private static let iconCache = NSCache<NSString, NSImage>()

    private func row(_ app: InstalledApp, running: Bool) -> some View {
        let open = expanded == app.id
        return VStack(spacing: 0) {
            Button {
                expanded = open ? nil : app.id
            } label: {
                HStack(spacing: 8) {
                    Image(nsImage: icon(app)).frame(width: 28, height: 28)
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(app.name).lineLimit(1)
                            if running && !app.bundleID.isEmpty {
                                Text(tr("运行中", "Running"))
                                    .font(.caption2)
                                    .padding(.horizontal, 6).padding(.vertical, 1)
                                    .background(Capsule().fill(appWarn.opacity(0.2)))
                                    .foregroundStyle(appWarn)
                            }
                        }
                        Text(app.leftovers.isEmpty
                             ? tr("没有找到残留", "No leftovers found")
                             : tr("另有 \(app.leftovers.count) 项残留 · \(formatSize(app.leftovers.reduce(0) { $0 + $1.size }))",
                                  "+ \(app.leftovers.count) leftover items · \(formatSize(app.leftovers.reduce(0) { $0 + $1.size }))"))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 4)
                    Text(formatSize(app.totalSize))
                        .font(.callout.monospacedDigit())
                        .foregroundStyle(.secondary)
                    Image(systemName: open ? "chevron.down" : "chevron.right")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(width: 12)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if open { details(app) }
        }
    }

    private func checkRow(id: String, title: String, subtitle: String?, size: Int64, url: URL, byName: Bool) -> some View {
        HStack(spacing: 8) {
            Toggle("", isOn: Binding(
                get: { vm.appChecked.contains(id) },
                set: { on in
                    if on { vm.appChecked.insert(id) } else { vm.appChecked.remove(id) }
                }))
                .labelsHidden()
                .toggleStyle(.checkbox)
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    Text(title).font(.callout).lineLimit(1)
                    if byName {
                        Text(tr("匹配不够精确,请核对", "Partial match — please verify"))
                            .font(.caption2)
                            .padding(.horizontal, 6).padding(.vertical, 1)
                            .background(Capsule().fill(appWarn.opacity(0.2)))
                            .foregroundStyle(appWarn)
                    }
                }
                Text((url.path as NSString).abbreviatingWithTildeInPath)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer(minLength: 4)
            Text(formatSize(size)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            Button { NSWorkspace.shared.activateFileViewerSelecting([url]) } label: {
                Image(systemName: "magnifyingglass")
            }
            .buttonStyle(.borderless)
            .help(tr("在 Finder 中显示", "Reveal in Finder"))
        }
        .padding(.leading, 48)
        .padding(.trailing, 12)
        .padding(.vertical, 3)
    }

    private func details(_ app: InstalledApp) -> some View {
        let nodes = vm.nodesForApp(app)
        let total = nodes.reduce(Int64(0)) { $0 + $1.size }
        return VStack(spacing: 0) {
            checkRow(id: app.url.path, title: tr("应用本身", "The app itself"), subtitle: nil,
                     size: app.appSize, url: app.url, byName: false)
            ForEach(app.leftovers) { l in
                checkRow(id: l.id, title: l.kind.title, subtitle: nil, size: l.size, url: l.url, byName: l.byName)
            }
            HStack {
                Text(app.bundleID.isEmpty ? tr("没有 bundle id", "No bundle id") : app.bundleID)
                    .font(.caption2).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                Spacer()
                Button {
                    vm.collectApp(app)
                } label: {
                    Label(tr("加入收集器(\(nodes.count) 项 · \(formatSize(total)))",
                             "Add to Collector (\(nodes.count) items · \(formatSize(total)))"),
                          systemImage: "tray.and.arrow.down")
                }
                .disabled(nodes.isEmpty)
            }
            .padding(.leading, 48)
            .padding(.trailing, 12)
            .padding(.vertical, 6)
        }
        .padding(.bottom, 4)
        .background(Color.secondary.opacity(0.06))
    }
}
