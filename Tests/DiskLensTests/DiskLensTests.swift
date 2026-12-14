import XCTest
@testable import DiskLens

// 纯逻辑的单元测试:不读真实磁盘,不碰界面。运行:swift test
// 注意:这里 `Category` 要写成 `DiskLens.Category`,否则会和 ObjectiveC 运行时里的同名类型冲突。
// (需要完整的 Xcode;只有命令行工具时没有 XCTest。打包脚本不会编译测试。)

final class DiskLensTests: XCTestCase {
    private let mb: Int64 = 1_048_576

    // MARK: 搭一棵假的扫描树

    private func file(_ name: String, _ megabytes: Int64) -> Node {
        Node(name: name, isDir: false, size: megabytes * mb)
    }

    /// 目录节点:大小 = 子节点之和,子节点按大小从大到小(和扫描器一致)
    private func dir(_ name: String, _ kids: [Node], rootPath: String? = nil) -> Node {
        let n: Node
        if let rootPath {
            n = Node(url: URL(fileURLWithPath: rootPath), name: name, isDir: true)
        } else {
            n = Node(name: name, isDir: true)
        }
        n.children = kids.sorted { $0.size > $1.size }
        for k in kids { k.parent = n }
        n.size = kids.reduce(Int64(0)) { $0 + $1.size }
        n.cats = [Int64](repeating: 0, count: DiskLens.Category.count)
        return n
    }

    // MARK: 节点路径

    func testNodeURLIsBuiltFromParentChain() {
        let movie = file("b.MP4", 10)
        let root = dir("root", [dir("a", [movie])], rootPath: "/tmp/dl-test")
        XCTAssertEqual(movie.url.path, "/tmp/dl-test/a/b.MP4")
        XCTAssertEqual(movie.ext, "mp4")
        XCTAssertFalse(movie.isOrphan)
        XCTAssertFalse(root.isOrphan)
    }

    /// 上级已经释放的节点不能解析成“当前目录下的同名文件”
    func testOrphanNodeResolvesToImpossiblePath() {
        let orphan = Node(name: "Documents", isDir: true)
        XCTAssertTrue(orphan.isOrphan)
        XCTAssertTrue(orphan.url.path.hasPrefix("/dev/null/"))
    }

    func testUrlIsInside() {
        let a = URL(fileURLWithPath: "/a")
        XCTAssertTrue(urlIsInside(URL(fileURLWithPath: "/a/b/c"), of: a))
        XCTAssertTrue(urlIsInside(a, of: a))
        XCTAssertFalse(urlIsInside(URL(fileURLWithPath: "/ab"), of: a))
        XCTAssertFalse(urlIsInside(a, of: URL(fileURLWithPath: "/a/b")))
    }

    // MARK: 分类

    func testCategoryOfExtension() {
        XCTAssertEqual(DiskLens.Category.of(ext: "mp4", inApp: false), .video)
        XCTAssertEqual(DiskLens.Category.of(ext: "mp4", inApp: true), .app)
        XCTAssertEqual(DiskLens.Category.of(ext: "no-such-ext", inApp: false), .other)
    }

    // MARK: 布局

    func testSquarifyKeepsCountAreaAndBounds() {
        let sizes: [Double] = [6, 6, 4, 3, 2, 2, 1]
        let rect = CGRect(x: 0, y: 0, width: 600, height: 400)
        let rects = TreemapLayout.squarify(sizes, in: rect)
        XCTAssertEqual(rects.count, sizes.count)

        let total = sizes.reduce(0, +)
        let area = Double(rect.width * rect.height)
        for (i, r) in rects.enumerated() {
            // 每块的面积和它的大小成正比
            XCTAssertEqual(Double(r.width * r.height), area * sizes[i] / total, accuracy: 1.0)
            XCTAssertGreaterThanOrEqual(r.minX, rect.minX - 0.01)
            XCTAssertGreaterThanOrEqual(r.minY, rect.minY - 0.01)
            XCTAssertLessThanOrEqual(r.maxX, rect.maxX + 0.01)
            XCTAssertLessThanOrEqual(r.maxY, rect.maxY + 0.01)
        }
    }

    func testSquarifyHandlesEmptyInput() {
        XCTAssertTrue(TreemapLayout.squarify([], in: CGRect(x: 0, y: 0, width: 100, height: 100)).isEmpty)
    }

    func testSunburstFirstRingCoversFullCircle() {
        let root = dir("root", [file("a.bin", 50), file("b.bin", 30), file("c.bin", 20)], rootPath: "/tmp/dl-test")
        let ring1 = SunburstLayout.segments(for: root).filter { $0.level == 1 }
        XCTAssertEqual(ring1.count, 3)
        XCTAssertEqual(ring1.reduce(0.0) { $0 + ($1.a1 - $1.a0) }, 2 * Double.pi, accuracy: 1e-9)
    }

    // MARK: 对比扫描

    func testDiffFindsGrownAndNewFiles() {
        let old = dir("root", [dir("a", [file("f1.bin", 10)])], rootPath: "/tmp/dl-test")
        let new = dir("root", [dir("a", [file("f1.bin", 30), file("f2.bin", 5)])], rootPath: "/tmp/dl-test")
        let r = DiffEngine.compute(old: old, oldDate: Date(timeIntervalSince1970: 0), new: new, newDate: Date())

        XCTAssertEqual(r.delta, 25 * mb)
        XCTAssertEqual(r.files.count, 2)
        let grown = r.files.first { $0.name == "f1.bin" }
        XCTAssertEqual(grown?.delta, 20 * mb)
        XCTAssertEqual(grown?.kind, .grown)
        XCTAssertEqual(r.files.first { $0.name == "f2.bin" }?.kind, .added)
        // 层级:根下面只有文件夹 a,变化量是两者之和
        XCTAssertEqual(r.tree.count, 1)
        XCTAssertEqual(r.tree.first?.name, "a")
        XCTAssertEqual(r.tree.first?.delta, 25 * mb)
    }

    func testDiffIgnoresChangesUnderOneMegabyte() {
        let old = dir("root", [file("f.bin", 10)], rootPath: "/tmp/dl-test")
        let same = dir("root", [file("f.bin", 10)], rootPath: "/tmp/dl-test")
        let r = DiffEngine.compute(old: old, oldDate: Date(), new: same, newDate: Date())
        XCTAssertTrue(r.files.isEmpty)
        XCTAssertTrue(r.tree.isEmpty)
        XCTAssertEqual(r.delta, 0)
    }

    func testDiffShowsOtherWhenOnlySmallItemsChange() {
        let oldSmall = Node(name: "小文件 / Small items", isDir: false, size: 3 * mb)
        oldSmall.isAggregate = true
        let newSmall = Node(name: "小文件 / Small items", isDir: false, size: 5 * mb)
        newSmall.isAggregate = true
        let old = dir("root", [dir("folder", [oldSmall], rootPath: "/tmp/dl-test/folder")], rootPath: "/tmp/dl-test")
        let new = dir("root", [dir("folder", [newSmall], rootPath: "/tmp/dl-test/folder")], rootPath: "/tmp/dl-test")

        let result = DiffEngine.compute(old: old, oldDate: Date(timeIntervalSince1970: 1),
                                        new: new, newDate: Date(timeIntervalSince1970: 2))
        XCTAssertEqual(result.tree.count, 1)
        guard let folder = result.tree.first else { return XCTFail("Expected the changed folder") }
        XCTAssertEqual(folder.children.first?.isOther, true)
        XCTAssertEqual(folder.children.first?.delta, 2 * mb)
    }

    /// “其他(小文件)”一行只算小文件本身:没变化的大文件夹不能被算进它的前后大小
    func testDiffOtherRowExcludesUnchangedSiblings() {
        func small(_ megabytes: Int64) -> Node {
            let n = Node(name: "小文件 / Small items", isDir: false, size: megabytes * mb)
            n.isAggregate = true
            return n
        }
        let old = dir("root", [dir("folder", [dir("big", [file("v.mov", 500)]), small(3)])], rootPath: "/tmp/dl-test")
        let new = dir("root", [dir("folder", [dir("big", [file("v.mov", 500)]), small(5)])], rootPath: "/tmp/dl-test")
        let r = DiffEngine.compute(old: old, oldDate: Date(timeIntervalSince1970: 1),
                                   new: new, newDate: Date(timeIntervalSince1970: 2))
        let other = r.tree.first?.children.first { $0.isOther }
        XCTAssertEqual(other?.old, 3 * mb)
        XCTAssertEqual(other?.new, 5 * mb)
        XCTAssertEqual(other?.delta, 2 * mb)
    }

