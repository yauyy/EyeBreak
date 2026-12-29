import AppKit
import SwiftUI
import Testing
@testable import EyeBreak

@MainActor
private final class LifecycleReminder: ReminderDelivering {
    func deliverReminder(restDuration: TimeInterval) {}
    func cancelPendingReminders() {}
    func playBreakComplete() {}
}

@MainActor
private final class LifecycleClock {
    var now = Date(timeIntervalSince1970: 1_791_799_200)
}

@MainActor
@Suite(.serialized)
struct BreakPanelLifecycleTests {
    private func withReminderPanel(
        menuBarOnly: Bool = false,
        _ check: @MainActor (EyeBreakModel, LifecycleClock, UserDefaults, NSPanel) async throws -> Void
    ) async throws {
        try #require(NSScreen.main != nil, "面板生命周期测试需要可用的图形会话")
        let suiteName = "EyeBreak.BreakPanelLifecycleTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        if menuBarOnly { defaults.set(false, forKey: EyeBreakConfig.showBreakCountdownPanelKey) }
        let clock = LifecycleClock()
        let model = EyeBreakModel(
            workInterval: 1200, restDuration: 20, reminder: LifecycleReminder(),
            now: { clock.now }, idleTime: { 0 }, isInMeeting: { false },
            isFullscreen: { false }, isWorkTime: { true },
            exerciseIndex: -1, usesSystemTimer: false
        )
        defer { model.shutdown() }
        let stats = TomatoStats(defaults: defaults, now: { clock.now })
        let existingWindows = Set(NSApplication.shared.windows.map(ObjectIdentifier.init))
        let controller = BreakPanelController(model: model, stats: stats, defaults: defaults)
        model.start()
        clock.now += 1200
        model.tick()
        #expect(model.phase == .awaitingBreak)
        let panel = try #require(NSApp.windows.compactMap { $0 as? NSPanel }.first {
            !existingWindows.contains(ObjectIdentifier($0))
                && $0.contentView is NSHostingView<BreakPanelView>
        })
        defer {
            // 即使断言提前抛错也关闭真实窗口，避免影响后续界面与 CPU 基准。
            panel.orderOut(nil)
            panel.contentView = nil
            panel.close()
            withExtendedLifetime(controller) {}
        }
        #expect(panel.isVisible)
        try await check(model, clock, defaults, panel)
    }

    @Test("关闭弹窗后只在菜单栏倒计时，休息中切换不重置时间，完成后照常庆祝")
    func menuBarOnlyCountdown() async throws {
        try await withReminderPanel(menuBarOnly: true) { model, clock, defaults, panel in
            let host = try #require(panel.contentView)
            let label = NSHostingView(rootView: MenuBarLabel(model: model).defaultAppStorage(defaults))
            let iconWidth = label.fittingSize.width
            model.startBreak()
            #expect(!panel.isVisible)
            #expect(model.phase == .resting)
            let menuOnly = try await waitForUpdate(panel: panel) {
                label.fittingSize.width > iconWidth && firstRing(in: host) == nil
            }
            #expect(menuOnly)

            clock.now += 5
            model.tick()
            defaults.set(true, forKey: EyeBreakConfig.showBreakCountdownPanelKey)
            let reopened = try await waitForUpdate(panel: panel) {
                panel.isVisible && firstRing(in: host) != nil && label.fittingSize.width == iconWidth
            }
            #expect(reopened)
            #expect(model.remainingSeconds == 15)
            defaults.set(false, forKey: EyeBreakConfig.showBreakCountdownPanelKey)
            let hidden = try await waitForUpdate(panel: panel) {
                !panel.isVisible && firstRing(in: host) == nil && label.fittingSize.width > iconWidth
            }
            #expect(hidden)
            #expect(model.remainingSeconds == 15)

            clock.now += 15
            model.tick()
            #expect(model.phase == .working)
            #expect(panel.isVisible)
            let restored = try await waitForUpdate(panel: panel) { label.fittingSize.width == iconWidth }
            #expect(restored)
            #expect(!defaults.bool(forKey: EyeBreakConfig.showMenuBarTimeKey))
        }
    }

    @Test("真实提醒面板提前结束休息后卸载倒计时，再次显示创建新内容")
    func skippedRestUnloadsCountdown() async throws {
        try await withReminderPanel { model, clock, _, panel in
            let host = try #require(panel.contentView)
            model.startBreak()
            #expect(model.phase == .resting)
            let rendered = try await waitForUpdate(panel: panel) { firstRing(in: host) != nil }
            try #require(rendered, "休息倒计时未在真实面板中创建")
            weak let restingRing = firstRing(in: host)
            try #require(restingRing != nil)

            model.skipBreak()
            #expect(model.phase == .working)
            // SwiftUI 可先拆下外层容器，下一轮主循环再释放里面的原生圆环。两步都完成才算卸载。
            let unloaded = try await waitForUpdate(panel: panel) {
                !panel.isVisible && firstRing(in: host) == nil && restingRing?.superview == nil
            }
            #expect(unloaded, "隐藏后倒计时原生视图仍留在面板内容树中")
            #expect(restingRing == nil || restingRing?.superview == nil)
            for _ in 0..<5 {
                clock.now += 1
                model.tick()
            }
            #expect(firstRing(in: host) == nil)

            // Controller 仍持有原面板；再次休息应挂载新倒计时，而非保留上一轮隐藏内容。
            clock.now += 1200
            model.tick()
            model.startBreak()
            let reopened = try await waitForUpdate(panel: panel) {
                panel.isVisible && firstRing(in: host) != nil
            }
            try #require(reopened)
            #expect(firstRing(in: host) !== restingRing)
            model.skipBreak()
            let hiddenAgain = try await waitForUpdate(panel: panel) {
                !panel.isVisible && firstRing(in: host) == nil
            }
            #expect(hiddenAgain)
        }
    }

    private func firstRing(in view: NSView) -> RingProgressNSView? {
        if let ring = view as? RingProgressNSView { return ring }
        for child in view.subviews {
            if let ring = firstRing(in: child) { return ring }
        }
        return nil
    }

    private func waitForUpdate(panel: NSPanel, until condition: () -> Bool) async throws -> Bool {
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: .seconds(3))
        while clock.now < deadline {
            panel.contentView?.layoutSubtreeIfNeeded()
            if condition() { return true }
            try await Task.sleep(for: .milliseconds(20))
        }
        return condition()
    }
}
