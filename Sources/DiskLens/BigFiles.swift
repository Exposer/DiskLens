import SwiftUI
import AppKit

// 大文件排行榜:当前文件夹整棵子树里最大的文件,可以按“多久没修改过”筛选。
// 直接使用内存里的扫描结果(≥2MB 的文件),所以切换标签是瞬间的。

enum BigSort: CaseIterable, Hashable {
    case size, oldest

    var title: String {
        switch self {
        case .size: return tr("按大小", "By size")
        case .oldest: return tr("最久没动过在前", "Oldest first")
        }
    }
}

/// 时间筛选和排序依据哪个时间
enum BigTimeBasis: CaseIterable, Hashable {
    case modified      // 最后修改时间(来自扫描结果,瞬间)
    case lastUsed      // 最近使用:打开时间(Spotlight 记录)和修改时间里较新的一个

    var title: String {
        switch self {
        case .modified: return tr("按修改时间", "By modified date")
        case .lastUsed: return tr("按最近使用", "By last used")
        }
    }
}

struct BigFile: Identifiable {
    let node: Node
    let category: Category
    /// 筛选和排序用的时间:按修改时间时就是修改时间;按最近使用时是 max(修改时间, 最后打开时间)
    var date: Date? = nil
    var id: ObjectIdentifier { node.id }
    var mod: Date? { node.mod }
}

/// 大文件排行榜的筛选条件。做成纯值 + 纯函数,不碰界面和磁盘,方便单元测试。
struct BigFileQuery {
    var category: Category? = nil
    /// 只保留这个时间之前的文件(按 basis 取修改时间或最近使用时间);没有时间的文件在筛选时排除
    var modifiedBefore: Date? = nil
    /// 名称 / 路径搜索:按空白分成多个词,每个词都要出现(不分大小写、不分音标)
    var text = ""
    /// 最小字节数,0 = 不限
    var minSize: Int64 = 0
    var sort: BigSort = .size
    var limit = 100
    var basis: BigTimeBasis = .modified
    /// 路径 → 最后打开时间(`Date.distantPast` = Spotlight 没有记录)。只在 basis == .lastUsed 时用
    var lastOpened: [String: Date] = [:]
    /// 按最近使用时,只在最大的这么多个文件里找:每个文件都要问一次 Spotlight,整盘几万个文件问不过来
    static let lastUsedCandidateCap = 5000

    /// 搜索词(已小写、去掉首尾空白);空 = 不按名称筛选
    var terms: [String] {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .split(whereSeparator: { $0.isWhitespace }).map(String.init)
    }

    /// 名称或相对路径是否匹配所有搜索词(路径包含上级文件夹名,所以搜 "node_modules" 能找到它里面的文件)
    static func matches(terms: [String], relativePath: String, name: String) -> Bool {
        if terms.isEmpty { return true }
        let hay = (relativePath.isEmpty ? name : relativePath + "/" + name)
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
        return terms.allSatisfy { hay.contains($0) }
    }

    /// 一个文件用来筛选 / 排序的时间
    func effectiveDate(of n: Node) -> Date? {
        guard basis == .lastUsed else { return n.mod }
        var opened = lastOpened[n.url.path]
        if opened == .distantPast { opened = nil }       // Spotlight 没有记录
        return [n.mod, opened].compactMap { $0 }.max()
    }

    /// 第一步:除时间以外的所有筛选。按最近使用时,只留最大的 lastUsedCandidateCap 个(见上)
    func candidates(in root: Node) -> [BigFile] {
        let terms = self.terms
        var out: [BigFile] = []
        func walk(_ n: Node, inApp: Bool, relPath: String) {
            for c in n.children where !c.isAggregate {
                if c.isDir {
                    walk(c, inApp: inApp || c.isAppBundle,
                         relPath: relPath.isEmpty ? c.name : relPath + "/" + c.name)
                } else {
                    if c.size < minSize { continue }
                    let cat = Category.of(ext: c.ext, inApp: inApp)
                    if let category, category != cat { continue }
                    if !Self.matches(terms: terms, relativePath: relPath, name: c.name) { continue }
                    out.append(BigFile(node: c, category: cat))
                }
            }
        }
        walk(root, inApp: root.isInsideApp, relPath: "")
        if basis == .lastUsed, out.count > Self.lastUsedCandidateCap {
            out.sort { $0.node.size > $1.node.size }
            out = Array(out.prefix(Self.lastUsedCandidateCap))
        }
        return out
    }