    // MARK: 空间不足的阈值

    func testLowSpaceRules() {
        let gb: Int64 = 1_000_000_000
        // 共 500 GB,可用 40 GB(8%)
        let u = VolumeUsage(total: 500 * gb, used: 460 * gb, purgeable: 0, free: 40 * gb)
        XCTAssertFalse(LowSpaceRule.off.isLow(u))
        XCTAssertFalse(LowSpaceRule.gb20.isLow(u))
        XCTAssertTrue(LowSpaceRule.gb50.isLow(u))
        XCTAssertTrue(LowSpaceRule.pct10.isLow(u))
        // 可清除空间也算“可用”
        let withPurgeable = VolumeUsage(total: 500 * gb, used: 400 * gb, purgeable: 60 * gb, free: 40 * gb)
        XCTAssertFalse(LowSpaceRule.gb50.isLow(withPurgeable))
    }

    /// 菜单栏短格式:小于 1 GB 不能显示成 "0 GB",要用 MB / KB
    func testCompactSizeFormat() {
        XCTAssertEqual(compactSize(1_200_000_000_000), "1.2 TB")
        XCTAssertEqual(compactSize(38_000_000_000), "38 GB")
        XCTAssertEqual(compactSize(400_000_000), "400 MB")     // 以前是 "0 GB"
        XCTAssertEqual(compactSize(999_600_000), "1 GB")       // 不能显示 "1000 MB"
        XCTAssertEqual(compactSize(500_000), "500 KB")
        XCTAssertEqual(compactSize(0), "0 KB")
        XCTAssertEqual(compactSize(999_600_000_000), "1.0 TB") // 不能显示 "1000 GB"
        XCTAssertEqual(compactSize(999_400_000_000), "999 GB")
        XCTAssertEqual(compactSize(-1), "0 KB")
        XCTAssertEqual(compactSize(-5_000_000_000), "0 KB")
    }

    /// 停止查重后,查找线程晚到的进度不能把「正在停止…」盖掉
    func testDupJobKeepsStoppingStatusAfterCancel() {
        let job = DupJob()
        job.set("Listing files… 200 candidates")
        job.cancel(status: "Stopping…")
        job.set("Quick compare 10/40")
        XCTAssertTrue(job.isCancelled)
        XCTAssertEqual(job.status, "Stopping…")
    }

    // MARK: 导出

    /// 以 = 开头的文件名不能被表格软件当成公式执行
    func testCSVNeutralisesFormulaLikeNames() {
        let root = dir("root", [file("=cmd.bin", 3), file("normal.bin", 4)], rootPath: "/tmp/dl-test")
        let csv = ReportBuilder.csv(root: root)
        XCTAssertTrue(csv.contains("\"'=cmd.bin\""))
        XCTAssertTrue(csv.contains("\"normal.bin\""))
    }

    func testCSVNeutralisesFormulaLikeNamesAfterWhitespace() {
        let root = dir("root", [file("  =HYPERLINK(x).bin", 3), file("\t@SUM(x).bin", 4)], rootPath: "/tmp/dl-test")
        let csv = ReportBuilder.csv(root: root)
        XCTAssertTrue(csv.contains("\"'  =HYPERLINK(x).bin\""))
        XCTAssertTrue(csv.contains("\"'\t@SUM(x).bin\""))
    }

    // MARK: 缓存

    func testSnapshotSurvivesCompressionRoundTrip() throws {
        let root = dir("root", [dir("a", [file("big.mov", 40), file("small.zip", 3)]), file("top.dmg", 7)],
                       rootPath: "/tmp/dl-test")
        let snap = ScanSnapshot(path: "/tmp/dl-test", date: Date(timeIntervalSince1970: 1_700_000_000),
                                root: ScanStore.dto(root), unreadable: 2, unreadableSamples: ["/private/x"])

        let packed = try ScanStore.pack(snap)
        XCTAssertNotEqual(packed.first, UInt8(ascii: "{"), "写盘的数据应该是压缩过的")

        let json = try XCTUnwrap(ScanStore.unpack(packed))
        let decoded = try JSONDecoder().decode(ScanSnapshot.self, from: json)
        XCTAssertEqual(decoded.path, "/tmp/dl-test")
        XCTAssertEqual(decoded.unreadable, 2)
        XCTAssertEqual(decoded.unreadableSamples ?? [], ["/private/x"])

        let rebuilt = ScanStore.node(from: decoded.root, url: URL(fileURLWithPath: decoded.path), parent: nil)
        XCTAssertEqual(rebuilt.size, root.size)
        XCTAssertEqual(rebuilt.children.map { $0.name }, ["a", "top.dmg"])
        let big = try XCTUnwrap(rebuilt.children.first?.children.first)
        XCTAssertEqual(big.url.path, "/tmp/dl-test/a/big.mov")
        XCTAssertEqual(big.size, 40 * mb)
    }

    /// 旧版本写的未压缩 JSON 仍然要能读
    func testUnpackAcceptsPlainJSON() throws {
        let root = dir("root", [file("f.bin", 5)], rootPath: "/tmp/dl-test")
        let snap = ScanSnapshot(path: "/tmp/dl-test", date: Date(), root: ScanStore.dto(root))
        let plain = try JSONEncoder().encode(snap)
        XCTAssertEqual(ScanStore.unpack(plain), plain)
    }

    func testHistoryFilesRemainUniqueForSameDateAndSize() {
        let date = Date(timeIntervalSince1970: 1_700_000_000.123)
        let first = ScanStore.historyFile("/tmp/dl-test", date: date, size: 10 * mb)
        let second = ScanStore.historyFile("/tmp/dl-test", date: date, size: 10 * mb)
        XCTAssertNotEqual(first, second)
    }

    func testCacheWriteGateRejectsOlderGeneration() {
        let gate = CacheWriteGate()
        gate.advance(path: "/tmp/dl-test", generation: 1)
        XCTAssertTrue(gate.accepts(path: "/tmp/dl-test", generation: 1))
        gate.advance(path: "/tmp/dl-test", generation: 2)
        XCTAssertFalse(gate.accepts(path: "/tmp/dl-test", generation: 1))
        XCTAssertTrue(gate.accepts(path: "/tmp/dl-test", generation: 2))
        XCTAssertTrue(gate.accepts(path: "/tmp/other", generation: 1))
    }

    // MARK: 重复文件范围与收集器

    func testDuplicateFinderSkipsExcludedRootFolders() {
        XCTAssertTrue(DupFinder.shouldSkipRoot(URL(fileURLWithPath: "/tmp/project/.git")))
        XCTAssertTrue(DupFinder.shouldSkipRoot(URL(fileURLWithPath: "/tmp/project/node_modules")))
        XCTAssertTrue(DupFinder.shouldSkipRoot(URL(fileURLWithPath: "/Applications/Test.app")))
        XCTAssertFalse(DupFinder.shouldSkipRoot(URL(fileURLWithPath: "/tmp/project")))
    }

    @MainActor func testResetDuplicateSearchCancelsOldJobAndClearsResults() {
        let vm = ViewModel()
        let job = DupJob()
        vm.dupJob = job
        vm.dupState = .running
        vm.dupStatus = "Searching"
        vm.dupStopped = true
        vm.dupScope = URL(fileURLWithPath: "/tmp/old")
        vm.dupGroups = [DupGroup(size: mb, files: [
            DupFile(url: URL(fileURLWithPath: "/tmp/a"), mod: nil),
            DupFile(url: URL(fileURLWithPath: "/tmp/b"), mod: nil)
        ])]

        vm.resetDuplicateSearch()

        XCTAssertTrue(job.isCancelled)
        XCTAssertNil(vm.dupJob)
        XCTAssertEqual(vm.dupState, .idle)
        XCTAssertTrue(vm.dupGroups.isEmpty)
        XCTAssertTrue(vm.dupStatus.isEmpty)
        XCTAssertFalse(vm.dupStopped)
        XCTAssertNil(vm.dupScope)
    }

