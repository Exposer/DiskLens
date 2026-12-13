import SwiftUI
import AppKit

// 定时扫描:DiskLens 运行期间(包括只留在菜单栏的时候),每天或每周自动扫描一次上次扫描的目录,
// 结果照常存成快照,之后可以在「对比扫描」里看变化。
//
// 自动扫描会清掉收集器和当前视图,所以只在“没有未处理的工作”时才开始(见 canRunScheduledScan)。

enum ScanSchedule: String, CaseIterable, Identifiable {
    case off, daily, weekly
    var id: String { rawValue }

    var title: String {
        switch self {
        case .off: return tr("关闭定时扫描", "Off")
        case .daily: return tr("每天扫描一次", "Scan daily")
        case .weekly: return tr("每周扫描一次", "Scan weekly")
        }
    }

    var interval: TimeInterval? {
        switch self {
        case .off: return nil
        case .daily: return 86400
        case .weekly: return 7 * 86400
        }
    }

    /// 现在该不该扫了。上次时间在未来(系统时间被改过)也算到期,免得一直不扫
    func isDue(last: Date?, now: Date) -> Bool {
        guard let interval else { return false }
        guard let last else { return true }
        return last > now || now.timeIntervalSince(last) >= interval
    }
}

extension Prefs {
    static var scanSchedule: ScanSchedule = {
        if let s = UserDefaults.standard.string(forKey: "scanSchedule"), let r = ScanSchedule(rawValue: s) { return r }
        return .off
    }() {
        didSet {
            UserDefaults.standard.set(scanSchedule.rawValue, forKey: "scanSchedule")
            // 刚打开时从现在开始计时,不要马上来一次整盘扫描
            if scanSchedule != .off && oldValue == .off { lastScheduledScan = Date() }
        }
    }

    static var lastScheduledScan: Date? = {
        let t = UserDefaults.standard.double(forKey: "lastScheduledScan")
        return t > 0 ? Date(timeIntervalSince1970: t) : nil
    }() {
        didSet {
            UserDefaults.standard.set(lastScheduledScan?.timeIntervalSince1970 ?? 0, forKey: "lastScheduledScan")
        }
    }
}

extension ViewModel {
    /// 能不能自动开始一次扫描:没有正在做的事、没有会被扫描清掉的东西、用户当前没在用 DiskLens、不在低电量模式
    var canRunScheduledScan: Bool {
        !scanning && dupState != .running && !hogsLoading && !appsLoading
            && collected.isEmpty && pendingTrash == nil && !showDiff && dragNode == nil
            && !NSApplication.shared.isActive
            && !ProcessInfo.processInfo.isLowPowerModeEnabled
    }

    /// 定时器每隔几分钟调用一次:到期且条件允许就扫描上次扫描的目录
    func runScheduledScanIfDue(now: Date = Date()) {
        let schedule = Prefs.scanSchedule
        guard schedule.isDue(last: Prefs.lastScheduledScan, now: now), canRunScheduledScan,
              FileManager.default.fileExists(atPath: target.path) else { return }
        // 时间戳要等这次扫描真正结束再写(见 notifyScheduledScanFinished)。
        // 写在开头的话,扫描还没跑完就被手动扫描取代,这一天/这一周就不会再试。
        scan(target)
        scheduledScanRunning = true      // 必须在 scan() 之后设置:scan() 开头会把它清掉(手动扫描不发通知)
    }

    /// 定时扫描完成后,DiskLens 在后台时发一条系统通知
    func notifyScheduledScanFinished() {
        guard scheduledScanRunning else { return }
        scheduledScanRunning = false
        Prefs.lastScheduledScan = Date()
        // 窗口一直隐藏时,新扫描出来的整棵树不能一直占着内存:重新开始释放计时(窗口可见时计时到点也不会释放)
        AppDelegate.shared?.scheduleTrim()
        guard !NSApplication.shared.isActive, let root else { return }
        var body = tr("\(root.displayName) 共 \(formatSize(root.size))",
                      "\(root.displayName): \(formatSize(root.size)) in total")
        if let d = scanDelta {
            let diff = d.newSize - d.prevSize
            body += tr(",比上次\(diff >= 0 ? "多" : "少") \(formatSize(abs(diff)))",
                       " (\(diff >= 0 ? "+" : "−")\(formatSize(abs(diff))) since the last scan)")
        }
        Notifier.post(title: tr("定时扫描完成", "Scheduled scan finished"), body: body,
                      identifier: "disklens.scheduledscan")
    }
}
