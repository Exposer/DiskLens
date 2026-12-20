import SwiftUI
import AppKit
import CryptoKit

// 重复文件查找:按大小分组 → 对首尾 64KB 做快速哈希 → 对剩下的做完整 SHA-256。
// 只读文件,不会修改任何东西;删除仍然走收集器 → 废纸篓。

enum DupState { case idle, running, done }

struct DupFile: Identifiable, Sendable {
    let url: URL
    let mod: Date?
    /// 磁盘上实际占用的大小。分组仍按逻辑大小,移入废纸篓后从扫描结果里扣除时用这个值,
    /// 与扫描树使用的分配大小一致(压缩文件的逻辑大小可能大得多)。
    var allocatedSize: Int64? = nil
    var id: String { url.path }
}

struct DupGroup: Identifiable, Sendable {
    let id = UUID()
    let size: Int64
    var files: [DupFile]
    /// 删到只剩一份能释放的空间
    var wasted: Int64 { size * Int64(max(0, files.count - 1)) }
}

/// 一次查找任务:线程安全地保存进度文字和取消标记
final class DupJob: @unchecked Sendable {
    private let lock = NSLock()
    private var cancelledFlag = false
    private var text = ""

    var isCancelled: Bool { lock.lock(); defer { lock.unlock() }; return cancelledFlag }
    /// `status`:取消后显示的文字。取消之后查找线程晚到的进度不再覆盖它
    ///(以前进度计时器会在 0.2 秒内把「正在停止…」换回旧的进度数字)
    func cancel(status: String? = nil) {
        lock.lock()
        cancelledFlag = true
        if let status { text = status }
        lock.unlock()
    }
    var status: String { lock.lock(); defer { lock.unlock() }; return text }
    func set(_ s: String) {
        lock.lock(); defer { lock.unlock() }
        guard !cancelledFlag else { return }
        text = s
    }
}

enum DupFinder {
    private static let skipNames: Set<String> = [".git", "node_modules", ".Trash", ".Spotlight-V100", ".fseventsd",
                                                  ".nofollow", ".resolve", ".vol",
                                                  // 依赖 / 虚拟环境 / 构建缓存:里面的“重复文件”几乎都是各个项目故意各存一份的,
                                                  // 一键保留最早的再清空收集器会把其中大部分项目弄坏
                                                  ".venv", "venv", "site-packages", "__pycache__", ".tox", ".mypy_cache",
                                                  "Pods", "Carthage", ".gradle", ".cargo", ".rustup", ".m2", ".npm",
                                                  ".pnpm-store", ".yarn", ".build", "DerivedData", ".bundle"]
    /// 系统目录:从 "/" 查找时不进去(自己选其中一个作为查找范围则不受限)
    private static let systemRoots: Set<String> = ["/System", "/Library", "/usr", "/opt", "/bin", "/sbin",
                                                    "/etc", "/var", "/private", "/cores", "/Applications"]

    /// 从 "/" 枚举时,firmlink 目录有时会以 `/System/Volumes/Data/...` 的形式出现,
    /// 和上面的名单对不上,系统目录就不会被跳过。比较前先剥掉这个前缀。
    static func canonicalVolumePath(_ path: String) -> String {
        let prefix = "/System/Volumes/Data"
        if path == prefix { return "/" }
        if path.hasPrefix(prefix + "/") { return String(path.dropFirst(prefix.count)) }
        return path
    }

    /// 这条路径是不是整盘查找时要跳过的系统目录(两种写法都认)
    static func isBlockedSystemRoot(_ path: String) -> Bool {
        let canon = canonicalVolumePath(path)
        return systemRoots.contains(path) || systemRoots.contains(canon)
    }

    static func shouldSkipRoot(_ root: URL) -> Bool {
        let root = root.standardizedFileURL
        let library = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library").standardizedFileURL
        return urlIsInside(root, of: library)
            || skipNames.contains(root.lastPathComponent)
            || root.pathExtension.lowercased() == "app"
    }