    private func standalone(_ path: String, isDir: Bool = false) -> Node {
        Node(url: URL(fileURLWithPath: path), isDir: isDir, size: mb)
    }

    /// 批量收集:已收集的上级目录覆盖下级;新收集上级目录时合并掉已收集的子项;同批里的上下级也只留上级
    @MainActor func testBatchCollectMergesNestedItems() {
        let vm = ViewModel()
        vm.collect(contentsOf: [standalone("/t/a/x.bin"), standalone("/t/a/y.bin"), standalone("/t/b/z.bin")])
        XCTAssertEqual(vm.collected.count, 3)

        // 收集上级目录 /t/a:/t/a 下已收集的两个文件被合并掉
        vm.collect(contentsOf: [standalone("/t/a", isDir: true)])
        XCTAssertEqual(Set(vm.collected.map { $0.url.path }), ["/t/a", "/t/b/z.bin"])

        // 已被 /t/a 覆盖的不再重复加入;同批里 /t/c 覆盖 /t/c/q.bin(顺序无关)
        vm.collect(contentsOf: [standalone("/t/a/new.bin"), standalone("/t/c/q.bin"), standalone("/t/c", isDir: true)])
        XCTAssertEqual(Set(vm.collected.map { $0.url.path }), ["/t/a", "/t/b/z.bin", "/t/c"])
    }

    @MainActor func testIsCollectedWalksUpTheAncestors() {
        let vm = ViewModel()
        vm.collect(contentsOf: [standalone("/t/a", isDir: true)])
        XCTAssertTrue(vm.isCollected(standalone("/t/a/deep/f.bin")))
        XCTAssertTrue(vm.isCollected(standalone("/t/a", isDir: true)))
        XCTAssertFalse(vm.isCollected(standalone("/t/ab/f.bin")), "同前缀的兄弟目录不算")
        XCTAssertFalse(vm.isCollected(standalone("/t/b/f.bin")))
        XCTAssertTrue(vm.isCoveredByCollectedFolder(URL(fileURLWithPath: "/t/a/f.bin")))
        XCTAssertFalse(vm.isCoveredByCollectedFolder(URL(fileURLWithPath: "/t/a")), "自己不算上级")
    }

    /// 移到废纸篓之后,收集器里落在被移走路径下的项目要一起移除(批量移除用的就是这套规则),
    /// 名字只是前缀相同的兄弟项目必须保留
    @MainActor func testCollectorRemovalFollowsPathComponents() {
        let vm = ViewModel()
        vm.collect(contentsOf: [standalone("/t/a/x.bin"), standalone("/t/ab/y.bin"), standalone("/t/a2", isDir: true)])
        XCTAssertEqual(vm.collected.count, 3)
        let trashed: Set<String> = ["/t/a"]
        vm.collected.removeAll { vm.pathIsCovered($0.url.path, by: trashed) }
        XCTAssertEqual(Set(vm.collected.map { $0.url.path }), ["/t/ab/y.bin", "/t/a2"])
    }

    /// 重新统计占用大户后,收集器里那一项的大小跟着更新;清空了(不在结果里)的按 0 算
    @MainActor func testCollectedHogFollowsRemeasuredSize() {
        let vm = ViewModel()
        guard let def = HogCatalog.all.first(where: { $0.id == "caches" }) else { return XCTFail("missing hog") }
        let url = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(def.path)
        let item = HogItem(def: def, url: url, size: 100 * mb)
        vm.collect(vm.node(for: item))
        XCTAssertEqual(vm.collectedSize, 100 * mb)

        vm.syncCollectedHogSizes([HogItem(def: def, url: url, size: 40 * mb)])
        XCTAssertEqual(vm.collectedSize, 40 * mb)

        vm.syncCollectedHogSizes([])
        XCTAssertEqual(vm.collectedSize, 0)
    }

    /// 每组始终留一份:保留的那份先从收集器里拿出来,其余批量收集
    @MainActor func testKeepOnlyAlwaysLeavesOneCopy() {
        let vm = ViewModel()
        let files = ["/t/1/f.bin", "/t/2/f.bin", "/t/3/f.bin"].map { DupFile(url: URL(fileURLWithPath: $0), mod: nil) }
        let g = DupGroup(size: mb, files: files)
        vm.collect(contentsOf: [standalone("/t/1/f.bin")])        // 之前单独收集过要保留的这份
        vm.keepOnly(files[0], in: g)
        XCTAssertEqual(Set(vm.collected.map { $0.url.path }), ["/t/2/f.bin", "/t/3/f.bin"])

        // 要保留的那份已被上级目录收集:什么都不改
        let vm2 = ViewModel()
        vm2.collect(contentsOf: [standalone("/t/1", isDir: true)])
        vm2.keepOnly(files[0], in: g)
        XCTAssertEqual(vm2.collected.map { $0.url.path }, ["/t/1"])
    }

    // MARK: 移进废纸篓的安全校验

    /// “小文件”聚合节点的 URL 就是它所在的文件夹:绝不能单独删,否则整个父目录都会被移走
    @MainActor func testAggregateNodeIsRefusedForTrash() {
        let vm = ViewModel()
        let agg = Node(name: "小文件 / Small items", isDir: false, size: 3 * mb)
        agg.isAggregate = true
        let root = dir("root", [file("big.mov", 40), agg], rootPath: "/tmp/dl-test")
        vm.root = root
        XCTAssertTrue(vm.isInCurrentTree(agg), "聚合节点确实在树里,但仍必须拒绝")
        XCTAssertNotNil(vm.trashRefusalReason(for: agg))
    }

    /// 被摘除的节点(即使 parent 链还在)不能再删:原路径上重建的同名文件和它无关
    @MainActor func testDetachedNodeIsRefusedForTrash() {
        let vm = ViewModel()
        let child = file("f.bin", 10)
        let root = dir("root", [dir("a", [child])], rootPath: "/tmp/dl-test")
        vm.root = root
        XCTAssertNil(vm.trashRefusalReason(for: child))

        // 模拟 detach() 的两步:从上级 children 里摘除并标记(真实 detach 是 private)
        child.isDetached = true
        child.parent?.children.removeAll { $0 === child }
        XCTAssertFalse(vm.isInCurrentTree(child))
        XCTAssertNotNil(vm.trashRefusalReason(for: child))
    }

    /// 被摘除节点的子孙也不能删:祖先链会经过一个已不在树里的节点
    @MainActor func testDescendantOfDetachedNodeIsRefusedForTrash() {
        let vm = ViewModel()
        let grandchild = file("g.bin", 5)
        let child = dir("a", [grandchild])
        let root = dir("root", [child], rootPath: "/tmp/dl-test")
        vm.root = root
        child.isDetached = true
        child.parent?.children.removeAll { $0 === child }
        XCTAssertFalse(vm.isInCurrentTree(grandchild))
        XCTAssertNotNil(vm.trashRefusalReason(for: grandchild))
    }

    /// 旧扫描树的节点不能删:parent 链指着旧根,到不了当前的根
    @MainActor func testStaleNodeFromOldScanIsRefusedForTrash() {
        let vm = ViewModel()
        let oldFile = file("f.bin", 10)
        let oldRoot = dir("root", [oldFile], rootPath: "/tmp/dl-test")
        let newRoot = dir("root", [file("g.bin", 5)], rootPath: "/tmp/dl-test")
        XCTAssertNotIdentical(oldRoot, newRoot)
        vm.root = newRoot
        XCTAssertFalse(vm.isInCurrentTree(oldFile))
        XCTAssertNotNil(vm.trashRefusalReason(for: oldFile))
    }

    // MARK: 大文件搜索 / 占用大户目录

