import SwiftUI
import AppKit

// 在应用里运行占用大户页推荐的清理命令(brew cleanup、npm cache clean……)。
//
// 安全原则:
//  - 命令只来自 HogCatalog 里写死的 runCommand,不接受任何别处传来的命令字符串;
//  - 运行前必须在界面里确认,确认框里写明完整命令和警告;
//  - 需要交互确认的命令都用了非交互写法(如 docker system prune -f),标准输入接空设备,不会卡在提示上;
//  - 所有命令都不带 sudo,不会提权;运行中可以随时停止。

/// 在 GUI 应用里,PATH 只有 /usr/bin:/bin 这几个,找不到 Homebrew、Cargo 等装的工具,这里补上常见位置
enum ShellRunner {
    static var extraPath: String {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        return ["/opt/homebrew/bin", "/opt/homebrew/sbin", "/usr/local/bin", "/usr/local/sbin",
                home + "/.cargo/bin", home + "/go/bin", home + "/.local/bin", home + "/.bun/bin",
                "/Applications/Docker.app/Contents/Resources/bin", home + "/.docker/bin"].joined(separator: ":")
    }

    /// 持有正在运行的进程,以便从别的线程取消。取消发生在进程启动之前也算数
    final class Handle: @unchecked Sendable {
        private let lock = NSLock()
        private var process: Process?
        private(set) var cancelled = false

        func attach(_ p: Process) {
            lock.lock(); defer { lock.unlock() }
            process = p
            if cancelled, p.isRunning { p.terminate() }
        }

        func cancel() {
            lock.lock(); defer { lock.unlock() }
            cancelled = true
            if let p = process, p.isRunning { p.terminate() }
        }
    }

    /// 阻塞地运行一条命令(用登录 shell,这样能读到用户的 PATH),把合并后的输出一段一段交给 `onOutput`(在后台线程调用)。
    /// 返回退出码;启动失败返回 -1;被取消返回 -2
    static func run(_ command: String, handle: Handle, onOutput: @escaping @Sendable (String) -> Void) -> Int32 {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/zsh")
        p.arguments = ["-l", "-c", command]
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = extraPath + ":" + (env["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin")
        env["NO_COLOR"] = "1"
        p.environment = env
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = pipe
        p.standardInput = FileHandle.nullDevice      // 命令想提问时直接读到 EOF,不会一直等
        pipe.fileHandleForReading.readabilityHandler = { h in
            let d = h.availableData
            if !d.isEmpty { onOutput(String(decoding: d, as: UTF8.self)) }
        }
        do { try p.run() } catch {
            pipe.fileHandleForReading.readabilityHandler = nil
            onOutput("\(error.localizedDescription)\n")
            return -1
        }
        handle.attach(p)
        p.waitUntilExit()
        pipe.fileHandleForReading.readabilityHandler = nil
        let rest = pipe.fileHandleForReading.readDataToEndOfFile()
        if !rest.isEmpty { onOutput(String(decoding: rest, as: UTF8.self)) }
        return handle.cancelled ? -2 : p.terminationStatus
    }
}

/// 让后台线程里的回调能弱引用地回到 HogCommandRun(窗口关掉后它就可以释放)
final class WeakRun: @unchecked Sendable {
    weak var value: HogCommandRun?
    init(_ v: HogCommandRun) { value = v }
}

/// 一次清理命令的运行:输出、状态、清理前的大小
@MainActor
final class HogCommandRun: ObservableObject, Identifiable {
    let item: HogItem
    let command: String
    let sizeBefore: Int64
    @Published var output = ""
    @Published var status: Int32?        // nil = 还在运行
    private let handle = ShellRunner.Handle()
    /// 输出只留最后这么多字符,免得某些命令刷屏占内存
    static let maxOutput = 200_000

    nonisolated var id: ObjectIdentifier { ObjectIdentifier(self) }
    var running: Bool { status == nil }

    init(item: HogItem, command: String) {
        self.item = item
        self.command = command
        self.sizeBefore = item.size
    }