    static func find(root: URL, minSize: Int64, job: DupJob) -> [DupGroup] {
        let fm = FileManager.default
        let keys: [URLResourceKey] = [.isRegularFileKey, .isSymbolicLinkKey, .isDirectoryKey,
                                      .fileSizeKey, .contentModificationDateKey, .totalFileAllocatedSizeKey]
        let normalizedRoot = root.standardizedFileURL
        let libraryURL = fm.homeDirectoryForCurrentUser.appendingPathComponent("Library").standardizedFileURL
        let libraryPath = libraryURL.path
        // 枚举器不会把起点本身当作条目返回,所以在起点就是排除目录时必须提前退出。
        // 否则直接选中 .git / node_modules / .app 等目录会绕过下面的 skipDescendants 规则。
        if shouldSkipRoot(normalizedRoot) { return [] }
        // 与扫描器一致:不进入其它卷(外接盘、网络盘、磁盘映像),也不进入 /Volumes、云盘目录等
        let blockedMounts = DiskScanner.blockedMountPaths(root: normalizedRoot)

        // 1. 列出文件,按大小分组(跳过 .app 等包内部、.git、node_modules、~/Library)
        job.set(tr("正在列出文件…", "Listing files…"))
        guard let en = fm.enumerator(at: root, includingPropertiesForKeys: keys,
                                     options: [.skipsPackageDescendants],
                                     errorHandler: { _, _ in true }) else { return [] }
        var bySize: [Int64: [DupFile]] = [:]
        var seen = 0
        let keySet = Set(keys)
        var finished = false
        while !finished {
            // 每个条目一个自动释放池:否则整个遍历期间的临时对象都不会释放
            autoreleasepool {
                guard let obj = en.nextObject() else { finished = true; return }
                if job.isCancelled { finished = true; return }
                guard let u = obj as? URL, let v = try? u.resourceValues(forKeys: keySet) else { return }
                if v.isSymbolicLink == true {
                    // 只 return 不够:枚举器下一次还会深入链接目标,可能越出查找范围、进入其它卷,
                    // 循环链接还有遍历失控的风险。skipDescendants 对文件链接没有副作用,
                    // 对目录链接则阻止深入(和下面目录排除分支、扫描器一致)。
                    en.skipDescendants()
                    return
                }
                if v.isDirectory == true {
                    let p = u.standardizedFileURL.path
                    let canon = canonicalVolumePath(p)
                    if skipNames.contains(u.lastPathComponent) || p == libraryPath || canon == libraryPath
                        || isBlockedSystemRoot(p)
                        || DiskScanner.isSkippedPath(p) || DiskScanner.isSkippedPath(canon)
                        || blockedMounts.contains(p) || blockedMounts.contains(canon) {
                        en.skipDescendants()
                    }
                    return
                }
                guard v.isRegularFile == true, let sz = v.fileSize, Int64(sz) >= minSize else { return }
                let allocated = v.totalFileAllocatedSize.map { Int64($0) }
                bySize[Int64(sz), default: []].append(DupFile(url: u, mod: v.contentModificationDate, allocatedSize: allocated))
                seen += 1
                if seen % 200 == 0 {
                    job.set(tr("正在列出文件… 已找到 \(seen) 个候选", "Listing files… \(seen) candidates"))
                }
            }
        }
        if job.isCancelled { return [] }

        // 2. 只保留大小相同的组;硬链接(同一个 inode)不算重复,因为不占额外空间
        // SF_DATALESS:内容还没下载到本地的云文件(iCloud「优化储存空间」、Dropbox / OneDrive 的在线文件)。
        // 读它们会触发下载(离线时则读取失败),而且它们本来就不占本地空间,所以不参与比对。
        let dataless: UInt32 = 0x4000_0000
        var candidates: [(Int64, [DupFile])] = []
        for (size, files) in bySize where files.count >= 2 {
            var ids = Set<String>()
            var uniq: [DupFile] = []
            for f in files {
                var st = stat()
                // 查不到属性的文件直接不比对(以前会被当成同一个文件处理)
                guard lstat(f.url.path, &st) == 0 else { continue }
                if st.st_flags & dataless != 0 { continue }
                if ids.insert("\(st.st_dev)-\(st.st_ino)").inserted { uniq.append(f) }
            }
            if uniq.count >= 2 { candidates.append((size, uniq)) }
        }
        if job.isCancelled { return [] }

        // 3. 快速哈希(首尾 64KB),4. 完整哈希
        let partial = regroup(candidates, partial: true,
                              label: tr("快速比对", "Quick compare"), job: job)
        if job.isCancelled { return [] }
        let full = regroup(partial, partial: false,
                           label: tr("完整比对", "Full compare"), job: job)
        if job.isCancelled { return [] }

        return full
            .map { DupGroup(size: $0.0, files: $0.1.sorted { $0.url.path < $1.url.path }) }
            .sorted { $0.wasted > $1.wasted }
    }

