import Foundation

// 扫描结果的持久化:保存到 ~/Library/Application Support/DiskLens/,下次启动直接载入。

/// 可序列化的节点(用短键名减小文件体积)。URL 不保存,载入时由根路径 + 名称重建。
struct NodeDTO: Codable {
    var n: String          // 名称
    var d: Bool            // 是否目录
    var s: Int64           // 大小
    var c: [Int64]?        // 目录:按类型汇总
    var a: Bool?           // 是否“小文件”合并节点
    var k: [NodeDTO]?      // 子节点
    var m: Double?         // 文件的最后修改时间(自 1970 年起的秒数)
    var x: [String: ExtTotal]?   // 仅根节点:按扩展名的精确总表
}

struct ScanSnapshot: Codable {
    var version = 3        // 2:加入文件修改时间;3:加入按扩展名的精确总表。版本 2 的缓存仍可读取,只是没有精确总表
    var path: String       // 被扫描的根目录
    var date: Date
    var root: NodeDTO
    /// 扫描时因权限不足没读到的目录数和几个样例路径(旧缓存没有这两项)。
    /// 这些目录按 0 字节计,所以从缓存载入时也要提醒“总大小偏小”
    var unreadable: Int? = nil
    var unreadableSamples: [String]? = nil
}

final class CacheWriteGate: @unchecked Sendable {
    private let lock = NSLock()
    private var generations: [String: Int] = [:]
    /// 清除全部缓存时抬高的全局下限:其它目录尚未落盘的写入也必须作废
    private var clearedBefore = 0

    func advance(path: String, generation: Int) {
        lock.lock(); defer { lock.unlock() }
        generations[path] = max(generations[path] ?? generation, generation)
    }

    func invalidateAll(before generation: Int) {
        lock.lock(); defer { lock.unlock() }
        clearedBefore = max(clearedBefore, generation)
    }

    func accepts(path: String, generation: Int) -> Bool {
        lock.lock(); defer { lock.unlock() }
        return generation >= clearedBefore && generation >= (generations[path] ?? generation)
    }
}

enum ScanStore {
    private static let writeLock = NSLock()
    private static let writeGate = CacheWriteGate()

    static func noteGeneration(_ generation: Int, for path: String) {
        writeGate.advance(path: path, generation: generation)
    }

    /// 清除缓存:作废所有路径上还没落盘、且序号早于这次清除的写入
    static func invalidatePendingWrites(before generation: Int) {
        writeGate.invalidateAll(before: generation)
    }