    func start(onFinish: @escaping @MainActor () -> Void) {
        let handle = self.handle
        let command = self.command
        let me = WeakRun(self)
        Task.detached(priority: .utility) {
            let code = await runBlocking(qos: .utility) {
                ShellRunner.run(command, handle: handle) { chunk in
                    Task { @MainActor in me.value?.append(chunk) }
                }
            }
            await me.value?.finish(code, onFinish)
        }
    }

    func cancel() { handle.cancel() }

    private func append(_ s: String) {
        output += s
        if output.count > Self.maxOutput { output = String(output.suffix(Self.maxOutput)) }
    }

    private func finish(_ code: Int32, _ onFinish: @MainActor () -> Void) {
        status = code
        onFinish()
    }
}

extension ViewModel {
    /// 运行一个占用大户的清理命令(调用前界面已经让用户确认过)。同时只能有一个在运行
    func runHogCommand(_ item: HogItem) {
        guard hogRun?.running != true, let cmd = item.def.runCommand else { return }
        let run = HogCommandRun(item: item, command: cmd)
        hogRun = run
        run.start { [weak self] in
            // 清理完了:重新统计这一项(和包含它的位置),让列表显示新的大小
            self?.refreshHogs(affecting: [item.url])
        }
    }
}

// MARK: - 运行窗口

struct HogCommandSheet: View {
    @ObservedObject var vm: ViewModel
    @ObservedObject var run: HogCommandRun

    /// 重新统计后这一项现在的大小;已经清空(列表里没有了)就是 0
    private var sizeNow: Int64? {
        guard !run.running, !vm.hogsLoading else { return nil }
        return vm.hogs.first(where: { $0.id == run.item.id })?.size ?? 0
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(run.item.title).font(.headline)
            Text(run.command)
                .font(.caption.monospaced())
                .padding(.horizontal, 6).padding(.vertical, 2)
                .background(RoundedRectangle(cornerRadius: 4).fill(.quaternary))
                .textSelection(.enabled)

            ScrollViewReader { proxy in
                ScrollView {
                    Text(run.output.isEmpty
                         ? (run.running ? tr("正在运行…", "Running…") : tr("(没有输出)", "(no output)"))
                         : run.output)
                        .font(.caption.monospaced())
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                        .id("end")
                }
                .frame(height: 220)
                .background(RoundedRectangle(cornerRadius: 6).fill(Color.secondary.opacity(0.08)))
                .onChange(of: run.output) { _ in proxy.scrollTo("end", anchor: .bottom) }
            }

            HStack(spacing: 8) {
                if run.running {
                    ProgressView().controlSize(.small)
                    Text(tr("运行中,可以随时停止", "Running — you can stop it any time"))
                        .foregroundStyle(.secondary)
                } else if run.status == -2 {
                    Image(systemName: "stop.circle").foregroundStyle(appWarn)
                    Text(tr("已停止", "Stopped"))
                } else if run.status == 0 {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                    Text(result)
                } else {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(appWarn)
                    Text(failure)
                }
                Spacer()
                if run.running {
                    Button(tr("停止", "Stop")) { run.cancel() }
                } else {
                    Button(tr("完成", "Done")) { vm.hogRun = nil }
                        .keyboardShortcut(.defaultAction)
                }
            }
            .font(.callout)
        }
        .padding(16)
        .frame(width: 520)
        .interactiveDismissDisabled(run.running)
    }

    private var result: String {
        guard let now = sizeNow else { return tr("完成,正在重新统计大小…", "Done — measuring the new size…") }
        let freed = run.sizeBefore - now
        return freed > 0
            ? tr("完成:\(formatSize(run.sizeBefore)) → \(formatSize(now)),释放了约 \(formatSize(freed))",
                 "Done: \(formatSize(run.sizeBefore)) → \(formatSize(now)), freed about \(formatSize(freed))")
            : tr("完成,大小没有明显变化(\(formatSize(now)))。",
                 "Done — the size didn't change much (\(formatSize(now))).")
    }

    private var failure: String {
        let code = run.status ?? 0
        if code == 127 {
            return tr("找不到这个命令:这个工具可能没安装,或不在 DiskLens 能找到的位置。",
                      "Command not found: the tool may not be installed or isn't somewhere DiskLens can find it.")
        }
        return tr("命令失败(退出码 \(code)),请看上面的输出。", "The command failed (exit code \(code)); see the output above.")
    }
}