    /// 对每个文件算哈希,把哈希相同的重新分成组(不足两个的丢弃)
    private static func regroup(_ groups: [(Int64, [DupFile])], partial: Bool,
                                label: String, job: DupJob) -> [(Int64, [DupFile])] {
        var flat: [(gi: Int, fi: Int)] = []
        for (gi, g) in groups.enumerated() {
            for fi in g.1.indices { flat.append((gi, fi)) }
        }
        var hashes = [String?](repeating: nil, count: flat.count)
        let lock = NSLock()
        var done = 0

        DispatchQueue.concurrentPerform(iterations: flat.count) { i in
            if job.isCancelled { return }
            let f = groups[flat[i].gi].1[flat[i].fi]
            let h = hash(url: f.url, size: groups[flat[i].gi].0, partial: partial, job: job)
            lock.lock()
            hashes[i] = h
            done += 1
            let d = done
            lock.unlock()
            if d % 10 == 0 { job.set("\(label) \(d)/\(flat.count)") }
        }
        if job.isCancelled { return [] }

        var out: [(Int64, [DupFile])] = []
        var idx = 0
        for g in groups {
            var byHash: [String: [DupFile]] = [:]
            for f in g.1 {
                if let h = hashes[idx] { byHash[h, default: []].append(f) }
                idx += 1
            }
            for (_, fs) in byHash where fs.count >= 2 { out.append((g.0, fs)) }
        }
        return out
    }

    private static func hash(url: URL, size: Int64, partial: Bool, job: DupJob) -> String? {
        autoreleasepool { hashFile(url: url, size: size, partial: partial, job: job) }
    }

    private static func hashFile(url: URL, size: Int64, partial: Bool, job: DupJob) -> String? {
        guard let h = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? h.close() }
        // 只读一遍的文件不要塞满系统文件缓存,否则会把其他程序用的缓存挤出去
        _ = fcntl(h.fileDescriptor, F_NOCACHE, 1)
        var hasher = SHA256()
        // 任何读取错误、或者读到的字节数和文件大小对不上(文件在比对期间被改了),都返回 nil:
        // 这个文件不参与分组。绝不能把“读不出来”当成“读完了”——否则两个都读不出来的文件
        // 会得到同样的哈希,被当成内容相同的重复文件。
        do {
            if partial {
                let part = 64 * 1024
                let head = try h.read(upToCount: part) ?? Data()
                guard Int64(head.count) == min(Int64(part), size) else { return nil }
                hasher.update(data: head)
                if size > Int64(part * 2) {
                    try h.seek(toOffset: UInt64(size) - UInt64(part))
                    let tail = try h.read(upToCount: part) ?? Data()
                    guard tail.count == part else { return nil }
                    hasher.update(data: tail)
                }
            } else {
                var total: Int64 = 0
                while true {
                    if job.isCancelled { return nil }
                    let n: Int = try autoreleasepool {
                        guard let d = try h.read(upToCount: 1 << 20), !d.isEmpty else { return 0 }
                        hasher.update(data: d)
                        return d.count
                    }
                    if n == 0 { break }
                    total += Int64(n)
                }
                guard total == size else { return nil }
            }
        } catch {
            return nil
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }
}