    @MainActor private func searchTree() -> Node {
        let movie = file("Holiday Movie.MP4", 500)
        let note = file("notes.txt", 5)
        let pkg = file("react.js", 20)
        let nm = dir("node_modules", [pkg])
        let proj = dir("proj", [nm, file("café.dmg", 80)])
        return dir("root", [movie, note, proj], rootPath: "/tmp/dl-search")
    }

    @MainActor func testBigFileQueryMatchesNameCaseInsensitively() {
        let root = searchTree()
        let r = BigFileQuery(text: "holiday mp4").run(in: root)
        XCTAssertEqual(r.map { $0.node.name }, ["Holiday Movie.MP4"])
    }

    @MainActor func testBigFileQueryMatchesFolderNamesInPath() {
        let r = BigFileQuery(text: "node_modules").run(in: searchTree())
        XCTAssertEqual(r.map { $0.node.name }, ["react.js"], "按上级文件夹名也能搜到里面的文件")
    }

    @MainActor func testBigFileQueryIgnoresDiacriticsAndRequiresAllTerms() {
        let root = searchTree()
        XCTAssertEqual(BigFileQuery(text: "CAFE").run(in: root).map { $0.node.name }, ["café.dmg"])
        XCTAssertTrue(BigFileQuery(text: "cafe movie").run(in: root).isEmpty, "每个词都要匹配")
    }

    @MainActor func testBigFileQueryMinSizeAndLimitAndOrder() {
        let root = searchTree()
        let big = BigFileQuery(minSize: 50 * mb).run(in: root)
        XCTAssertEqual(big.map { $0.node.name }, ["Holiday Movie.MP4", "café.dmg"], "按大小从大到小")
        XCTAssertEqual(BigFileQuery(limit: 1).run(in: root).count, 1)
    }

    @MainActor func testBigFileQueryEmptyTextMatchesEverything() {
        XCTAssertEqual(BigFileQuery(text: "   ").run(in: searchTree()).count, 4)
    }

    func testHogCatalogEntriesAreWellFormed() {
        var ids = Set<String>()
        for d in HogCatalog.all {
            XCTAssertTrue(ids.insert(d.id).inserted, "重复的 id: \(d.id)")
            XCTAssertFalse(d.path.hasPrefix("/"), "路径必须相对个人文件夹: \(d.id)")
            XCTAssertFalse(d.path.contains(".."), "路径不能含 ..: \(d.id)")
            XCTAssertFalse(d.path.isEmpty)
            XCTAssertFalse(d.zh.isEmpty || d.en.isEmpty || d.descZh.isEmpty || d.descEn.isEmpty, d.id)
            // 聊天记录 / 邮件等不能直接删文件夹的,必须是不可收集的
            if ["wechat", "qq", "mail", "icloud-drive", "ollama"].contains(d.id) {
                XCTAssertFalse(d.collectable, "\(d.id) 不能直接放进收集器")
            }
        }
    }

    // MARK: 应用残留

    private let home = URL(fileURLWithPath: "/Users/test", isDirectory: true)
    private func lib(_ rel: String) -> String { "/Users/test/Library/" + rel }

    func testLeftoversMatchBundleIdExactly() {
        let present: Set<String> = [
            lib("Application Support/com.foo.bar"), lib("Caches/com.foo.bar"),
            lib("Preferences/com.foo.bar.plist"), lib("Containers/com.foo.bar"),
            lib("Saved Application State/com.foo.bar.savedState"),
            // 名字相近但不是同一个 bundle id:绝不能匹配
            lib("Application Support/com.foo.bar2"), lib("Preferences/com.foo.bar.helper.plist"),
            lib("Caches/com.foo")
        ]
        let found = AppLeftovers.find(bundleID: "com.foo.bar", names: [], home: home,
                                      groupContainers: [], launchAgents: [],
                                      exists: { present.contains($0.path) })
        XCTAssertEqual(Set(found.map { $0.url.path }), [
            lib("Application Support/com.foo.bar"), lib("Caches/com.foo.bar"),
            lib("Preferences/com.foo.bar.plist"), lib("Containers/com.foo.bar"),
            lib("Saved Application State/com.foo.bar.savedState")])
        XCTAssertTrue(found.allSatisfy { !$0.byName })
    }

    func testLeftoversNeverSearchedForAppleAppsOrBadBundleIds() {
        let everything: (URL) -> Bool = { _ in true }
        for id in ["com.apple.Safari", "", "nodots", "a/b.c"] {
            XCTAssertTrue(AppLeftovers.find(bundleID: id, names: ["Safari"], home: home,
                                            groupContainers: ["group.\(id)"], launchAgents: [],
                                            exists: everything).isEmpty, "不该查找: \(id)")
        }
    }

    func testNameMatchesAreFlaggedAndGenericNamesSkipped() {
        let present: Set<String> = [lib("Application Support/Code"), lib("Application Support/Google"),
                                    lib("Logs/Code")]
        let found = AppLeftovers.find(bundleID: "com.microsoft.VSCode", names: ["Code", "Google", "ab"],
                                      home: home, groupContainers: [], launchAgents: [],
                                      exists: { present.contains($0.path) })
        XCTAssertEqual(Set(found.map { $0.url.path }), [lib("Application Support/Code"), lib("Logs/Code")])
        XCTAssertTrue(found.allSatisfy { $0.byName }, "只按名字对上的必须标记,让用户核对")
    }

    func testGroupContainerAndLaunchAgentStrength() {
        // 精确:<id>、group.<id>、<团队ID>.<id>
        XCTAssertEqual(AppLeftovers.groupContainerStrength("group.com.foo.bar", bundleID: "com.foo.bar"), .exact)
        XCTAssertEqual(AppLeftovers.groupContainerStrength("ABCDE12345.com.foo.bar", bundleID: "com.foo.bar"), .exact)
        XCTAssertEqual(AppLeftovers.groupContainerStrength("com.foo.bar", bundleID: "com.foo.bar"), .exact)
        // 以 .<id> 结尾但前缀不是团队 ID:可能是别的应用,只算部分匹配
        XCTAssertEqual(AppLeftovers.groupContainerStrength("someprefix.com.foo.bar", bundleID: "com.foo.bar"), .partial)
        XCTAssertEqual(AppLeftovers.groupContainerStrength("group.com.foo.barista", bundleID: "com.foo.bar"), .none)
        XCTAssertEqual(AppLeftovers.groupContainerStrength("group.com.other", bundleID: "com.foo.bar"), .none)
        XCTAssertEqual(AppLeftovers.launchAgentStrength("com.foo.bar.plist", bundleID: "com.foo.bar"), .exact)
        XCTAssertEqual(AppLeftovers.launchAgentStrength("com.foo.bar.helper.plist", bundleID: "com.foo.bar"), .partial)
        XCTAssertEqual(AppLeftovers.launchAgentStrength("com.foo.barista.plist", bundleID: "com.foo.bar"), .none)
        XCTAssertEqual(AppLeftovers.launchAgentStrength("com.foo.bar.txt", bundleID: "com.foo.bar"), .none)
    }

    /// 回归:卸载 Chrome 不能默认勾上兄弟应用 Canary 的登录项和共享容器
    func testSiblingAppLeftoversAreFlaggedNotAutoChecked() {
        let present: Set<String> = [lib("LaunchAgents/com.google.Chrome.plist"),
                                    lib("LaunchAgents/com.google.Chrome.canary.plist"),
                                    lib("Group Containers/ABCDE12345.com.google.Chrome"),
                                    lib("Group Containers/other.com.google.Chrome")]
        let found = AppLeftovers.find(
            bundleID: "com.google.Chrome", names: [], home: home,
            groupContainers: ["ABCDE12345.com.google.Chrome", "other.com.google.Chrome"],
            launchAgents: ["com.google.Chrome.plist", "com.google.Chrome.canary.plist"],
            exists: { present.contains($0.path) })
        let byPath = Dictionary(uniqueKeysWithValues: found.map { ($0.url.path, $0.byName) })
        XCTAssertEqual(byPath[lib("LaunchAgents/com.google.Chrome.plist")], false)
        XCTAssertEqual(byPath[lib("Group Containers/ABCDE12345.com.google.Chrome")], false)
        XCTAssertEqual(byPath[lib("LaunchAgents/com.google.Chrome.canary.plist")], true, "兄弟应用的登录项必须标成“请核对”")
        XCTAssertEqual(byPath[lib("Group Containers/other.com.google.Chrome")], true)
    }

