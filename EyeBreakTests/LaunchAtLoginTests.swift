import AppKit
import ServiceManagement
import Testing
@testable import EyeBreak

@MainActor
struct LaunchAtLoginTests {
    private final class Service: LoginItemService {
        var status: SMAppService.Status = .notRegistered
        var nextStatus: SMAppService.Status = .enabled
        var registrationCount = 0

        func register() throws {
            registrationCount += 1
            status = nextStatus
            if status == .requiresApproval { throw CocoaError(.userCancelled) }
        }

        func unregister() throws { status = .notRegistered }
    }

    @Test("待批准和撤销授权时开关保持关闭，返回后读到批准状态，不重复注册")
    func approvalIsNotEnabled() {
        let service = Service()
        service.nextStatus = .requiresApproval
        let item = LaunchAtLogin(service: service)
        item.setEnabled(true)
        #expect(!item.isEnabled && item.needsApproval && !item.failed)
        service.status = .enabled
        item.refresh()
        #expect(item.isEnabled && !item.needsApproval)
        item.setEnabled(true)
        #expect(service.registrationCount == 1)
        service.status = .requiresApproval
        item.refresh()
        #expect(!item.isEnabled && item.needsApproval)
        item.setEnabled(false)
        #expect(!item.isEnabled && !item.needsApproval)
    }

    @Test("注册返回后按系统状态确认，失败可以重试")
    func verifyAfterRegistration() {
        let service = Service()
        service.nextStatus = .notRegistered
        let item = LaunchAtLogin(service: service)
        item.setEnabled(true)
        #expect(!item.isEnabled && item.failed)
        service.nextStatus = .enabled
        item.setEnabled(true)
        #expect(item.isEnabled && !item.failed)
        item.setEnabled(false)
        #expect(!item.isEnabled && !item.failed)
    }

    @Test("登录项仅在 App Intents 后台清理时继续运行，放行手动退出、更新和注销")
    func quitRequests() {
        let service = Service()
        service.status = .enabled
        let item = LaunchAtLogin(service: service)
        let quit = NSAppleEventDescriptor(
            eventClass: AEEventClass(kCoreEventClass), eventID: AEEventID(kAEQuitApplication),
            targetDescriptor: nil, returnID: AEReturnID(kAutoGenerateReturnID), transactionID: AETransactionID(kAnyTransactionID)
        )
        #expect(!item.shouldKeepRunning(for: nil))
        #expect(!item.shouldKeepRunning(for: quit, senderPath: { _ in nil }))
        #expect(!item.shouldKeepRunning(for: quit, senderPath: { _ in "/Applications/Updater.app/Contents/MacOS/Updater" }))
        #expect(!item.shouldKeepRunning(for: quit, senderPath: { _ in "/tmp/linkd" }))
        #expect(item.shouldKeepRunning(for: quit, senderPath: { _ in "/usr/libexec/linkd" }))
        service.status = .notRegistered
        #expect(!item.shouldKeepRunning(for: quit, senderPath: { _ in "/usr/libexec/linkd" }))
        service.status = .enabled
        quit.setParam(NSAppleEventDescriptor(typeCode: OSType(kAEReallyLogOut)), forKeyword: AEKeyword(kAEQuitReason))
        #expect(!item.shouldKeepRunning(for: quit, senderPath: { _ in "/usr/libexec/linkd" }))
    }
}