// MARK: - ViewModel 扩展

extension ViewModel {
    func resetDuplicateSearch() {
        dupJob?.cancel()
        dupJob = nil
        dupTimer?.invalidate()
        dupTimer = nil
        dupGroups = []
        dupState = .idle
        dupStatus = ""
        dupStopped = false
        dupScope = nil
    }

    func startDuplicateSearch() {
        guard dupState != .running, let folder = current?.url else { return }
        let job = DupJob()
        dupJob = job
        dupState = .running
        dupStopped = false
        dupGroups = []
        dupScope = folder
        dupStatus = tr("正在准备…", "Preparing…")
        let minSize = Int64(dupMinSizeMB) * 1024 * 1024

        dupTimer?.invalidate()
        dupTimer = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self, weak job] _ in
            guard let job else { return }
            let s = job.status
            Task { @MainActor in self?.dupStatus = s }
        }
        dupTimer?.tolerance = 0.1

        Task.detached(priority: .utility) { [weak self] in
            let groups: [DupGroup] = await runBlocking(qos: .utility) {
                DupFinder.find(root: folder, minSize: minSize, job: job)
            }
            await self?.finishDuplicateSearch(groups, job: job)
        }
    }

    private func finishDuplicateSearch(_ groups: [DupGroup], job: DupJob) {
        guard dupJob === job else { return }
        dupTimer?.invalidate()
        dupGroups = groups
        dupStopped = job.isCancelled
        dupState = .done
    }

    func stopDuplicateSearch() {
        guard dupState == .running else { return }
        let stopping = tr("正在停止…", "Stopping…")
        dupJob?.cancel(status: stopping)
        dupStatus = stopping
    }

    /// 清理之后,去掉已经不存在的文件,剩不到两份的组也去掉
    func pruneDuplicates() {
        let fm = FileManager.default
        dupGroups = dupGroups.compactMap { g in
            var g = g
            g.files = g.files.filter { fm.fileExists(atPath: $0.url.path) }
            return g.files.count >= 2 ? g : nil
        }
    }

    func dupNode(_ f: DupFile, size: Int64) -> Node {
        Node(url: f.url, name: f.url.lastPathComponent, isDir: false, size: f.allocatedSize ?? size)
    }

    /// 同一组里还没被收集的份数
    private func uncollectedCount(_ g: DupGroup) -> Int {
        g.files.filter { !isCollected(dupNode($0, size: g.size)) }.count
    }

    /// 永远至少留一份:只要收集这份会把整组都收集光,就不允许
    func canCollect(_ f: DupFile, in g: DupGroup) -> Bool {
        !isCollected(dupNode(f, size: g.size)) && uncollectedCount(g) > 1
    }

    /// 为一组算出:保留哪份、要从收集器里拿出来的路径、要新收集的节点。
    /// 保证这一组至少有一份不会被移到废纸篓;保留的那份被上级目录收集着时,返回 false 什么都不改
    private func planKeep(_ keeper: DupFile, in g: DupGroup,
                          release: inout Set<String>, add: inout [Node]) -> Bool {
        if isCoveredByCollectedFolder(keeper.url) { return false }
        release.insert(keeper.url.standardizedFileURL.path)
        for other in g.files where other.id != keeper.id { add.append(dupNode(other, size: g.size)) }
        return true
    }

    /// 一次性应用:先把要保留的拿出收集器,再批量收集其余的(只触发两次收集器更新,而不是每个文件一次)
    private func applyKeep(release: Set<String>, add: [Node]) {
        uncollect(paths: release)
        collect(contentsOf: add)
    }

    /// 保留这一份,其余加入收集器
    func keepOnly(_ f: DupFile, in g: DupGroup) {
        var release = Set<String>(), add: [Node] = []
        if planKeep(f, in: g, release: &release, add: &add) { applyKeep(release: release, add: add) }
    }

    /// 每组保留修改时间最早的一份,其余全部加入收集器。
    /// 最早的那份如果已被上级目录收集,就改保留次早的;整组都被收集的跳过。
    func collectDuplicatesKeepingOldest() {
        var release = Set<String>(), add: [Node] = []
        for g in dupGroups {
            let sorted = g.files.sorted {
                ($0.mod ?? .distantFuture, $0.url.path) < ($1.mod ?? .distantFuture, $1.url.path)
            }
            guard let keeper = sorted.first(where: { !isCoveredByCollectedFolder($0.url) }) else { continue }
            _ = planKeep(keeper, in: g, release: &release, add: &add)
        }
        applyKeep(release: release, add: add)
    }
}