    @MainActor func testDefaultCheckedExcludesNameMatches() {
        var app = InstalledApp(url: URL(fileURLWithPath: "/Applications/Foo.app"), name: "Foo",
                               names: ["Foo"], bundleID: "com.foo.bar")
        app.leftovers = [
            Leftover(url: URL(fileURLWithPath: lib("Caches/com.foo.bar")), kind: .caches, byName: false),
            Leftover(url: URL(fileURLWithPath: lib("Application Support/Foo")), kind: .support, byName: true)]
        let checked = ViewModel.defaultChecked(for: [app])
        XCTAssertTrue(checked.contains("/Applications/Foo.app"))
        XCTAssertTrue(checked.contains(lib("Caches/com.foo.bar")))
        XCTAssertFalse(checked.contains(lib("Application Support/Foo")))
    }

    // MARK: 用量趋势 / 定时扫描

    private func sample(_ t: Double, used: Int64, free: Int64 = 100) -> UsageSample {
        UsageSample(t: t, total: 1000, used: used, purgeable: 10, free: free)
    }

    /// 回归:清理应用残留后 loadApps 重新列出,以前把用户的勾选全部重置成默认。
    /// 用户明确勾上/取消过的项要照旧,新出现的项才用默认勾选
    @MainActor func testAppCheckedSurvivesRelist() {
        let vm = ViewModel()
        let appA = InstalledApp(url: URL(fileURLWithPath: "/Applications/A.app"), name: "A",
                                names: ["A"], bundleID: "com.a")
        let appB = InstalledApp(url: URL(fileURLWithPath: "/Applications/B.app"), name: "B",
                                names: ["B"], bundleID: "com.b")
        vm.apps = [appA, appB]
        // 第一次列出:默认全勾(两个应用本身)
        XCTAssertEqual(vm.finishListingApps(vm.apps), ["/Applications/A.app", "/Applications/B.app"])
        // 用户取消勾选了 B
        vm.appChecked = ["/Applications/A.app"]
        // 清理后重新列出:同样的两个应用 + 新装的应用 C
        let appC = InstalledApp(url: URL(fileURLWithPath: "/Applications/C.app"), name: "C",
                                names: ["C"], bundleID: "com.c")
        XCTAssertEqual(vm.finishListingApps([appA, appB, appC]), ["/Applications/A.app", "/Applications/C.app"])
        // 再重新列出一次(没人改动):保持上一次的结果,不能又变回默认
        XCTAssertEqual(vm.finishListingApps([appA, appB, appC]), ["/Applications/A.app", "/Applications/C.app"])
    }

    func testUsageSamplingInterval() {
        XCTAssertTrue(UsageHistory.shouldRecord(last: nil, now: 1000))
        XCTAssertFalse(UsageHistory.shouldRecord(last: 1000, now: 1000 + 3600))
        XCTAssertTrue(UsageHistory.shouldRecord(last: 1000, now: 1000 + UsageHistory.minInterval))
        XCTAssertTrue(UsageHistory.shouldRecord(last: 5000, now: 1000), "系统时间被往回拨时也要记")
    }

    func testUsageHistoryIsCappedKeepingNewest() {
        var s: [UsageSample] = []
        for i in 0..<5 { s = UsageHistory.appending(sample(Double(i), used: Int64(i)), to: s, limit: 3) }
        XCTAssertEqual(s.map { $0.t }, [2, 3, 4])
    }

    func testUsageWindowAndChange() {
        let now = Date(timeIntervalSince1970: 100 * 86400)
        let s = [sample(10 * 86400, used: 100), sample(95 * 86400, used: 300),
                 sample(99 * 86400, used: 340, free: 60)]
        XCTAssertEqual(UsageHistory.window(s, range: .week, now: now).count, 2)
        XCTAssertEqual(UsageHistory.window(s, range: .all, now: now).count, 3)
        let c = UsageHistory.change(UsageHistory.window(s, range: .week, now: now))
        XCTAssertEqual(c?.used, 40)
        XCTAssertEqual(c?.available, -40, "free 100→60,purgeable 不变")
        XCTAssertNil(UsageHistory.change([s[0]]), "只有一个点算不出变化")
        let shuffled = [sample(99 * 86400, used: 340, free: 60), sample(95 * 86400, used: 300)]
        let ordered = UsageHistory.window(shuffled, range: .week, now: now)
        XCTAssertEqual(ordered.map { $0.t }, [95 * 86400, 99 * 86400], "时间被回拨后也要按时间升序")
        XCTAssertEqual(UsageHistory.change(ordered)?.used, 40)
    }

    func testScanScheduleDueLogic() {
        let now = Date(timeIntervalSince1970: 10 * 86400)
        let hourAgo = now.addingTimeInterval(-3600)
        let dayAgo = now.addingTimeInterval(-86400)
        XCTAssertFalse(ScanSchedule.off.isDue(last: nil, now: now))
        XCTAssertFalse(ScanSchedule.daily.isDue(last: hourAgo, now: now))
        XCTAssertTrue(ScanSchedule.daily.isDue(last: dayAgo, now: now))
        XCTAssertFalse(ScanSchedule.weekly.isDue(last: dayAgo, now: now))
        XCTAssertTrue(ScanSchedule.weekly.isDue(last: now.addingTimeInterval(-7 * 86400), now: now))
        XCTAssertTrue(ScanSchedule.daily.isDue(last: now.addingTimeInterval(3600), now: now), "上次时间在未来也算到期")
    }

    // MARK: 最近使用 / 磁盘列表

    @MainActor func testLastUsedBasisUsesNewerOfModifiedAndOpened() {
        let now = Date(timeIntervalSince1970: 1_000 * 86400)
        let old = file("old.bin", 10)      // 修改于 2 年前,但昨天刚打开过
        old.mod = now.addingTimeInterval(-730 * 86400)
        let stale = file("stale.bin", 20)  // 修改于 2 年前,Spotlight 没有记录
        stale.mod = now.addingTimeInterval(-730 * 86400)
        let fresh = file("fresh.bin", 5)   // 刚修改过
        fresh.mod = now.addingTimeInterval(-86400)
        let root = dir("root", [old, stale, fresh], rootPath: "/tmp/dl-used")

        var q = BigFileQuery(modifiedBefore: now.addingTimeInterval(-180 * 86400), basis: .lastUsed)
        q.lastOpened = [old.url.path: now.addingTimeInterval(-86400), stale.url.path: .distantPast]
        XCTAssertEqual(q.run(in: root).map { $0.node.name }, ["stale.bin"],
                       "昨天打开过的不算“半年没用过”;Spotlight 没记录的按修改时间算")

        var byMod = q
        byMod.basis = .modified
        XCTAssertEqual(Set(byMod.run(in: root).map { $0.node.name }), ["old.bin", "stale.bin"],
                       "按修改时间时不看打开时间")
    }

    @MainActor func testLastUsedCandidatesAreCappedToLargestFiles() {
        let n = BigFileQuery.lastUsedCandidateCap + 50
        let kids = (0..<n).map { file("f\($0).bin", Int64($0 + 1)) }
        let root = dir("root", kids, rootPath: "/tmp/dl-cap")
        let used = BigFileQuery(basis: .lastUsed).candidates(in: root)
        XCTAssertEqual(used.count, BigFileQuery.lastUsedCandidateCap)
        XCTAssertTrue(used.contains { $0.node.name == "f\(n - 1).bin" }, "留下的是最大的")
        XCTAssertFalse(used.contains { $0.node.name == "f0.bin" })
        XCTAssertEqual(BigFileQuery(basis: .modified).candidates(in: root).count, n, "按修改时间不截断")
    }

    func testLastOpenedFetchAnswersEveryPath() {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("dl-lo-\(UUID().uuidString)")
        FileManager.default.createFile(atPath: tmp.path, contents: Data([1]))
        defer { try? FileManager.default.removeItem(at: tmp) }
        let r = LastOpened.fetch([tmp.path, "/nonexistent/dl-nothing"])
        XCTAssertEqual(r.count, 2, "每个路径都要有结果(查不到的记 distantPast),否则界面会反复重查")
        XCTAssertEqual(r["/nonexistent/dl-nothing"], .distantPast)
    }

