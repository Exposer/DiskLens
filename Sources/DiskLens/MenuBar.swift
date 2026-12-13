import SwiftUI
import AppKit
import ServiceManagement

// 菜单栏图标:显示可用空间、快速查看容量、打开主窗口。
// 关掉主窗口不会退出 DiskLens(窗口只是被隐藏),所以磁盘监控和菜单栏图标会继续工作;
// 要退出,请用菜单栏图标里的「退出 DiskLens」或 ⌘Q。

/// 菜单栏上用的短格式大小,例如 38 GB / 1.2 TB。
/// 小于 1 GB 时以前会显示成 "0 GB"(0.4 GB 四舍五入也是 0),现在改用 MB / KB
func compactSize(_ bytes: Int64) -> String {
    if bytes <= 0 { return "0 KB" }
    let b = Double(bytes)
    // 999.5 GB 起显示 "1.0 TB",不是 "1000 GB"(和下面 MB → GB 的进位同理)
    if b >= 999.5e9 { return String(format: "%.1f TB", b / 1e12) }
    if b >= 1e9 { return String(format: "%.0f GB", b / 1e9) }
    let mb = b / 1e6
    if mb >= 999.5 { return String(format: "%.0f GB", b / 1e9) } // 999.6 MB 显示 "1 GB",不是 "1000 MB"
    if mb >= 1 { return String(format: "%.0f MB", mb) }
    return String(format: "%.0f KB", b / 1e3)
}

