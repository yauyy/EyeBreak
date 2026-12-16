import AppKit
import Combine
import ServiceManagement
import os

@MainActor
protocol LoginItemService: AnyObject {
    var status: SMAppService.Status { get }
    func register() throws
    func unregister() throws
}

extension SMAppService: LoginItemService {}

/// 将主应用注册为登录项。系统批准后才显示为开启。
@MainActor
final class LaunchAtLogin: ObservableObject {
    @Published private var status: SMAppService.Status = .notRegistered
    @Published private(set) var failed = false
    var isEnabled: Bool { status == .enabled }
    var needsApproval: Bool { status == .requiresApproval }

    private let service: any LoginItemService
    private let logger = Logger(subsystem: "EyeBreak", category: "login-item")

    init(refreshesSystemStatus: Bool = true, service: any LoginItemService = SMAppService.mainApp) {
        self.service = service
        // 截图宿主跳过系统状态读取，避免本机登录项设置影响固定画面。
        if refreshesSystemStatus { refresh() }
    }

    func refresh() {
        let current = service.status
        if status != current {
            status = current
            failed = false
        }
    }

    func setEnabled(_ enabled: Bool) {
        refresh()
        if enabled && needsApproval {
            openLoginItemsSettings()
            return
        }
        guard enabled != isEnabled || (!enabled && needsApproval) else { return }
        do {
            if enabled {
                try service.register()
            } else {
                try service.unregister()
            }
        } catch {
            logger.error("Login item update failed: \(error.localizedDescription)")
        }
        // 已经注册、用户尚未批准等情况都可能抛错，以操作后的系统状态为准。
        refresh()
        failed = enabled ? !isEnabled && !needsApproval : status != .notRegistered
    }

    func openLoginItemsSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }

    /// 登录启动和快捷指令可能共用一个进程。linkd 结束后台任务后会发出普通 quit，
    /// 但已启用的登录项还要继续提供菜单栏、计时及事项提醒。
    func shouldKeepRunning(
        for event: NSAppleEventDescriptor?,
        senderPath: (NSAppleEventDescriptor) -> String? = LaunchAtLogin.senderPath
    ) -> Bool {
        guard let event,
              event.eventClass == AEEventClass(kCoreEventClass), event.eventID == AEEventID(kAEQuitApplication),
              event.paramDescriptor(forKeyword: AEKeyword(kAEQuitReason)) == nil else { return false }
        return senderPath(event) == "/usr/libexec/linkd" && service.status == .enabled
    }

    private nonisolated static func senderPath(_ event: NSAppleEventDescriptor) -> String? {
        guard let pid = event.attributeDescriptor(forKeyword: AEKeyword(keySenderPIDAttr))?.int32Value,
              pid > 0 else { return nil }
        var path = [UInt8](repeating: 0, count: Int(MAXPATHLEN) * 4)
        guard proc_pidpath(pid, &path, UInt32(path.count)) > 0 else { return nil }
        return String(decoding: path.prefix { $0 != 0 }, as: UTF8.self)
    }
}
