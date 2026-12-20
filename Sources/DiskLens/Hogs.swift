import SwiftUI
import AppKit

// 常见占用大户:Xcode、Homebrew、Docker 等已知会悄悄变大的位置。
// 大小是单独统计的,不依赖当前的扫描结果。

enum HogLevel {
    case safe, caution, info

    var title: String {
        switch self {
        case .safe: return tr("可清理", "Safe to clean")
        case .caution: return tr("谨慎", "Be careful")
        case .info: return tr("仅提示", "Info")
        }
    }

    var color: Color {
        switch self {
        case .safe: return Color(hue: 0.38, saturation: 0.6, brightness: 0.72)
        case .caution: return Color(hue: 0.09, saturation: 0.75, brightness: 0.92)
        case .info: return Color.secondary
        }
    }

    var icon: String {
        switch self {
        case .safe: return "checkmark.shield"
        case .caution: return "exclamationmark.triangle"
        case .info: return "info.circle"
        }
    }
}

struct HogDef: Sendable {
    let id: String
    let path: String              // 相对于个人文件夹
    let zh: String
    let en: String
    let descZh: String
    let descEn: String
    let level: HogLevel
    var collectable = true        // false = 不能直接放进收集器,请用命令或在对应 App 里处理
    var command: String? = nil    // 推荐的清理命令
    var commandWarningZh: String? = nil  // 复制 / 展示命令时必须一起显示的警告(比如别给命令加更危险的选项)
    var commandWarningEn: String? = nil
    /// 可以在应用里直接运行的命令(经用户确认)。和展示用的 `command` 不同:必须是非交互写法
    /// (比如 docker system prune 要加 -f,否则会停在 [y/N] 提示上);不带 sudo;不含比展示命令更激进的选项。
    /// nil = 不提供运行按钮(只提示 / 需要用户自己判断的命令)
    var runCommand: String? = nil
}

struct HogItem: Identifiable, Sendable {
    let def: HogDef
    let url: URL
    var size: Int64
    var id: String { def.id }
    var title: String { tr(def.zh, def.en) }
    var desc: String { tr(def.descZh, def.descEn) }
    /// 复制 / 展示清理命令时必须一起显示的警告,没有则为 nil
    var commandWarning: String? {
        guard let zh = def.commandWarningZh, let en = def.commandWarningEn else { return nil }
        return tr(zh, en)
    }
}