// MARK: - AppDelegate:关窗口不退出,点 Dock 图标恢复窗口

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    static weak var shared: AppDelegate?
    private(set) var mainWindow: NSWindow?
    /// 主窗口的 ViewModel(由 RootView 登记),窗口隐藏一段时间后用来释放内存
    weak var viewModel: ViewModel?
    private var trimTimer: Timer?
    /// 窗口隐藏多久后释放扫描结果的内存
    private static let trimDelay: TimeInterval = 180

    /// 窗口隐藏 / 关闭后开始计时,到点释放扫描树的内存(窗口期间又显示了就不释放)。
    /// 定时扫描在窗口隐藏时完成,也要调用它:关窗口时那次计时早就过期了
    func scheduleTrim() {
        trimTimer?.invalidate()
        let t = Timer.scheduledTimer(withTimeInterval: Self.trimDelay, repeats: false) { [weak self] _ in
            Task { @MainActor in
                guard let self, let w = self.mainWindow else { return }
                // 期间窗口又被打开了,或者最小化在 Dock 里(随时会还原),都不释放
                guard !w.isVisible || self.isQuiet, !w.isMiniaturized else { return }
                self.viewModel?.releaseMemory()
            }
        }
        t.tolerance = 30
        trimTimer = t
    }

    /// 这次是不是开机(登录)时自动启动的:true 时不弹窗口,只在菜单栏里待着
    private var hideOnLaunch = false

    override init() {
        super.init()
        AppDelegate.shared = self
        // 设置里切换“仅在菜单栏显示”或“菜单栏图标”时,马上更新 Dock 图标
        NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification,
                                               object: nil, queue: .main) { [weak self] _ in
            self?.applyPolicy()
        }
    }

    /// 纯菜单栏模式:没有窗口显示时隐藏 Dock 图标(.accessory),打开窗口时恢复(.regular),
    /// 这样窗口能正常获得焦点、使用 ⌘ 快捷键和 ⌘Tab。菜单栏图标被关掉时不进入此模式,否则就没有入口了。
    func applyPolicy() {
        let d = UserDefaults.standard
        let menuBarOn = d.object(forKey: "showMenuBar") as? Bool ?? true
        let menuBarOnly = menuBarOn && d.bool(forKey: "menuBarOnly")
        // 最小化到 Dock 的窗口也算“有窗口”,否则 Dock 图标消失后就没法还原它了
        let windowUp = (mainWindow?.isVisible == true && !isQuiet) || mainWindow?.isMiniaturized == true
        // 开机安静启动、窗口还没被打开过:一直保持没有 Dock 图标(showMainWindow 会恢复)。
        // 以前这里只看「仅在菜单栏显示」:任何一次偏好写入(空间不足通知记下的时间、窗口位置自动保存……)
        // 都会触发这里,把 Dock 图标又变了回来,而窗口仍然是隐藏的
        // 菜单栏图标被关掉时不行:那样就没有任何入口了
        let quietLaunch = menuBarOn && (hideOnLaunch || isQuiet)
        let want: NSApplication.ActivationPolicy = ((menuBarOnly || quietLaunch) && !windowUp) ? .accessory : .regular
        if NSApp.activationPolicy() != want {
            NSApp.setActivationPolicy(want)
        }
    }

    /// 是否由“登录时自动打开”启动的(必须在 applicationDidFinishLaunching 里读取)
    private static var wasLaunchedAtLogin: Bool {
        let event = NSAppleEventManager.shared().currentAppleEvent
        return event?.eventID == kAEOpenApplication
            && event?.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.servicesProvider = self       // Finder 右键「服务」
        NSUpdateDynamicServices()
        let d = UserDefaults.standard
        let menuBarOn = d.object(forKey: "showMenuBar") as? Bool ?? true
        let wantsWindow = d.bool(forKey: "loginShowWindow")
        // 开机自动启动 → 不弹窗口、不在 Dock 里跳。但如果菜单栏图标被关掉了,就没有入口可以打开窗口,此时照常显示。
        if Self.wasLaunchedAtLogin && menuBarOn && !wantsWindow {
            hideOnLaunch = true
            NSApp.setActivationPolicy(.accessory)
        } else {
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    // MARK: 从 Finder 打开文件夹(拖到 Dock 图标上、「打开方式」、右键「服务」)

    /// 还没有窗口 / ViewModel(App 正在启动)时先记下,RootView 准备好之后再交付
    private var pendingFolder: URL?

    func application(_ application: NSApplication, open urls: [URL]) {
        openFolders(urls)
    }

    /// Finder 右键 →「服务」→「用 DiskLens 扫描」(见 Info.plist 的 NSServices)
    @objc func scanFolders(_ pboard: NSPasteboard, userData: String,
                           error: AutoreleasingUnsafeMutablePointer<NSString>) {
        let urls = pboard.readObjects(forClasses: [NSURL.self],
                                      options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        guard FolderOpening.firstFolder(in: urls) != nil else {
            error.pointee = tr("DiskLens 只能扫描文件夹。", "DiskLens can only scan folders.") as NSString
            return
        }
        openFolders(urls)
    }

    /// 选了多个时只扫描第一个文件夹(一次只能扫描一个位置)
    func openFolders(_ urls: [URL]) {
        guard let dir = FolderOpening.firstFolder(in: urls) else { return }
        pendingFolder = dir
        showMainWindow()
        deliverPendingFolder()
    }

    func deliverPendingFolder() {
        guard let dir = pendingFolder, let vm = viewModel else { return }
        pendingFolder = nil
        Task { @MainActor in vm.scan(dir) }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showMainWindow()
        return false
    }

    /// 记住主窗口,并让“关闭”变成“隐藏”(窗口和里面的扫描结果都保留着)
    func adopt(_ window: NSWindow) {
        guard mainWindow !== window else { return }
        mainWindow = window
        window.delegate = self
        window.isReleasedWhenClosed = false
        if hideOnLaunch {
            hideOnLaunch = false
            hideQuietly(window)
            // SwiftUI 可能在这之后才把窗口显示出来,所以窗口现在先设成完全透明、不响应鼠标,
            // 即使它被显示了,用户也看不到、点不到;showMainWindow() 会恢复。
            for delay in [0.2, 0.6, 1.5] {
                DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                    guard let self, self.isQuiet else { return }
                    window.orderOut(nil)
                }
            }
            scheduleTrim()
        }
    }

    private var isQuiet = false

    private func hideQuietly(_ window: NSWindow) {
        isQuiet = true
        window.alphaValue = 0
        window.ignoresMouseEvents = true
        window.orderOut(nil)
    }

    /// 窗口不管用什么方式重新出现(「窗口」菜单、Dock、系统切换……),只要成了主窗口,
    /// 就取消待执行的内存释放,并把已释放的扫描结果从缓存载回来。
    /// 以前只有 showMainWindow() 会恢复,从别的途径显示窗口会看到空白界面。
    func windowDidBecomeKey(_ notification: Notification) {
        guard !isQuiet else { return }       // 开机安静启动时窗口是透明的,不算用户打开
        trimTimer?.invalidate()
        MainActor.assumeIsolated { viewModel?.restoreIfReleased() }
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        sender.orderOut(nil)
        // 窗口收起之后,纯菜单栏模式下把 Dock 图标藏起来
        DispatchQueue.main.async { [weak self] in self?.applyPolicy() }
        scheduleTrim()
        return false
    }

    func showMainWindow() {
        // 开机启动时用的是“无 Dock 图标”模式,打开窗口时恢复成普通应用
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        trimTimer?.invalidate()
        MainActor.assumeIsolated { viewModel?.restoreIfReleased() }
        guard let w = mainWindow else { return }
        isQuiet = false
        w.alphaValue = 1
        w.ignoresMouseEvents = false
        if w.isMiniaturized { w.deminiaturize(nil) }
        w.makeKeyAndOrderFront(nil)
    }
}

/// 取出 SwiftUI 窗口背后的 NSWindow
struct WindowAccessor: NSViewRepresentable {
    let onWindow: (NSWindow) -> Void

    func makeNSView(context: Context) -> NSView {
        let v = NSView()
        DispatchQueue.main.async {
            if let w = v.window { onWindow(w) }
        }
        return v
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        DispatchQueue.main.async {
            if let w = nsView.window { onWindow(w) }
        }
    }
}

// MARK: - 开机自动启动

enum LaunchAtLogin {
    /// 只有打包成 .app 才能注册为登录项
    static var available: Bool { Notifier.available }

    static var isEnabled: Bool {
        SMAppService.mainApp.status == .enabled
    }

    /// 返回 nil 表示成功;失败时返回系统给的原因,由界面显示出来
    /// (以前只写进日志,用户看到的只是开关自己弹了回去)
    @discardableResult
    static func set(_ on: Bool) -> String? {
        guard available else { return nil }
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            return nil
        } catch {
            NSLog("DiskLens: launch at login failed: \(error.localizedDescription)")
            return error.localizedDescription
        }
    }
}