    static var directory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("DiskLens", isDirectory: true)
    }

    /// 路径的 FNV-1a 哈希,用来给缓存文件命名
    private static func hashString(_ path: String) -> String {
        var h: UInt64 = 14695981039346656037
        for b in path.utf8 { h ^= UInt64(b); h = h &* 1099511628211 }
        return String(h, radix: 16)
    }

    /// 每个被扫描的目录一个“最新结果”缓存文件,文件名由路径的哈希决定
    static func fileURL(for path: String) -> URL {
        directory.appendingPathComponent("scan-\(hashString(path)).json")
    }

    // MARK: 历史快照(用于“对比扫描”)

    /// 每次完整扫描都会另存一份历史快照,每个目录保留最近 maxHistory 份
    static let maxHistory = 8

    static var historyDirectory: URL {
        directory.appendingPathComponent("history", isDirectory: true)
    }

    struct HistoryEntry: Identifiable {
        let url: URL
        let date: Date
        let size: Int64?     // 当时的总大小(写在文件名里,旧版本保存的快照没有)
        var id: URL { url }
    }

    /// 文件名:hist-<路径哈希>-<扫描时间戳>-<总大小>-<唯一标记>.json
    static func historyFile(_ path: String, date: Date, size: Int64) -> URL {
        // Keep sub-second scans distinct, and include a nonce in case dates round to the same instant.
        historyDirectory.appendingPathComponent(
            "hist-\(hashString(path))-\(date.timeIntervalSince1970)-\(size)-\(UUID().uuidString).json")
    }

    /// 某个目录的历史快照,最新的在前
    static func history(for path: String) -> [HistoryEntry] {
        let prefix = "hist-\(hashString(path))-"
        let files = (try? FileManager.default.contentsOfDirectory(
            at: historyDirectory, includingPropertiesForKeys: nil)) ?? []
        return files.compactMap { u -> HistoryEntry? in
            let name = u.deletingPathExtension().lastPathComponent
            guard name.hasPrefix(prefix) else { return nil }
            let rest = name.dropFirst(prefix.count).split(separator: "-")
            guard let first = rest.first, let t = TimeInterval(first) else { return nil }
            let size: Int64? = rest.count > 1 ? Int64(rest[1]) : nil
            return HistoryEntry(url: u, date: Date(timeIntervalSince1970: t), size: size)
        }
        .sorted { $0.date > $1.date }
    }

    /// 读出一份快照的日期和总大小(要解码整个文件,只在没有记录大小的旧快照上才用)
    private static func snapshotSummary(at url: URL) -> (date: Date, size: Int64)? {
        guard let snap = decode(at: url), snap.version >= 2 else { return nil }
        return (snap.date, snap.root.s)
    }

    // MARK: 压缩
    //
    // 快照是整棵扫描树的 JSON,整盘扫描时一份就有几十 MB,每个文件夹还要另存最多 maxHistory 份历史。
    // 一个帮人清理磁盘的工具不该自己占掉几百 MB,所以写盘前用系统自带的 LZFSE 压缩(JSON 通常能缩到几分之一)。
    // 文件名不变;读取时两种都认:以 `{` 开头的是旧版本写的未压缩 JSON,其余按 LZFSE 解压。

    /// 快照 → 要写进文件的数据(压缩失败就存原始 JSON)
    static func pack(_ snap: ScanSnapshot) throws -> Data {
        let json = try JSONEncoder().encode(snap)
        if let compressed = try? (json as NSData).compressed(using: .lzfse) { return compressed as Data }
        return json
    }

    /// 文件里的数据 → JSON(认不出来返回 nil)
    static func unpack(_ data: Data) -> Data? {
        if data.first == UInt8(ascii: "{") { return data }
        return try? (data as NSData).decompressed(using: .lzfse) as Data
    }

    /// 解码一份快照。文件用内存映射读取(不在堆里再复制一份),并且函数返回时原始数据就已释放,
    /// 不会和随后构建的节点树同时占着内存。
    private static func decode(at url: URL) -> ScanSnapshot? {
        guard let raw = try? Data(contentsOf: url, options: .mappedIfSafe),
              let json = unpack(raw) else { return nil }
        return try? JSONDecoder().decode(ScanSnapshot.self, from: json)
    }

    /// 新扫描完成、写入之前:上一次扫描的日期和总大小,用来提示“比上次多了多少”
    static func previousSummary(for path: String, before date: Date) -> (date: Date, size: Int64)? {
        if let e = history(for: path).first(where: { $0.date < date.addingTimeInterval(-1) }) {
            if let s = e.size { return (e.date, s) }
            return snapshotSummary(at: e.url)
        }
        // 还没有历史:用现有的“最新结果”
        guard let s = snapshotSummary(at: fileURL(for: path)), s.date < date.addingTimeInterval(-1) else { return nil }
        return s
    }

    /// 读取某个历史快照
    static func loadSnapshot(at url: URL) -> (root: Node, date: Date)? {
        guard let snap = decode(at: url),
              snap.version == 2 || snap.version == 3,
              snap.root.c?.count == Category.count else { return nil }
        return (node(from: snap.root, url: URL(fileURLWithPath: snap.path), parent: nil), snap.date)
    }

    // MARK: 节点 <-> DTO

    static func dto(_ n: Node) -> NodeDTO {
        NodeDTO(n: n.name,
                d: n.isDir,
                s: n.size,
                c: n.isDir && !n.cats.isEmpty ? n.cats : nil,
                a: n.isAggregate ? true : nil,
                k: n.children.isEmpty ? nil : n.children.map { dto($0) },
                m: n.mod?.timeIntervalSince1970,
                x: n.extTotals)
    }

    static func node(from dto: NodeDTO, url: URL, parent: Node?) -> Node {
        let n = Node(url: url, name: dto.n, isDir: dto.d, size: dto.s)
        n.isAggregate = dto.a == true
        n.cats = dto.c ?? []
        n.mod = dto.m.map { Date(timeIntervalSince1970: $0) }
        n.extTotals = dto.x
        n.parent = parent
        n.children.reserveCapacity(dto.k?.count ?? 0)
        for k in dto.k ?? [] {
            n.children.append(child(from: k, parent: n))
        }
        return n
    }

    /// 非根节点不单独保存 URL(见 Node.url),省内存
    private static func child(from dto: NodeDTO, parent: Node) -> Node {
        let n = Node(name: dto.n, isDir: dto.d, size: dto.s)
        n.isAggregate = dto.a == true
        n.cats = dto.c ?? []
        n.mod = dto.m.map { Date(timeIntervalSince1970: $0) }
        n.parent = parent
        n.children.reserveCapacity(dto.k?.count ?? 0)
        for k in dto.k ?? [] {
            n.children.append(child(from: k, parent: n))
        }
        return n
    }

    // MARK: 读写

    /// 只更新“最新结果”(清理文件之后用;不产生新的历史快照)
    static func writeLatest(_ snap: ScanSnapshot, generation: Int) throws {
        writeLock.lock(); defer { writeLock.unlock() }
        guard writeGate.accepts(path: snap.path, generation: generation) else { return }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let data = try pack(snap)
        try data.write(to: fileURL(for: snap.path), options: .atomic)
    }

    /// 一次完整扫描结束后:更新“最新结果”,并另存一份历史快照
    static func write(_ snap: ScanSnapshot, generation: Int) throws {
        writeLock.lock(); defer { writeLock.unlock() }
        guard writeGate.accepts(path: snap.path, generation: generation) else { return }
        let fm = FileManager.default
        try fm.createDirectory(at: historyDirectory, withIntermediateDirectories: true)

        // 第一次保存历史前,把已有的“最新结果”也并入历史,这样马上就能和它对比
        let latest = fileURL(for: snap.path)
        if history(for: snap.path).isEmpty,
           let oldData = try? Data(contentsOf: latest, options: .mappedIfSafe),
           let oldJSON = unpack(oldData),
           let old = try? JSONDecoder().decode(ScanSnapshot.self, from: oldJSON),
           old.path == snap.path, old.version >= 2 {
            // 原样拷过去:旧文件是压缩过的还是没压缩的,读取时都认
            try? oldData.write(to: historyFile(snap.path, date: old.date, size: old.root.s), options: .atomic)
        }

        let data = try pack(snap)
        try data.write(to: latest, options: .atomic)
        try data.write(to: historyFile(snap.path, date: snap.date, size: snap.root.s), options: .atomic)

        for e in history(for: snap.path).dropFirst(maxHistory) {
            try? fm.removeItem(at: e.url)
        }
    }

    static func load(path: String) -> (root: Node, date: Date, unreadable: Int, samples: [String])? {
        guard let snap = decode(at: fileURL(for: path)),
              snap.version == 2 || snap.version == 3,
              snap.path == path,
              // 文件类型数量变了(比如新版本增加了分类),旧缓存作废
              snap.root.c?.count == Category.count else { return nil }
        let root = node(from: snap.root, url: URL(fileURLWithPath: path), parent: nil)
        return (root, snap.date, snap.unreadable ?? 0, snap.unreadableSamples ?? [])
    }

    /// 目录里哪些文件算“扫描缓存”:每个目录的最新结果 `scan-*.json`。
    /// 同一目录里还放着磁盘用量趋势(`usage-history.json`):它不是缓存,清缓存时不能连它一起删,
    /// 也不该算进“清除缓存 (xx MB)”里。
    static func isCacheFile(_ name: String) -> Bool {
        name.hasPrefix("scan-") && name.hasSuffix(".json")
    }

    /// 已保存的扫描结果(最新结果 + 历史快照)占用的磁盘空间
    static func totalSize() -> Int64 { totalSize(in: directory) }

    static func totalSize(in dir: URL) -> Int64 {
        let fm = FileManager.default
        let history = dir.appendingPathComponent("history", isDirectory: true)
        var files = ((try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.fileSizeKey])) ?? [])
            .filter { isCacheFile($0.lastPathComponent) }
        files += (try? fm.contentsOfDirectory(at: history, includingPropertiesForKeys: [.fileSizeKey])) ?? []
        return files.reduce(0) { sum, u in
            sum + Int64((try? u.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        }
    }

    static func clearAll() {
        // 和写入共用同一把锁:清除和写盘并发时不会删到一半被重新写出文件(或反过来把正在写的文件删掉)
        writeLock.lock(); defer { writeLock.unlock() }
        clear(in: directory)
    }

    /// 只删扫描缓存和历史快照,不动目录里的其它文件(磁盘用量趋势)。
    /// 以前直接删掉整个 DiskLens 目录,点一下「清除缓存」就把几个月的趋势记录也清空了。
    static func clear(in dir: URL) {
        let fm = FileManager.default
        for u in (try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
        where isCacheFile(u.lastPathComponent) {
            try? fm.removeItem(at: u)
        }
        try? fm.removeItem(at: dir.appendingPathComponent("history", isDirectory: true))
    }
}