// MARK: - 列表

struct DupListView: View {
    @ObservedObject var vm: ViewModel

    /// 已有查找结果或正在查找时,显示这次查找的目录;浏览到别的文件夹不会改变结果显示的范围。
    private var scopeName: String {
        if vm.dupState != .idle, let scope = vm.dupScope {
            return scope.lastPathComponent.isEmpty ? scope.path : scope.lastPathComponent
        }
        return vm.current?.displayName ?? "-"
    }

    private var totalWasted: Int64 { vm.dupGroups.reduce(0) { $0 + $1.wasted } }

    var body: some View {
        VStack(spacing: 0) {
            controls
            Divider()
            switch vm.dupState {
            case .idle:
                Text(tr("选择最小文件大小,然后点「开始查找」。\n\n只读取文件内容来比对,不会修改任何文件。为安全起见,不包含应用包内部、.git、node_modules、虚拟环境和依赖目录(.venv、Pods、.gradle、.cargo 等)、系统目录和 ~/Library。硬链接不算重复;还没下载到本地的云文件(iCloud 等)和读不出来的文件不参与比对。",
                        "Pick a minimum file size, then click Find Duplicates.\n\nFiles are only read for comparison, never modified. For safety, app bundles, .git, node_modules, virtual environments and dependency folders (.venv, Pods, .gradle, .cargo…), system folders and ~/Library are skipped. Hard links are not counted as duplicates; cloud files that aren't downloaded (iCloud etc.) and files that can't be read are left out."))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .padding(16)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            case .running:
                VStack(spacing: 10) {
                    ProgressView()
                    Text(vm.dupStatus)
                        .font(.callout.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .padding()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            case .done:
                results
            }
        }
    }

    private var controls: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "folder").foregroundStyle(.secondary)
                Text(tr("查找范围:\(scopeName)", "Scope: \(scopeName)"))
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            HStack {
                Text(tr("最小文件", "Min size")).font(.callout)
                Picker("", selection: $vm.dupMinSizeMB) {
                    Text("1 MB").tag(1)
                    Text("10 MB").tag(10)
                    Text("100 MB").tag(100)
                }
                .pickerStyle(.menu)
                .labelsHidden()
                .fixedSize()
                .disabled(vm.dupState == .running)
                Spacer()
                if vm.dupState == .running {
                    Button(role: .destructive) {
                        vm.stopDuplicateSearch()
                    } label: {
                        Label(tr("停止", "Stop"), systemImage: "stop.fill")
                    }
                } else {
                    Button {
                        vm.startDuplicateSearch()
                    } label: {
                        Label(vm.dupState == .done ? tr("重新查找", "Search Again") : tr("开始查找", "Find Duplicates"),
                              systemImage: "doc.on.doc")
                    }
                    .disabled(vm.current == nil)
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    @ViewBuilder
    private var results: some View {
        if vm.dupGroups.isEmpty {
            Text(vm.dupStopped
                 ? tr("已停止,还没有发现重复文件。", "Stopped; no duplicates found yet.")
                 : tr("没有发现重复文件。", "No duplicate files found."))
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(tr("\(vm.dupGroups.count) 组重复,删到每组只剩一份可释放",
                            "\(vm.dupGroups.count) duplicate group\(vm.dupGroups.count == 1 ? "" : "s"); keeping one of each frees"))
                        .font(.callout)
                    Spacer()
                    Text(formatSize(totalWasted)).font(.headline.monospacedDigit())
                }
                if vm.dupStopped {
                    Text(tr("查找被中途停止,结果不完整。", "The search was stopped early, so results are incomplete."))
                        .font(.caption)
                        .foregroundStyle(appWarn)
                }
                Button {
                    vm.collectDuplicatesKeepingOldest()
                } label: {
                    Label(tr("每组保留最早的一份,其余加入收集器",
                             "Keep the oldest of each; add the rest to Collector"),
                          systemImage: "tray.and.arrow.down")
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            Divider()
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(vm.dupGroups) { g in
                        DupGroupView(vm: vm, group: g)
                        Divider()
                    }
                }
            }
        }
    }
}

struct DupGroupView: View {
    @ObservedObject var vm: ViewModel
    let group: DupGroup
    @State private var expanded = false

