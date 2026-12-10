import SwiftUI
import AppKit

// 大文件排行榜:当前文件夹整棵子树里最大的文件,可以按“多久没修改过”筛选。
// 直接使用内存里的扫描结果(≥2MB 的文件),所以切换标签是瞬间的。

enum BigSort: CaseIterable, Hashable {
    case size, oldest

    var title: String {
        switch self {
        case .size: return tr("按大小", "By size")
        case .oldest: return tr("最久未修改在前", "Oldest first")
        }
    }
}

struct BigFile: Identifiable {
    let node: Node
    let category: Category
    var id: ObjectIdentifier { node.id }
    var mod: Date? { node.mod }
}

/// 大文件排行榜的筛选条件。做成纯值 + 纯函数,不碰界面和磁盘,方便单元测试。
struct BigFileQuery {
    var category: Category? = nil
    /// 只保留这个时间之前修改的文件;没有修改时间的文件(旧数据)在筛选时排除
    var modifiedBefore: Date? = nil
    /// 名称 / 路径搜索:按空白分成多个词,每个词都要出现(不分大小写、不分音标)
    var text = ""
    /// 最小字节数,0 = 不限
    var minSize: Int64 = 0
    var sort: BigSort = .size
    var limit = 100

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

    /// 在 `root` 的整棵子树里找出符合条件的文件,排好序并截到 limit 个。
    /// 只会看到扫描结果里有的节点(≥2MB 的文件;更小的被合并成“小文件”,不在其中)。
    func run(in root: Node) -> [BigFile] {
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
                    if let modifiedBefore {
                        guard let m = c.mod, m < modifiedBefore else { continue }
                    }
                    if !Self.matches(terms: terms, relativePath: relPath, name: c.name) { continue }
                    out.append(BigFile(node: c, category: cat))
                }
            }
        }
        walk(root, inApp: root.isInsideApp, relPath: "")

        switch sort {
        case .size:
            out.sort { $0.node.size > $1.node.size }
        case .oldest:
            out.sort {
                let a = $0.mod ?? .distantFuture
                let b = $1.mod ?? .distantFuture
                return a == b ? $0.node.size > $1.node.size : a < b
            }
        }
        return Array(out.prefix(limit))
    }
}

extension ViewModel {
    func refreshBigFiles() {
        guard viewMode == .big, let cur = current else {
            bigFiles = []
            return
        }
        let cutoff: Date? = bigMinAgeMonths > 0
            ? Calendar.current.date(byAdding: .month, value: -bigMinAgeMonths, to: Date())
            : nil
        let q = BigFileQuery(category: bigFilter, modifiedBefore: cutoff, text: bigQuery,
                             minSize: Int64(bigMinSizeMB) * 1_000_000, sort: bigSort, limit: bigLimit)
        bigFiles = q.run(in: cur)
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
                Text(tr("只统计 2MB 以上的文件;路径相对于当前文件夹;时间是文件的最后修改时间。",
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
                    Text(tr("不限修改时间", "Any modified date")).tag(0)
                    Text(tr("超过 3 个月没修改", "Not modified in 3+ months")).tag(3)
                    Text(tr("超过 6 个月没修改", "Not modified in 6+ months")).tag(6)
                    Text(tr("超过 1 年没修改", "Not modified in 1+ year")).tag(12)
                    Text(tr("超过 2 年没修改", "Not modified in 2+ years")).tag(24)
                }
                .pickerStyle(.menu)
                .labelsHidden()
                .fixedSize()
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
                    if let m = bf.mod {
                        Text("·").foregroundStyle(.secondary)
                        Text(relativeDate(m))
                            .lineLimit(1)
                            .foregroundStyle(ageColor(m))
                            .help(tr("最后修改于 \(formatDate(m))", "Last modified \(formatDate(m))"))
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