    func testVolumeClassificationAndOrder() {
        XCTAssertEqual(VolumeCatalog.classify(isStartup: true, isLocal: true, isInternal: true), .startup)
        XCTAssertEqual(VolumeCatalog.classify(isStartup: false, isLocal: false, isInternal: false), .network)
        XCTAssertEqual(VolumeCatalog.classify(isStartup: false, isLocal: true, isInternal: true), .internalDisk)
        XCTAssertEqual(VolumeCatalog.classify(isStartup: false, isLocal: true, isInternal: false), .external)
        func v(_ n: String, _ k: VolumeKind) -> VolumeInfo {
            VolumeInfo(url: URL(fileURLWithPath: "/Volumes/" + n), name: n, kind: k, total: 100, available: 30)
        }
        let sorted = VolumeCatalog.sorted([v("Z-net", .network), v("b", .external), v("a", .external),
                                           v("Macintosh HD", .startup)])
        XCTAssertEqual(sorted.map { $0.name }, ["Macintosh HD", "a", "b", "Z-net"])
        XCTAssertEqual(v("x", .external).used, 70)
    }

    // MARK: 清理命令运行

    func testRunnableHogCommandsAreSafeAndNonInteractive() {
        let runnable = HogCatalog.all.filter { $0.runCommand != nil }
        XCTAssertFalse(runnable.isEmpty)
        for d in runnable {
            let c = d.runCommand ?? ""
            XCTAssertFalse(c.contains("sudo"), "\(d.id): 不能提权")
            XCTAssertFalse(c.contains("rm "), "\(d.id): 不能直接 rm")
            XCTAssertFalse(c.contains(";") || c.contains("&&") || c.contains("|") && !c.contains("||"), "\(d.id): 不能拼接别的命令")
            XCTAssertNotNil(d.command, "\(d.id): 有运行命令就必须有展示给用户看的命令")
            XCTAssertTrue(d.level != .info, "\(d.id): 只提示的项目不提供运行")
        }
        // Docker:必须是 -f(非交互),而且不能带 -a / --all / --volumes
        let docker = HogCatalog.all.first { $0.id == "docker" }?.runCommand ?? ""
        XCTAssertEqual(docker, "docker system prune -f")
        XCTAssertFalse(docker.contains(" -a") || docker.contains("--all") || docker.contains("--volumes"))
        // 只做展示的:Ollama 的 list 不是清理命令,不能给运行按钮
        XCTAssertNil(HogCatalog.all.first { $0.id == "ollama" }?.runCommand)
    }

    func testShellRunnerCapturesOutputAndExitCode() {
        let box = LockedString()
        let code = ShellRunner.run("echo out; echo err 1>&2; exit 3", handle: ShellRunner.Handle()) { box.append($0) }
        XCTAssertEqual(code, 3)
        XCTAssertTrue(box.value.contains("out") && box.value.contains("err"), "标准输出和标准错误都要收到")
    }

    func testShellRunnerFindsToolsAndReportsMissingCommand() {
        let box = LockedString()
        XCTAssertEqual(ShellRunner.run("definitely-not-a-real-command-xyz", handle: ShellRunner.Handle()) { box.append($0) }, 127)
        XCTAssertEqual(ShellRunner.run("true", handle: ShellRunner.Handle()) { _ in }, 0)
    }

    func testShellRunnerStdinIsClosedSoPromptsDontHang() {
        // read 读到 EOF 就返回:如果标准输入没接空设备,这里会一直等
        let code = ShellRunner.run("read answer; echo got:$answer", handle: ShellRunner.Handle()) { _ in }
        XCTAssertNotEqual(code, -2)
    }