    var body: some View {
        VStack(spacing: 0) {
            Button {
                expanded.toggle()
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: expanded ? "chevron.down" : "chevron.right")
                        .font(.caption)
                        .frame(width: 12)
                    Text(group.files.first?.url.lastPathComponent ?? "")
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Text("× \(group.files.count)").foregroundStyle(.secondary)
                    Spacer()
                    VStack(alignment: .trailing, spacing: 1) {
                        Text(tr("可释放 \(formatSize(group.wasted))", "frees \(formatSize(group.wasted))"))
                            .font(.callout.monospacedDigit())
                        Text(tr("每份 \(formatSize(group.size))", "\(formatSize(group.size)) each"))
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if expanded {
                ForEach(group.files) { f in fileRow(f) }
            }
        }
    }

    private func fileRow(_ f: DupFile) -> some View {
        let node = vm.dupNode(f, size: group.size)
        let dir = (f.url.deletingLastPathComponent().path as NSString).abbreviatingWithTildeInPath
        return HStack(spacing: 8) {
            Image(systemName: vm.isCollected(node) ? "tray.full.fill" : "doc")
                .foregroundStyle(vm.isCollected(node) ? appAccent : Color.secondary)
                .frame(width: 18)
            VStack(alignment: .leading, spacing: 2) {
                Text(dir)
                    .font(.caption)
                    .lineLimit(1)
                    .truncationMode(.head)
                if let m = f.mod {
                    Text(tr("修改于 \(formatDate(m))", "Modified \(formatDate(m))"))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 4)
            Button { vm.reveal(node) } label: { Image(systemName: "magnifyingglass") }
                .buttonStyle(.borderless).help(tr("在 Finder 中显示", "Reveal in Finder"))
            Button { vm.keepOnly(f, in: group) } label: { Image(systemName: "checkmark.circle") }
                .buttonStyle(.borderless)
                .help(tr("保留这一份,其余加入收集器", "Keep this one; add the others to Collector"))
            Button { vm.collect(node) } label: { Image(systemName: "tray.and.arrow.down") }
                .buttonStyle(.borderless)
                .disabled(!vm.canCollect(f, in: group))
                .help(tr("加入收集器(每组至少保留一份)", "Add to Collector (at least one copy always stays)"))
        }
        .padding(.leading, 30)
        .padding(.trailing, 12)
        .padding(.vertical, 5)
        .help(f.url.path)
    }
}