    /// 第二步:按时间筛选、排序,截到 limit 个
    func finish(_ candidates: [BigFile]) -> [BigFile] {
        var out: [BigFile] = []
        out.reserveCapacity(candidates.count)
        for c in candidates {
            let d = effectiveDate(of: c.node)
            if let modifiedBefore {
                guard let d, d < modifiedBefore else { continue }
            }
            out.append(BigFile(node: c.node, category: c.category, date: d))
        }
        switch sort {
        case .size:
            out.sort { $0.node.size > $1.node.size }
        case .oldest:
            out.sort {
                let a = $0.date ?? .distantFuture
                let b = $1.date ?? .distantFuture
                return a == b ? $0.node.size > $1.node.size : a < b
            }
        }
        return Array(out.prefix(limit))
    }

    /// 在 `root` 的整棵子树里找出符合条件的文件,排好序并截到 limit 个。
    /// 只会看到扫描结果里有的节点(≥2MB 的文件;更小的被合并成“小文件”,不在其中)。
    func run(in root: Node) -> [BigFile] {
        finish(candidates(in: root))
    }
}

/// 文件最后一次被打开的时间:Spotlight 的 kMDItemLastUsedDate。没有记录(没被打开过、或这个卷没有索引)返回 nil
enum LastOpened {
    static func date(of path: String) -> Date? {
        guard let item = MDItemCreateWithURL(kCFAllocatorDefault, URL(fileURLWithPath: path) as CFURL),
              let v = MDItemCopyAttribute(item, kMDItemLastUsedDate) else { return nil }
        return (v as AnyObject) as? Date
    }

    /// 这次要去查的路径:还没缓存、也不在查询中的。去重靠它:查询要几秒,期间每次刷新(搜索框每敲一个字都会刷新)
    /// 都会重新算候选,不排除“正在查”的就会叠起一轮又一轮重复的 Spotlight 查询
    static func pathsToFetch(candidates: [String], cached: [String: Date], inFlight: Set<String>) -> [String] {
        candidates.filter { cached[$0] == nil && !inFlight.contains($0) }
    }

    /// 并行查一批文件;每个路径都有结果,查不到的记成 distantPast(以后不再重复查)
    static func fetch(_ paths: [String]) -> [String: Date] {
        var out = [String: Date](minimumCapacity: paths.count)
        let lock = NSLock()
        DispatchQueue.concurrentPerform(iterations: paths.count) { i in
            let d = date(of: paths[i]) ?? .distantPast
            lock.lock(); out[paths[i]] = d; lock.unlock()
        }
        return out
    }
}

extension ViewModel {
    func refreshBigFiles() {
        guard viewMode == .big, let cur = current else {
            bigFiles = []
            bigLoadingUsage = false
            return
        }
        let cutoff: Date? = bigMinAgeMonths > 0
            ? Calendar.current.date(byAdding: .month, value: -bigMinAgeMonths, to: Date())
            : nil
        var q = BigFileQuery(category: bigFilter, modifiedBefore: cutoff, text: bigQuery,
                             minSize: Int64(bigMinSizeMB) * 1_000_000, sort: bigSort, limit: bigLimit,
                             basis: bigBasis)
        guard bigBasis == .lastUsed else {
            bigLoadingUsage = false
            bigFiles = q.run(in: cur)
            return
        }
        let cands = q.candidates(in: cur)
        let missing = LastOpened.pathsToFetch(candidates: cands.map { $0.node.url.path },
                                              cached: lastOpenedCache, inFlight: lastOpenedInFlight)
        q.lastOpened = lastOpenedCache
        bigFiles = q.finish(cands)           // 先用已有的数据显示,没查到的暂时按修改时间
        if !missing.isEmpty { fetchLastOpened(missing) }
        bigLoadingUsage = !lastOpenedInFlight.isEmpty
    }

    /// 在后台向 Spotlight 查这些文件的最后打开时间,查完再刷新一次。
    /// 已经在查的路径记在 lastOpenedInFlight 里,之后的刷新(比如搜索框每敲一个字)不会再重复去查
    private func fetchLastOpened(_ paths: [String]) {
        lastOpenedInFlight.formUnion(paths)
        Task.detached(priority: .utility) { [weak self] in
            let result = await runBlocking(qos: .utility) { LastOpened.fetch(paths) }
            await self?.finishLastOpened(result, paths: paths)
        }
    }

    private func finishLastOpened(_ result: [String: Date], paths: [String]) {
        lastOpenedCache.merge(result) { _, new in new }      // 开始新扫描后才到的结果也有用(按路径记的),照样留下
        lastOpenedInFlight.subtract(paths)
        refreshBigFiles()
    }