enum HogCatalog {
    static let all: [HogDef] = [
        HogDef(id: "xcode-dd", path: "Library/Developer/Xcode/DerivedData",
               zh: "Xcode 编译缓存 (DerivedData)", en: "Xcode Build Cache (DerivedData)",
               descZh: "编译产生的中间文件,删除后 Xcode 下次编译会自动重新生成。",
               descEn: "Intermediate build products. Xcode regenerates them on the next build.",
               level: .safe),
        HogDef(id: "xcode-devsupport", path: "Library/Developer/Xcode/iOS DeviceSupport",
               zh: "Xcode 设备调试支持文件", en: "Xcode iOS Device Support",
               descZh: "连接真机调试时生成的符号文件,删除后再次连接设备会重新下载。",
               descEn: "Symbol files created when debugging on a device. Re-downloaded when you connect it again.",
               level: .safe),
        HogDef(id: "xcode-archives", path: "Library/Developer/Xcode/Archives",
               zh: "Xcode 归档 (Archives)", en: "Xcode Archives",
               descZh: "发布用的归档包。删除后无法再用它们符号化崩溃日志,确认不再需要再清理。",
               descEn: "Release archives. Without them you can't symbolicate old crash logs; clean only if you no longer need them.",
               level: .caution),
        HogDef(id: "coresim", path: "Library/Developer/CoreSimulator",
               zh: "iOS 模拟器", en: "iOS Simulators",
               descZh: "不要直接删文件夹。建议用命令清理不可用的模拟器。",
               descEn: "Don't delete the folder directly. Use the command to remove unavailable simulators.",
               level: .caution, collectable: false, command: "xcrun simctl delete unavailable",
               runCommand: "xcrun simctl delete unavailable"),
        HogDef(id: "brew", path: "Library/Caches/Homebrew",
               zh: "Homebrew 下载缓存", en: "Homebrew Download Cache",
               descZh: "已下载的安装包和旧版本,可以安全清理。",
               descEn: "Downloaded bottles and old versions. Safe to clean.",
               level: .safe, command: "brew cleanup -s", runCommand: "brew cleanup -s"),
        HogDef(id: "npm", path: ".npm",
               zh: "npm 缓存", en: "npm Cache",
               descZh: "npm 下载过的包缓存,删除后会按需重新下载。",
               descEn: "Cached packages. They are downloaded again when needed.",
               level: .safe, command: "npm cache clean --force", runCommand: "npm cache clean --force"),
        HogDef(id: "yarn", path: "Library/Caches/Yarn",
               zh: "Yarn 缓存", en: "Yarn Cache",
               descZh: "Yarn 的包缓存,可以安全清理。",
               descEn: "Yarn's package cache. Safe to clean.",
               level: .safe, command: "yarn cache clean", runCommand: "yarn cache clean"),
        HogDef(id: "pnpm", path: "Library/pnpm",
               zh: "pnpm 全局存储", en: "pnpm Store",
               descZh: "各项目通过硬链接共享这里的包。建议用命令清理未被引用的部分。",
               descEn: "Projects share packages here via hard links. Prefer pruning unreferenced packages with the command.",
               level: .caution, collectable: false, command: "pnpm store prune",
               runCommand: "pnpm store prune"),
        HogDef(id: "pods", path: "Library/Caches/CocoaPods",
               zh: "CocoaPods 缓存", en: "CocoaPods Cache",
               descZh: "下载过的 Pod 缓存,可以安全清理。",
               descEn: "Downloaded pods. Safe to clean.",
               level: .safe),
        HogDef(id: "gradle", path: ".gradle/caches",
               zh: "Gradle 缓存", en: "Gradle Cache",
               descZh: "依赖和构建缓存,删除后下次构建会重新下载。",
               descEn: "Dependency and build caches. Downloaded again on the next build.",
               level: .safe),
        HogDef(id: "pip", path: "Library/Caches/pip",
               zh: "pip 缓存", en: "pip Cache",
               descZh: "Python 包的下载缓存,可以安全清理。",
               descEn: "Cached Python packages. Safe to clean.",
               level: .safe, command: "pip cache purge",
               runCommand: "pip cache purge || pip3 cache purge"),
        HogDef(id: "cargo", path: ".cargo/registry",
               zh: "Cargo 注册表缓存", en: "Cargo Registry",
               descZh: "Rust 依赖的下载缓存,删除后会按需重新下载。",
               descEn: "Downloaded Rust crates. Fetched again when needed.",
               level: .safe),
        HogDef(id: "docker", path: "Library/Containers/com.docker.docker",
               zh: "Docker 数据", en: "Docker Data",
               descZh: "镜像、容器和数据卷都在这里的一个磁盘映像里。请用 docker 命令清理,不要直接删文件夹。",
               descEn: "Images, containers and volumes live in a disk image here. Clean with the docker command, not by deleting the folder.",
               level: .caution, collectable: false, command: "docker system prune",
               commandWarningZh: "注意:这条命令会删除已停止的容器、未使用的网络和悬空镜像。不要加 -a:-a 还会删除所有未使用的镜像和全部构建缓存。",
               commandWarningEn: "This removes stopped containers, unused networks and dangling images. Do not add -a: it also deletes ALL unused images and the whole build cache.",
               runCommand: "docker system prune -f"),
        HogDef(id: "caches", path: "Library/Caches",
               zh: "应用缓存 (~/Library/Caches)", en: "App Caches (~/Library/Caches)",
               descZh: "各应用的缓存,应用会按需重建。包含上面 Homebrew、Yarn、pip 等条目,统计会重叠。",
               descEn: "Per-app caches, rebuilt on demand. Includes Homebrew, Yarn, pip and others listed here, so totals overlap.",
               level: .safe),
        HogDef(id: "logs", path: "Library/Logs",
               zh: "日志", en: "Logs",
               descZh: "应用和系统生成的日志,可以安全清理。",
               descEn: "Logs written by apps and the system. Safe to clean.",
               level: .safe),
        HogDef(id: "ios-backup", path: "Library/Application Support/MobileSync/Backup",
               zh: "iPhone / iPad 本地备份", en: "iPhone / iPad Backups",
               descZh: "设备的本地备份,往往一个就几十 GB。确认不再需要后可以删除。",
               descEn: "Local device backups, often tens of GB each. Delete once you no longer need them.",
               level: .caution),
        HogDef(id: "trash", path: ".Trash",
               zh: "废纸篓", en: "Trash",
               descZh: "清倒废纸篓后才会真正释放空间:在 Finder 中选择「清倒废纸篓」。",
               descEn: "Space is only freed after emptying it: choose Empty Trash in Finder.",
               level: .info, collectable: false),
        HogDef(id: "downloads", path: "Downloads",
               zh: "下载", en: "Downloads",
               descZh: "安装包、压缩包常常堆在这里,请自己检查一遍。",
               descEn: "Installers and archives pile up here. Take a look yourself.",
               level: .info, collectable: false),
        // ── 开发工具 ──
        HogDef(id: "xcode-watchsupport", path: "Library/Developer/Xcode/watchOS DeviceSupport",
               zh: "Xcode watchOS 设备调试支持文件", en: "Xcode watchOS Device Support",
               descZh: "连接手表调试时生成的符号文件,删除后再次连接会重新下载。",
               descEn: "Symbol files created when debugging on a watch. Re-downloaded when you connect it again.",
               level: .safe),
        HogDef(id: "conda", path: ".conda/pkgs",
               zh: "Conda 包缓存", en: "Conda Package Cache",
               descZh: "conda 下载过的安装包,清理后按需重新下载。",
               descEn: "Downloaded conda packages. Fetched again when needed.",
               level: .safe, command: "conda clean --all", runCommand: "conda clean --all -y"),
        HogDef(id: "gomod", path: "go/pkg/mod",
               zh: "Go 模块缓存", en: "Go Module Cache",
               descZh: "Go 依赖的下载缓存,清理后按需重新下载。",
               descEn: "Downloaded Go modules. Fetched again when needed.",
               level: .safe, command: "go clean -modcache", runCommand: "go clean -modcache"),
        HogDef(id: "maven", path: ".m2/repository",
               zh: "Maven 本地仓库", en: "Maven Local Repository",
               descZh: "Maven 下载过的依赖,清理后下次构建会重新下载;本地 install 的私有构件会丢,请先确认。",
               descEn: "Downloaded Maven dependencies, fetched again on the next build. Artifacts you installed locally would be lost, so check first.",
               level: .caution),
        HogDef(id: "uv", path: ".cache/uv",
               zh: "uv 缓存", en: "uv Cache",
               descZh: "uv 的 Python 包缓存,可以安全清理。",
               descEn: "uv's Python package cache. Safe to clean.",
               level: .safe, command: "uv cache clean", runCommand: "uv cache clean"),
        HogDef(id: "android-avd", path: ".android/avd",
               zh: "Android 模拟器设备", en: "Android Virtual Devices",
               descZh: "每个虚拟设备都有完整的磁盘映像。删除后需要在 Android Studio 里重新创建。",
               descEn: "Each virtual device has a full disk image. You'd have to recreate it in Android Studio.",
               level: .caution),
        // ── AI 模型 ──
        HogDef(id: "huggingface", path: ".cache/huggingface",
               zh: "Hugging Face 模型缓存", en: "Hugging Face Model Cache",
               descZh: "下载过的模型和数据集,单个就可能几十 GB。删除后用到时会重新下载,请确认网络和时间允许。",
               descEn: "Downloaded models and datasets, often tens of GB each. Re-downloaded when used; make sure you can afford that.",
               level: .caution),
        HogDef(id: "ollama", path: ".ollama/models",
               zh: "Ollama 模型", en: "Ollama Models",
               descZh: "不要直接删文件夹,请用 ollama list 查看、ollama rm <模型名> 删除不用的模型。",
               descEn: "Don't delete the folder directly. Use ollama list to see them and ollama rm <model> to remove ones you don't use.",
               level: .caution, collectable: false, command: "ollama list"),
        // ── 系统与媒体 ──
        HogDef(id: "ios-firmware", path: "Library/iTunes/iPhone Software Updates",
               zh: "iPhone 固件(IPSW)", en: "iPhone Firmware (IPSW)",
               descZh: "更新 iPhone 时下载的固件文件,可以安全清理,需要时会重新下载。",
               descEn: "Firmware files downloaded when updating an iPhone. Safe to clean; downloaded again when needed.",
               level: .safe),
        HogDef(id: "mail-downloads", path: "Library/Containers/com.apple.mail/Data/Library/Mail Downloads",
               zh: "邮件附件(已打开过的副本)", en: "Mail Downloads (opened attachments)",
               descZh: "在「邮件」里打开过的附件的临时副本,原邮件里的附件不受影响,可以安全清理。",
               descEn: "Temporary copies of attachments you opened in Mail. The originals stay in your messages. Safe to clean.",
               level: .safe),
        HogDef(id: "mail", path: "Library/Mail",
               zh: "邮件数据", en: "Mail Data",
               descZh: "本地保存的邮件和附件。请在「邮件」里管理(比如减少本地保存的附件),不要直接动这个文件夹。",
               descEn: "Locally stored messages and attachments. Manage them in Mail (for example, store fewer attachments locally); don't touch the folder directly.",
               level: .info, collectable: false),
        HogDef(id: "icloud-drive", path: "Library/Mobile Documents",
               zh: "iCloud 云盘本地副本", en: "iCloud Drive Local Copies",
               descZh: "已下载到本机的 iCloud 文件。在访达里对文件选「移除下载」可以释放本机空间而不删除云端。",
               descEn: "iCloud files downloaded to this Mac. In Finder choose Remove Download to free space without deleting them from iCloud.",
               level: .info, collectable: false),
        // ── 聊天软件缓存 ──
        HogDef(id: "wechat", path: "Library/Containers/com.tencent.xinWeChat",
               zh: "微信数据", en: "WeChat Data",
               descZh: "聊天记录、图片、视频和文件。请在微信里「设置 → 通用 → 存储空间」清理,不要直接删文件夹,否则会丢聊天记录。",
               descEn: "Chat history, photos, videos and files. Clean it in WeChat (Settings → General → Storage), not by deleting the folder, or you lose chat history.",
               level: .info, collectable: false),
        HogDef(id: "qq", path: "Library/Containers/com.tencent.qq",
               zh: "QQ 数据", en: "QQ Data",
               descZh: "聊天记录和收到的文件。请在 QQ 里清理,不要直接删文件夹。",
               descEn: "Chat history and received files. Clean it in QQ, not by deleting the folder.",
               level: .info, collectable: false),
        HogDef(id: "slack-cache", path: "Library/Application Support/Slack/Service Worker/CacheStorage",
               zh: "Slack 缓存", en: "Slack Cache",
               descZh: "Slack 的网页缓存,清理后会自动重新生成(退出 Slack 后再清理)。",
               descEn: "Slack's web cache. It is rebuilt automatically (quit Slack before cleaning).",
               level: .safe),
        HogDef(id: "discord-cache", path: "Library/Application Support/discord/Cache",
               zh: "Discord 缓存", en: "Discord Cache",
               descZh: "Discord 的图片和网页缓存,清理后会自动重新生成(退出 Discord 后再清理)。",
               descEn: "Discord's image and web cache. It is rebuilt automatically (quit Discord before cleaning).",
               level: .safe),
        HogDef(id: "messages", path: "Library/Messages/Attachments",
               zh: "信息附件", en: "Messages Attachments",
               descZh: "信息 App 里收发的图片和文件,请在「信息」里管理。",
               descEn: "Photos and files from Messages. Manage them in the Messages app.",
               level: .info, collectable: false),
        HogDef(id: "photos", path: "Pictures/Photos Library.photoslibrary",
               zh: "照片图库", en: "Photos Library",
               descZh: "请在「照片」App 里管理,不要直接动这个文件。",
               descEn: "Manage it in the Photos app; don't touch the file directly.",
               level: .info, collectable: false)
    ]
}