    func testShellRunnerCanBeCancelled() {
        let handle = ShellRunner.Handle()
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.4) { handle.cancel() }
        let t0 = Date()
        let code = ShellRunner.run("sleep 30", handle: handle) { _ in }
        XCTAssertEqual(code, -2)
        XCTAssertLessThan(Date().timeIntervalSince(t0), 10)
    }

    // MARK: Finder 打开文件夹

    func testFirstFolderPicksFirstDirectoryAndIgnoresFilesAndOtherSchemes() throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("dl-open-\(UUID().uuidString)")
        let dir1 = base.appendingPathComponent("one", isDirectory: true)
        let dir2 = base.appendingPathComponent("two", isDirectory: true)
        try FileManager.default.createDirectory(at: dir1, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: dir2, withIntermediateDirectories: true)
        let file = base.appendingPathComponent("a.txt")
        try Data([1]).write(to: file)
        defer { try? FileManager.default.removeItem(at: base) }

        let found = FolderOpening.firstFolder(in: [URL(string: "https://example.com/x")!, file, dir1, dir2])
        XCTAssertEqual(found?.lastPathComponent, "one", "跳过网址和普通文件,取第一个文件夹")
        XCTAssertNil(FolderOpening.firstFolder(in: [file]))
        XCTAssertNil(FolderOpening.firstFolder(in: []))
        XCTAssertNil(FolderOpening.firstFolder(in: [URL(fileURLWithPath: "/nonexistent/dl-open")]))
    }

    // MARK: 审查修复:进程树 / 重复查询

    func testProcessTableParsingAndDescendants() {
        let table = ProcessTree.parse("  1     0\n 10     1\n 20    10\n 21    10\n 30    20\n 99     1\nbad line\n")
        XCTAssertEqual(table[20], 10)
        XCTAssertEqual(ProcessTree.descendants(of: 10, in: table), [20, 21, 30], "孩子、孙子都要找到,近的在前")
        XCTAssertEqual(ProcessTree.descendants(of: 99, in: table), [])
        XCTAssertEqual(ProcessTree.descendants(of: 12345, in: table), [])
    }

    /// 回归:停止必须连子进程一起结束,而且不能卡在读输出管道上。
    /// 以前只给 zsh 发信号:忽略终止信号的子进程(这里是后台的 sleep)继续活着、握着输出管道,run 一直返回不了
    func testCancelDoesNotHangOnChildProcessesHoldingThePipe() throws {
        let script = FileManager.default.temporaryDirectory.appendingPathComponent("dl-cancel-\(UUID().uuidString).sh")
        try "#!/bin/sh\n( trap '' TERM; sleep 30 ) &\nwait\n".write(to: script, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: script) }
        let handle = ShellRunner.Handle()
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.6) { handle.cancel() }
        let t0 = Date()
        let code = ShellRunner.run("sh '\(script.path)'", handle: handle) { _ in }
        XCTAssertEqual(code, -2)
        XCTAssertLessThan(Date().timeIntervalSince(t0), 8, "不能等到 sleep 30 自己结束")
    }

    func testLastOpenedFetchSkipsCachedAndInFlightPaths() {
        let cached: [String: Date] = ["/a": Date()]
        let todo = LastOpened.pathsToFetch(candidates: ["/a", "/b", "/c"], cached: cached, inFlight: ["/b"])
        XCTAssertEqual(todo, ["/c"], "已缓存的和正在查的都不能再查")
        XCTAssertEqual(LastOpened.pathsToFetch(candidates: ["/b"], cached: [:], inFlight: ["/b"]), [])
    }

    /// 回归:目录的 getattrlistbulk 记录比文件记录短(没有链接数 / 占用大小),
    /// 记录长度下限不能把目录误判成损坏,否则整盘扫描读空
    func testScanListsDirectoriesWithoutCorruptRecordError() throws {
        let base = FileManager.default.temporaryDirectory
            .appendingPathComponent("dl-scan-\(UUID().uuidString)")
        let sub = base.appendingPathComponent("sub/inner")
        try FileManager.default.createDirectory(at: sub, withIntermediateDirectories: true)
        try Data(count: 64 * 1024).write(to: sub.appendingPathComponent("a.bin"))
        try Data(count: 8 * 1024).write(to: base.appendingPathComponent("b.bin"))
        defer { try? FileManager.default.removeItem(at: base) }

        let scanner = DiskScanner()
        let root = scanner.scan(base)
        XCTAssertNil(scanner.listError)
        XCTAssertGreaterThanOrEqual(root.size, 72 * 1024)
    }

    /// 旧扫描树的根没有 parent,换根前必须标记失效,否则会被当成独立节点放行
    @MainActor func testRetiredOldRootIsRefusedForTrash() {
        let vm = ViewModel()
        let oldRoot = dir("root", [file("f.bin", 10)], rootPath: "/tmp/dl-test")
        vm.root = oldRoot
        vm.retireRoot()
        vm.root = dir("root", [file("g.bin", 5)], rootPath: "/tmp/dl-test")
        XCTAssertFalse(vm.isInCurrentTree(oldRoot))
        XCTAssertNotNil(vm.trashRefusalReason(for: oldRoot))
        vm.root = nil
        XCTAssertFalse(vm.isInCurrentTree(oldRoot), "没有扫描树时旧根也不能放行")
    }

    /// 还在当前树里的节点、以及独立节点(占用大户、重复文件)不受影响
    @MainActor func testLiveTreeNodeAndIndependentNodeAreAllowedForTrash() {
        let vm = ViewModel()
        let child = file("f.bin", 10)
        let root = dir("root", [child], rootPath: "/tmp/dl-test")
        vm.root = root
        XCTAssertTrue(vm.isInCurrentTree(child))
        XCTAssertNil(vm.trashRefusalReason(for: child))
        XCTAssertTrue(vm.isInCurrentTree(root))
        XCTAssertNil(vm.trashRefusalReason(for: root))

        let hog = Node(url: URL(fileURLWithPath: "/tmp/dl-test/caches"), name: "Caches", isDir: true, size: mb)
        XCTAssertNil(vm.trashRefusalReason(for: hog))
    }

    /// 并行扫描的并发任务上限必须远小于进程默认的 256 个 FD,又要够多才能跑满多核
    func testMaxConcurrentScanTasksStaysWithinSafeRange() {
        XCTAssertGreaterThanOrEqual(DiskScanner.maxConcurrentScanTasks, 4)
        XCTAssertLessThanOrEqual(DiskScanner.maxConcurrentScanTasks, 64)
    }

    /// Docker 的推荐命令不能是裸的 `docker system prune -a`,而且必须带上 -a 的警告
    func testDockerHogCommandIsNotBarePruneAll() {
        guard let def = HogCatalog.all.first(where: { $0.id == "docker" }) else { return XCTFail("missing docker hog") }
        XCTAssertEqual(def.command, "docker system prune")
        XCTAssertFalse(def.command?.contains("-a") ?? false)
        let item = HogItem(def: def, url: URL(fileURLWithPath: "/tmp/docker"), size: mb)
        let warn = item.commandWarning
        XCTAssertNotNil(warn)
        XCTAssertTrue(warn?.contains("-a") ?? false)
    }

    // MARK: 清除缓存不能带走趋势记录

    /// 「清除缓存」只删扫描结果和历史快照;同一目录里的磁盘用量趋势要留着
    func testClearingCacheKeepsUsageHistory() throws {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("disklens-test-\(UUID().uuidString)")
        let hist = dir.appendingPathComponent("history")
        try fm.createDirectory(at: hist, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: dir) }
        try Data("{}".utf8).write(to: dir.appendingPathComponent("scan-abc.json"))
        try Data("{}".utf8).write(to: hist.appendingPathComponent("hist-abc-1-2-x.json"))
        try Data("[]".utf8).write(to: dir.appendingPathComponent("usage-history.json"))

        XCTAssertEqual(ScanStore.totalSize(in: dir), 4, "趋势记录不算缓存")
        ScanStore.clear(in: dir)

        XCTAssertFalse(fm.fileExists(atPath: dir.appendingPathComponent("scan-abc.json").path))
        XCTAssertFalse(fm.fileExists(atPath: hist.path))
        XCTAssertTrue(fm.fileExists(atPath: dir.appendingPathComponent("usage-history.json").path))
        XCTAssertEqual(ScanStore.totalSize(in: dir), 0)
    }

    func testCacheFileNames() {
        XCTAssertTrue(ScanStore.isCacheFile("scan-1f2e.json"))
        XCTAssertFalse(ScanStore.isCacheFile("usage-history.json"))
        XCTAssertFalse(ScanStore.isCacheFile("scan-1f2e.json.tmp"))
    }

    // MARK: 命令输出里的多字节字符

    func testUtf8ChunkerRejoinsCharactersSplitAcrossReads() {
        let bytes = Array("清理完成✓ ok 🎉".utf8)
        // 在每一个可能的位置切成两块,拼回来必须和原文一样,中间不能出现 �
        for cut in 0...bytes.count {
            let c = Utf8Chunker()
            let out = c.feed(Data(bytes[..<cut])) + c.feed(Data(bytes[cut...])) + c.flush()
            XCTAssertEqual(out, "清理完成✓ ok 🎉", "cut at \(cut)")
        }
        // 一个字节一个字节地喂
        let c = Utf8Chunker()
        var out = ""
        for b in bytes { out += c.feed(Data([b])) }
        XCTAssertEqual(out + c.flush(), "清理完成✓ ok 🎉")
    }

    func testUtf8ChunkerHoldsBackOnlyAnIncompleteTail() {
        XCTAssertEqual(Utf8Chunker.completeLength(of: Array("abc".utf8)), 3)
        XCTAssertEqual(Utf8Chunker.completeLength(of: Array("中".utf8)), 3)
        XCTAssertEqual(Utf8Chunker.completeLength(of: Array(Array("a中".utf8).dropLast())), 1)
        XCTAssertEqual(Utf8Chunker.completeLength(of: Array(Array("🎉".utf8).dropLast(2))), 0)
        XCTAssertEqual(Utf8Chunker.completeLength(of: []), 0)
        // 一直读不到后续字节(损坏的输出)时,flush 仍会把它交出去,不会丢
        let c = Utf8Chunker()
        XCTAssertEqual(c.feed(Data([0xE4, 0xB8])), "")
        XCTAssertFalse(c.flush().isEmpty)
    }

    // MARK: 回退路径的列目录错误

    func testListErrorClassification() {
        func posix(_ code: Int32) -> NSError { NSError(domain: NSPOSIXErrorDomain, code: Int(code)) }
        XCTAssertEqual(DiskScanner.classifyListError(posix(EPERM)), .denied)
        XCTAssertEqual(DiskScanner.classifyListError(posix(EACCES)), .denied)
        XCTAssertEqual(DiskScanner.classifyListError(posix(ENOENT)), .missing)
        XCTAssertEqual(DiskScanner.classifyListError(posix(EIO)), .other)
        XCTAssertEqual(DiskScanner.classifyListError(NSError(domain: NSCocoaErrorDomain, code: NSFileReadNoPermissionError)), .denied)
        XCTAssertEqual(DiskScanner.classifyListError(NSError(domain: NSCocoaErrorDomain, code: NSFileReadNoSuchFileError)), .missing)
        let wrapped = NSError(domain: NSCocoaErrorDomain, code: NSFileReadUnknownError,
                              userInfo: [NSUnderlyingErrorKey: posix(EACCES)])
        XCTAssertEqual(DiskScanner.classifyListError(wrapped), .denied)
    }

    func testDuplicateSearchRecognizesSystemRootsBehindTheDataVolume() {
        XCTAssertEqual(DupFinder.canonicalVolumePath("/System/Volumes/Data/Library"), "/Library")
        XCTAssertEqual(DupFinder.canonicalVolumePath("/Library"), "/Library")
        XCTAssertEqual(DupFinder.canonicalVolumePath("/System/Volumes/Data"), "/")
        XCTAssertTrue(DupFinder.isBlockedSystemRoot("/Library"))
        XCTAssertTrue(DupFinder.isBlockedSystemRoot("/System/Volumes/Data/Library"))
        XCTAssertTrue(DupFinder.isBlockedSystemRoot("/System/Volumes/Data/usr"))
        XCTAssertTrue(DupFinder.isBlockedSystemRoot("/Applications"))
        XCTAssertFalse(DupFinder.isBlockedSystemRoot("/System/Volumes/Data/Users/me"))
        XCTAssertFalse(DupFinder.isBlockedSystemRoot("/Users/me/Documents"))
    }

    func testVolumeMenuUsedExcludesPurgeable() {
        let space = VolumeCatalog.measured(total: 1000, free: 100, important: 400)
        XCTAssertEqual(space.available, 400)
        XCTAssertEqual(space.used, 600, "可清除的 300 不算进已用")
        let missing = VolumeCatalog.measured(total: 1000, free: 100, important: nil)
        XCTAssertEqual(missing.available, 100)
        XCTAssertEqual(missing.used, 900)
        let weird = VolumeCatalog.measured(total: 1000, free: 1200, important: 5000)
        XCTAssertEqual(weird.available, 1000)
        XCTAssertEqual(weird.used, 0)
        XCTAssertEqual(VolumeCatalog.measured(total: 1000, free: -20, important: nil).available, 0)
    }

    func testShellRunnerKeepsTheTailOfMultiByteOutput() {
        let box = LockedString()
        let code = ShellRunner.run(
            "printf '头'; printf '中%.0s' {1..3000}; printf '尾标END'",
            handle: ShellRunner.Handle()) { box.append($0) }
        XCTAssertEqual(code, 0)
        let v = box.value
        XCTAssertTrue(v.hasPrefix("头"), v)
        XCTAssertTrue(v.hasSuffix("尾标END"), v)
        XCTAssertEqual(v.filter { $0 == "中" }.count, 3000)
    }

    // MARK: getattrlistbulk 记录解析

    /// 回归:记录末尾的文件属性(链接数 / 占用大小,共 12 字节)以前不检查是否在记录内就直接读。
    /// 短记录(损坏的、或不返回文件属性的文件系统)又恰好贴在缓冲区末尾时,会从缓冲区外面读 12 字节。
    /// 现在先检查再读,读不到就用默认值;损坏记录要报出来,不能当成正常条目。
    func testParseRecordsBoundsFileAttrsAndRejectsCorruptRecords() throws {
        let scanner = DiskScanner()
        let url = URL(fileURLWithPath: "/tmp/dl-parse")
        let prefix = "/tmp/dl-parse/"
        let common = attrgroup_t(ATTR_CMN_NAME) | attrgroup_t(ATTR_CMN_DEVID) | attrgroup_t(ATTR_CMN_OBJTYPE)
            | attrgroup_t(ATTR_CMN_MODTIME) | attrgroup_t(ATTR_CMN_FILEID)
        let fileAttrs = attrgroup_t(ATTR_FILE_LINKCOUNT) | attrgroup_t(ATTR_FILE_ALLOCSIZE)

        /// 手工拼一条记录:recLen(4) + attribute_set_t(20:commonattr / volattr / dirattr / fileattr / forkattr)
        /// + 名字引用(8) + 设备号(4) + 类型(4) + 修改时间(16) + 文件号(8),
        /// 可选再带 12 字节文件属性,名字在末尾。缓冲区正好只装下这一条记录
        func makeBuffer(name: String, type: UInt32, withFileAttrs: Bool, alloc: Int64 = 0) -> [UInt8] {
            let nameBytes = Array(name.utf8) + [0]
            let fixed = 64                      // minRecLen:固定字段到文件号结束
            let nameOff = fixed + (withFileAttrs ? 12 : 0)
            var b = [UInt8](repeating: 0, count: nameOff + nameBytes.count)
            func putU32(_ off: Int, _ v: UInt32) {
                withUnsafeBytes(of: v) { raw in for i in 0..<4 { b[off + i] = raw[i] } }
            }
            func putI64(_ off: Int, _ v: Int64) {
                withUnsafeBytes(of: v) { raw in for i in 0..<8 { b[off + i] = raw[i] } }
            }
            putU32(0, UInt32(b.count))                 // recLen
            putU32(4, common)                          // attribute_set_t.commonattr
            putU32(16, withFileAttrs ? fileAttrs : 0)  // attribute_set_t.fileattr(结构体内偏移 12)
            putU32(24, UInt32(bitPattern: Int32(nameOff - 24)))  // 名字偏移相对引用字段本身(rec + 24)
            putU32(32, 1)                              // 设备号
            putU32(36, type)                           // vnode 类型:1 = 文件,2 = 目录,5 = 链接
            if withFileAttrs { putU32(64, 1); putI64(68, alloc) }
            b.replaceSubrange(nameOff..<b.count, with: nameBytes)
            return b
        }

        func parse(_ buf: [UInt8], records: Int = 1, skip: Set<String>? = nil) -> (ok: Bool, entries: [DiskScanner.Entry]) {
            var out: [DiskScanner.Entry] = []
            var data = buf
            let size = data.count
            let ok = data.withUnsafeMutableBytes { raw in
                scanner.parseRecords(raw.baseAddress!, records: records, bufSize: size,
                                     url: url, prefix: prefix, skip: skip, into: &out)
            }
            return (ok, out)
        }

        // 没有文件属性空间的记录、又正好贴在缓冲区末尾:用默认值,不能越界读
        let short = parse(makeBuffer(name: "x.bin", type: 1, withFileAttrs: false))
        XCTAssertTrue(short.ok)
        XCTAssertEqual(short.entries.count, 1)
        XCTAssertEqual(short.entries[0].name, "x.bin")
        XCTAssertFalse(short.entries[0].isDir)
        XCTAssertEqual(short.entries[0].size, 0, "读不到占用大小就按 0 计,不能读缓冲区外面的字节")

        // 完整记录:文件属性照常读到
        let full = parse(makeBuffer(name: "big.bin", type: 1, withFileAttrs: true, alloc: 12345))
        XCTAssertTrue(full.ok)
        XCTAssertEqual(full.entries.first?.size, 12345)

        // 目录记录(同样没有文件属性)
        let dir = parse(makeBuffer(name: "sub", type: 2, withFileAttrs: false))
        XCTAssertTrue(dir.ok)
        XCTAssertTrue(dir.entries[0].isDir)

        // 符号链接跳过;skip 表里的名字跳过
        XCTAssertTrue(parse(makeBuffer(name: "link", type: 5, withFileAttrs: false)).entries.isEmpty)
        XCTAssertTrue(parse(makeBuffer(name: "x.bin", type: 1, withFileAttrs: false), skip: ["x.bin"]).entries.isEmpty)

        // 一批两条记录:顺序、内容都对
        var two = makeBuffer(name: "a.bin", type: 1, withFileAttrs: true, alloc: 7)
        two += makeBuffer(name: "b.bin", type: 1, withFileAttrs: false)
        let pair = parse(two, records: 2)
        XCTAssertTrue(pair.ok)
        XCTAssertEqual(pair.entries.map(\.name), ["a.bin", "b.bin"])
        XCTAssertEqual(pair.entries[0].size, 7)

        // 损坏:recLen 比下限还短
        var corrupt = makeBuffer(name: "x.bin", type: 1, withFileAttrs: false)
        corrupt[0] = 10; corrupt[1] = 0; corrupt[2] = 0; corrupt[3] = 0
        let bad = parse(corrupt)
        XCTAssertFalse(bad.ok, "recLen 小于 minRecLen 必须报损坏")
        XCTAssertTrue(bad.entries.isEmpty)

        // 损坏:recLen 大到越出缓冲区(会越界读),同样报损坏
        var tooLong = makeBuffer(name: "x.bin", type: 1, withFileAttrs: false)
        tooLong[0] = 0xFF; tooLong[1] = 0xFF; tooLong[2] = 0; tooLong[3] = 0
        let bad2 = parse(tooLong)
        XCTAssertFalse(bad2.ok)
        XCTAssertTrue(bad2.entries.isEmpty)
    }
}


/// 测试里收集后台线程回调的输出
final class LockedString: @unchecked Sendable {
    private let lock = NSLock()
    private var s = ""
    func append(_ x: String) { lock.lock(); s += x; lock.unlock() }
    var value: String { lock.lock(); defer { lock.unlock() }; return s }
}