    /// 有没有在按名称 / 大小 / 时间 / 类型筛选(决定空结果时显示哪句提示)
    var bigIsFiltering: Bool {
        bigMinAgeMonths > 0 || bigMinSizeMB > 0 || bigFilter != nil
            || !bigQuery.trimmingCharacters(in: .whitespaces).isEmpty
    }
}

struct BigFileListView: View {
    @ObservedObject var vm: ViewModel
    let node: Node
    @FocusState private var searchFocused: Bool

    var body: some View {
        let total = vm.bigFiles.reduce(Int64(0)) { $0 + $1.node.size }
        let maxSize = max(vm.bigFiles.map { $0.node.size }.max() ?? 1, 1)

        VStack(spacing: 0) {
            filters(total: total)
            Divider()

            if vm.bigFiles.isEmpty {
                Text(vm.bigIsFiltering
                     ? tr("没有符合条件的文件(只搜索 2MB 以上的文件)",
                          "No matching files (only files of 2 MB or more are searched)")
                     : tr("这里没有 2MB 以上的文件", "No files of 2 MB or more here"))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(Array(vm.bigFiles.enumerated()), id: \.element.id) { i, bf in
                            row(rank: i + 1, bf, maxSize: maxSize)
                        }
                    }
                }
                Text(vm.bigBasis == .lastUsed
                     ? tr("只统计 2MB 以上的文件;“最近使用”取打开时间(Spotlight 记录)和修改时间里较新的一个,没有索引的磁盘只能看修改时间;只在最大的 \(BigFileQuery.lastUsedCandidateCap) 个文件里找。",
                          "Only files of 2 MB or more are ranked. “Last used” is the newer of the last-opened time (from Spotlight) and the modified time; volumes without an index only have the modified time. Only the largest \(BigFileQuery.lastUsedCandidateCap) files are checked.")
                     : tr("只统计 2MB 以上的文件;路径相对于当前文件夹;时间是文件的最后修改时间。",
                          "Only files of 2 MB or more are ranked; paths are relative to the current folder; dates are last-modified times."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(6)
            }
        }
    }