/// child 是否等于 parent,或位于 parent 之内
func urlIsInside(_ child: URL, of parent: URL) -> Bool {
    let c = child.standardizedFileURL.path
    let p = parent.standardizedFileURL.path
    return c == p || c.hasPrefix(p.hasSuffix("/") ? p : p + "/")
}

enum HogScanner {
    static func size(of url: URL) -> Int64 {
        let keys: [URLResourceKey] = [.totalFileAllocatedSizeKey, .isRegularFileKey,
                                      .linkCountKey, .fileResourceIdentifierKey]
        // 目录本身是符号链接时(Yarn、pnpm 缓存常见),枚举器不会进入链接目标,大小会是 0。
        // 先解析到真实目录再统计。
        let target = url.resolvingSymlinksInPath()
        guard let en = FileManager.default.enumerator(
            at: target, includingPropertiesForKeys: keys, options: [], errorHandler: { _, _ in true }
        ) else { return 0 }
        var total: Int64 = 0
        var seenLinks = Set<NSObject>()   // 硬链接(如 pnpm store)只算一次
        let keySet = Set(keys)
        var finished = false
        while !finished {
            autoreleasepool {
                guard let u = en.nextObject() as? URL else { finished = true; return }
                guard let v = try? u.resourceValues(forKeys: keySet), v.isRegularFile == true else { return }
                if (v.linkCount ?? 1) > 1, let id = v.fileResourceIdentifier as? NSObject,
                   !seenLinks.insert(id).inserted { return }
                total += Int64(v.totalFileAllocatedSize ?? 0)
            }
        }
        return total
    }
}