// MARK: - 菜单栏图标本身

struct MenuBarLabel: View {
    @ObservedObject var monitor: DiskMonitor
    @AppStorage("menuBarShowText") private var showText = true

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: monitor.lowSpace != nil ? "exclamationmark.triangle.fill" : "internaldrive")
            if showText, let u = monitor.usage {
                Text(compactSize(u.available))
            }
        }
        // 窗口被隐藏(比如开机自动启动)时,菜单栏图标是最先出现的界面,监控从这里也要能启动
        .onAppear { monitor.start() }
    }
}

// MARK: - 点开菜单栏图标后的面板

struct MenuBarContent: View {
    @ObservedObject var monitor: DiskMonitor
    @AppStorage("menuBarShowText") private var showText = true
    @AppStorage("showMenuBar") private var showMenuBar = true
    @AppStorage("loginShowWindow") private var loginShowWindow = false
    @AppStorage("menuBarOnly") private var menuBarOnly = false
    @State private var launchAtLogin = LaunchAtLogin.isEnabled
    @State private var loginError: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let u = monitor.usage {
                capacity(u)
            } else {
                Text(tr("无法读取磁盘容量", "Unable to read disk capacity"))
                    .foregroundStyle(.secondary)
            }

            if monitor.lowSpace != nil {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(appBad)
                    Text(tr("磁盘空间不足", "Disk space is running low"))
                        .font(.callout.weight(.medium))
                }
            }

            Divider()

            Button {
                AppDelegate.shared?.showMainWindow()
            } label: {
                Label(tr("打开 DiskLens 窗口", "Open DiskLens Window"), systemImage: "macwindow")
            }
            .buttonStyle(.plain)

            HStack {
                LowSpaceMenu(monitor: monitor)
                Spacer()
            }

            Toggle(tr("菜单栏里显示可用空间", "Show available space in the menu bar"), isOn: $showText)
                .toggleStyle(.checkbox)
                .font(.callout)

            Toggle(tr("仅在菜单栏显示(隐藏 Dock 图标)", "Menu bar only (hide the Dock icon)"), isOn: $menuBarOnly)
                .toggleStyle(.checkbox)
                .font(.callout)
                .help(tr("窗口关闭时 Dock 里不显示 DiskLens;打开窗口时 Dock 图标会暂时出现,窗口才能正常使用 ⌘ 快捷键",
                         "DiskLens disappears from the Dock while its window is closed. The Dock icon comes back while the window is open so it works normally with ⌘ shortcuts."))

            Toggle(tr("开机时自动启动", "Launch at login"), isOn: Binding(
                get: { launchAtLogin },
                set: { on in
                    loginError = LaunchAtLogin.set(on)
                    launchAtLogin = LaunchAtLogin.isEnabled
                })
            )
            .toggleStyle(.checkbox)
            .font(.callout)
            .disabled(!LaunchAtLogin.available)
            .help(LaunchAtLogin.available
                  ? tr("登录 Mac 后自动在菜单栏启动 DiskLens", "Start DiskLens in the menu bar when you log in")
                  : tr("只有打包后的 DiskLens.app 才能设置开机启动", "Only the packaged DiskLens.app can launch at login"))

            if let e = loginError {
                Text(tr("设置开机启动失败:\(e)。可以到「系统设置 → 通用 → 登录项」里手动添加。",
                        "Couldn't change launch at login: \(e). You can add DiskLens manually in System Settings → General → Login Items."))
                    .font(.caption)
                    .foregroundStyle(appBad)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Toggle(tr("开机启动时显示窗口", "Show the window when launched at login"), isOn: $loginShowWindow)
                .toggleStyle(.checkbox)
                .font(.callout)
                .disabled(!LaunchAtLogin.available)
                .help(tr("默认只在菜单栏里安静地启动,不弹出窗口", "By default DiskLens starts quietly in the menu bar without opening a window"))

            Divider()

            Button {
                NSApp.terminate(nil)
            } label: {
                Label(tr("退出 DiskLens", "Quit DiskLens"), systemImage: "power")
            }
            .buttonStyle(.plain)
            .keyboardShortcut("q")
        }
        .padding(14)
        .frame(width: 320)
        .onAppear {
            monitor.check()
            launchAtLogin = LaunchAtLogin.isEnabled
        }
    }

    private func capacity(_ u: VolumeUsage) -> some View {
        let total = Double(max(u.total, 1))
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(formatSize(u.available))
                    .font(.title2.monospacedDigit().weight(.semibold))
                Text(tr("可用 / 共 \(formatSize(u.total))", "available of \(formatSize(u.total))"))
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.secondary.opacity(0.25))
                    HStack(spacing: 0) {
                        Rectangle().fill(tc(0.58, 0.6, 0.85))
                            .frame(width: g.size.width * CGFloat(Double(u.used) / total))
                        Rectangle().fill(tc(0.10, 0.65, 0.95))
                            .frame(width: g.size.width * CGFloat(Double(u.purgeable) / total))
                        Spacer(minLength: 0)
                    }
                    .clipShape(Capsule())
                }
            }
            .frame(height: 10)
            HStack(spacing: 12) {
                legend(tc(0.58, 0.6, 0.85), tr("已用", "Used"), u.used)
                legend(tc(0.10, 0.65, 0.95), tr("可清除", "Purgeable"), u.purgeable)
                legend(Color.secondary.opacity(0.4), tr("空闲", "Free"), u.free)
            }
        }
    }

    private func legend(_ color: Color, _ title: String, _ bytes: Int64) -> some View {
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 8, height: 8)
            Text("\(title) \(formatSize(bytes))")
                .font(.caption.monospacedDigit())
        }
    }
}