    private func filters(total: Int64) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField(tr("搜索文件名或文件夹名(多个词用空格隔开)", "Search file or folder names (separate words with spaces)"),
                          text: $vm.bigQuery)
                    .textFieldStyle(.plain)
                    .focused($searchFocused)
                    .onChange(of: vm.searchFocusTick) { _ in searchFocused = true }
                if !vm.bigQuery.isEmpty {
                    Button { vm.bigQuery = "" } label: { Image(systemName: "xmark.circle.fill") }
                        .buttonStyle(.borderless)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(RoundedRectangle(cornerRadius: 6).fill(.quaternary))
            HStack(spacing: 8) {
                Picker("", selection: $vm.bigFilter) {
                    Text(tr("全部类型", "All types")).tag(Category?.none)
                    ForEach(Category.allCases) { cat in
                        Text(cat.title).tag(Category?.some(cat))
                    }
                }
                .pickerStyle(.menu)
                .labelsHidden()
                .fixedSize()

                Picker("", selection: $vm.bigMinAgeMonths) {
                    let used = vm.bigBasis == .lastUsed
                    Text(used ? tr("不限使用时间", "Any last-used date") : tr("不限修改时间", "Any modified date")).tag(0)
                    Text(used ? tr("超过 3 个月没用过", "Not used in 3+ months") : tr("超过 3 个月没修改", "Not modified in 3+ months")).tag(3)
                    Text(used ? tr("超过 6 个月没用过", "Not used in 6+ months") : tr("超过 6 个月没修改", "Not modified in 6+ months")).tag(6)
                    Text(used ? tr("超过 1 年没用过", "Not used in 1+ year") : tr("超过 1 年没修改", "Not modified in 1+ year")).tag(12)
                    Text(used ? tr("超过 2 年没用过", "Not used in 2+ years") : tr("超过 2 年没修改", "Not modified in 2+ years")).tag(24)
                }
                .pickerStyle(.menu)
                .labelsHidden()
                .fixedSize()
            }
            HStack(spacing: 8) {
                Picker("", selection: $vm.bigBasis) {
                    ForEach(BigTimeBasis.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .pickerStyle(.menu)
                .labelsHidden()
                .fixedSize()
                .help(tr("“最近使用”会向 Spotlight 查文件最后一次被打开的时间", "“Last used” asks Spotlight when each file was last opened"))

                if vm.bigLoadingUsage { ProgressView().controlSize(.small) }
                Spacer()
            }
            HStack(spacing: 8) {
                Picker("", selection: $vm.bigMinSizeMB) {
                    Text(tr("不限大小", "Any size")).tag(0)
                    Text(tr("≥ 10 MB", "≥ 10 MB")).tag(10)
                    Text(tr("≥ 50 MB", "≥ 50 MB")).tag(50)
                    Text(tr("≥ 100 MB", "≥ 100 MB")).tag(100)
                    Text(tr("≥ 500 MB", "≥ 500 MB")).tag(500)
                    Text(tr("≥ 1 GB", "≥ 1 GB")).tag(1000)
                }
                .pickerStyle(.menu)
                .labelsHidden()
                .fixedSize()

                Picker("", selection: $vm.bigSort) {
                    ForEach(BigSort.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .pickerStyle(.menu)
                .labelsHidden()
                .fixedSize()

                Picker("", selection: $vm.bigLimit) {
                    Text(tr("前 50 个", "Top 50")).tag(50)
                    Text(tr("前 100 个", "Top 100")).tag(100)
                    Text(tr("前 200 个", "Top 200")).tag(200)
                }
                .pickerStyle(.menu)
                .labelsHidden()
                .fixedSize()

                Spacer()
                Text(tr("共 \(vm.bigFiles.count) 个 · \(formatSize(total))",
                        "\(vm.bigFiles.count) files · \(formatSize(total))"))
                    .font(.callout.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    private func relativeDir(_ n: Node) -> String {
        let base = node.url.standardizedFileURL.path
        let dir = n.url.deletingLastPathComponent().standardizedFileURL.path
        if dir == base { return "." }
        if dir.hasPrefix(base + "/") { return String(dir.dropFirst(base.count + 1)) }
        return (dir as NSString).abbreviatingWithTildeInPath
    }

    /// 超过一年没修改的显示成橙色,提醒这是“很久没碰过”的文件
    private func ageColor(_ d: Date) -> Color {
        let oneYearAgo = Calendar.current.date(byAdding: .year, value: -1, to: Date()) ?? .distantPast
        return d < oneYearAgo ? appWarn : .secondary
    }

    private func row(rank: Int, _ bf: BigFile, maxSize: Int64) -> some View {
        let c = bf.node
        let inCollector = vm.isCollected(c)
        return HStack(spacing: 8) {
            Text("\(rank)")
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 26, alignment: .trailing)
            Image(systemName: inCollector ? "tray.full.fill" : bf.category.icon)
                .foregroundStyle(inCollector ? appAccent : bf.category.color)
                .frame(width: 18)
            VStack(alignment: .leading, spacing: 3) {
                Text(c.displayName).lineLimit(1).truncationMode(.middle)
                HStack(spacing: 6) {
                    Text(relativeDir(c))
                        .lineLimit(1)
                        .truncationMode(.head)
                        .foregroundStyle(.secondary)
                    if let m = bf.date ?? bf.mod {
                        Text("·").foregroundStyle(.secondary)
                        Text(relativeDate(m))
                            .lineLimit(1)
                            .foregroundStyle(ageColor(m))
                            .help(vm.bigBasis == .lastUsed
                                  ? tr("最近使用于 \(formatDate(m))", "Last used \(formatDate(m))")
                                  : tr("最后修改于 \(formatDate(m))", "Last modified \(formatDate(m))"))
                    }
                }
                .font(.caption2)
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(.quaternary)
                        Capsule().fill(bf.category.color)
                            .frame(width: g.size.width * CGFloat(Double(c.size) / Double(maxSize)))
                    }
                }
                .frame(height: 4)
            }
            Text(formatSize(c.size))
                .font(.callout.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(minWidth: 70, alignment: .trailing)
            Button { vm.collect(c) } label: { Image(systemName: "tray.and.arrow.down") }
                .buttonStyle(.borderless)
                .help(tr("加入收集器", "Add to Collector"))
            Button { vm.reveal(c) } label: { Image(systemName: "magnifyingglass") }
                .buttonStyle(.borderless).help(tr("在 Finder 中显示", "Reveal in Finder"))
            Button { vm.pendingTrash = c } label: { Image(systemName: "trash") }
                .buttonStyle(.borderless).help(tr("移到废纸篓", "Move to Trash"))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 5)
        .contentShape(Rectangle())
        .help(c.url.path)
        .contextMenu {
            Button(tr("加入收集器", "Add to Collector")) { vm.collect(c) }
            Button(tr("在 Finder 中显示", "Reveal in Finder")) { vm.reveal(c) }
            Button(tr("移到废纸篓…", "Move to Trash…"), role: .destructive) { vm.pendingTrash = c }
        }
    }
}