extension ViewModel {
    /// 重新统计占用大户。
    /// `changed`:刚被移走的路径。给了它,就只重新统计和这些路径有重叠的位置,其余沿用上次的大小;
    /// 不给(nil)则全部重新统计。
    func refreshHogs(affecting changed: [URL]? = nil) {
        if hogsLoading {
            // 正在统计:记下这次请求,这一轮结束后再跑。多次请求合并成一次
            if hogsQueued {
                if let c = changed, let q = hogsQueuedURLs { hogsQueuedURLs = q + c } else { hogsQueuedURLs = nil }
            } else {
                hogsQueued = true
                hogsQueuedURLs = changed
            }
            return
        }
        hogsLoading = true
        let home = FileManager.default.homeDirectoryForCurrentUser
        let previous = hogs
        Task.detached(priority: .utility) { [weak self] in
            let items: [HogItem] = await runBlocking(qos: .utility) {
                let fm = FileManager.default
                let defs = HogCatalog.all.filter { fm.fileExists(atPath: home.appendingPathComponent($0.path).path) }
                var results = [HogItem?](repeating: nil, count: defs.count)
                let lock = NSLock()
                DispatchQueue.concurrentPerform(iterations: defs.count) { i in
                    let url = home.appendingPathComponent(defs[i].path)
                    let resolved = url.resolvingSymlinksInPath()
                    // 和被移走的路径没有重叠、而且上次量过:大小不会变,不用再遍历一遍。
                    // 两边都解析符号链接:Yarn、pnpm 这类目录经常是指向别处的链接,
                    // 收集器里的路径已经是解析后的,不对齐就会沿用清理前的旧大小。
                    let unaffected = changed.map { list in
                        !list.contains {
                            let c = $0.resolvingSymlinksInPath()
                            return urlIsInside(c, of: resolved) || urlIsInside(resolved, of: c)
                        }
                    } ?? false
                    let size: Int64
                    if unaffected, let old = previous.first(where: { $0.id == defs[i].id }) {
                        size = old.size
                    } else {
                        size = HogScanner.size(of: url)
                    }
                    let item = HogItem(def: defs[i], url: url, size: size)
                    lock.lock(); results[i] = item; lock.unlock()
                }
                return results.compactMap { $0 }.filter { $0.size > 0 }.sorted { $0.size > $1.size }
            }
            await self?.finishHogsRefresh(items)
        }
    }

    private func finishHogsRefresh(_ items: [HogItem]) {
        hogs = items
        hogsLoading = false
        syncCollectedHogSizes(items)
        if hogsQueued {
            let next = hogsQueuedURLs
            hogsQueued = false
            hogsQueuedURLs = []
            refreshHogs(affecting: next)
        }
    }

    /// 收集器里的占用大户是加入时拍下的独立节点,大小不会自己变。重新统计之后(比如清理了其中的一部分)
    /// 把新大小同步过去,否则收集器的标签和合计还显示旧数字
    func syncCollectedHogSizes(_ items: [HogItem]) {
        guard !collected.isEmpty else { return }
        // 统计结果只保留大于 0 的项:清空了(或已不存在)的占用大户不在 items 里,按 0 处理
        let home = FileManager.default.homeDirectoryForCurrentUser
        var sizes: [String: Int64] = [:]
        for d in HogCatalog.all { sizes[home.appendingPathComponent(d.path).standardizedFileURL.path] = 0 }
        for it in items { sizes[it.url.standardizedFileURL.path] = it.size }
        var changed = false
        for n in collected where n.parent == nil && n.isDir {
            if let s = sizes[collectedPath(for: n)], s != n.size {
                n.size = s
                changed = true
            }
        }
        if changed { objectWillChange.send() }
    }

    /// 把一个占用大户包装成节点,以便放进收集器 / 在 Finder 中显示
    func node(for item: HogItem) -> Node {
        Node(url: item.url, name: item.title, isDir: true, size: item.size)
    }
}

// MARK: - 列表

struct HogListView: View {
    @ObservedObject var vm: ViewModel
    /// 等用户确认要不要运行的清理命令
    @State private var confirmRun: HogItem?

    /// 可放进收集器的“可清理”项,去掉被其他项包含的(避免重复计算)
    private var safeItems: [HogItem] {
        let c = vm.hogs.filter { $0.def.level == .safe && $0.def.collectable }
        return c.filter { it in
            !c.contains { o in o.id != it.id && urlIsInside(it.url, of: o.url) }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            if vm.hogsLoading && vm.hogs.isEmpty {
                VStack(spacing: 10) {
                    ProgressView()
                    Text(tr("正在统计…", "Measuring…")).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if vm.hogs.isEmpty {
                Text(tr("没有发现常见的占用大户", "No common space hogs found"))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(vm.hogs) { item in
                            row(item)
                            Divider()
                        }
                    }
                }
                Text(tr("没有「完全磁盘访问权限」时,部分位置可能统计不到。",
                        "Some locations may be missing without Full Disk Access."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(6)
            }
        }
        .alert(tr("运行清理命令?", "Run this cleanup command?"),
               isPresented: Binding(get: { confirmRun != nil }, set: { if !$0 { confirmRun = nil } }),
               presenting: confirmRun) { item in
            Button(tr("运行", "Run"), role: .destructive) { vm.runHogCommand(item) }
            Button(tr("取消", "Cancel"), role: .cancel) {}
        } message: { item in
            Text(confirmMessage(item))
        }
        .sheet(item: $vm.hogRun) { run in
            HogCommandSheet(vm: vm, run: run)
        }
        // 切到这一页时 viewMode 的 didSet 已经开始统计了:这里再调用会被排队,整套位置(包括整个 ~/Library/Caches)要量两遍
        .onAppear { if vm.hogs.isEmpty && !vm.hogsLoading { vm.refreshHogs() } }
    }

    private func confirmMessage(_ item: HogItem) -> String {
        var m = (item.def.runCommand ?? "") + "\n\n" + item.desc
        if let w = item.commandWarning { m += "\n\n" + w }
        m += "\n\n" + tr("命令会在你的用户权限下运行,不使用管理员权限;运行中可以随时停止。",
                          "It runs with your own user permissions, never as administrator, and you can stop it any time.")
        return m
    }

    private var header: some View {
        let total = safeItems.reduce(Int64(0)) { $0 + $1.size }
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(tr("可安全清理合计", "Safe to clean in total")).font(.callout)
                Spacer()
                Text(formatSize(total)).font(.headline.monospacedDigit())
            }
            HStack {
                Button {
                    vm.collect(contentsOf: safeItems.map { vm.node(for: $0) })
                } label: {
                    Label(tr("全部「可清理」加入收集器", "Add all “safe” items to Collector"),
                          systemImage: "tray.and.arrow.down")
                }
                .disabled(safeItems.isEmpty)
                Spacer()
                Button {
                    vm.refreshHogs()
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .buttonStyle(.borderless)
                .disabled(vm.hogsLoading)
                .help(tr("重新统计", "Measure again"))
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    private func row(_ item: HogItem) -> some View {
        let node = vm.node(for: item)
        return HStack(alignment: .top, spacing: 8) {
            Image(systemName: item.def.level.icon)
                .foregroundStyle(item.def.level.color)
                .frame(width: 20)
                .padding(.top, 2)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(item.title).lineLimit(1)
                    Text(item.def.level.title)
                        .font(.caption2)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1)
                        .background(Capsule().fill(item.def.level.color.opacity(0.2)))
                        .foregroundStyle(item.def.level.color)
                }
                Text(item.desc)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if let cmd = item.def.command {
                    HStack(spacing: 6) {
                        Text(cmd)
                            .font(.caption.monospaced())
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(RoundedRectangle(cornerRadius: 4).fill(.quaternary))
                        Button {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(cmd, forType: .string)
                        } label: {
                            Image(systemName: "doc.on.doc")
                        }
                        .buttonStyle(.borderless)
                        .help(tr("复制命令", "Copy command"))
                        if item.def.runCommand != nil {
                            Button {
                                confirmRun = item
                            } label: {
                                Label(tr("运行…", "Run…"), systemImage: "play.fill").font(.caption)
                            }
                            .buttonStyle(.borderless)
                            .disabled(vm.hogRun?.running == true)
                            .help(tr("在 DiskLens 里运行这条命令(会先让你确认)", "Run this command inside DiskLens (asks for confirmation first)"))
                        }
                    }
                }
                if let warn = item.commandWarning {
                    Text(warn)
                        .font(.caption)
                        .foregroundStyle(appWarn)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 4)
            Text(formatSize(item.size))
                .font(.callout.monospacedDigit())
                .foregroundStyle(.secondary)
            Button { vm.reveal(node) } label: { Image(systemName: "magnifyingglass") }
                .buttonStyle(.borderless).help(tr("在 Finder 中显示", "Reveal in Finder"))
            if item.def.collectable {
                Button { vm.collect(node) } label: {
                    Image(systemName: vm.isCollected(node) ? "tray.full.fill" : "tray.and.arrow.down")
                }
                .buttonStyle(.borderless)
                .help(tr("加入收集器", "Add to Collector"))
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }
}
