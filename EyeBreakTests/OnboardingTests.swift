import AppKit
import Testing
@testable import EyeBreak

struct OnboardingTests {
    @MainActor
    @Test("关闭引导卸载计时订阅宿主，重看可重建且不改变暂停状态")
    func unloadsHiddenContent() throws {
        let suite = "OnboardingTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let model = EyeBreakModel(workInterval: 1200, restDuration: 20, reminder: ReminderSounds(choice: .off), usesSystemTimer: false)
        model.start()
        model.pause()
        var finishes = 0
        let controller = OnboardingWindowController(model: model, defaults: defaults) { finishes += 1 }
        let window = try #require(controller.window)
        window.ignoresMouseEvents = true
        window.alphaValue = 0
        for index in 1...2 {
            controller.prepareForPresentation()
            // 重开后要让 AppKit 进入已展示状态，再次 close 才会发送 willClose。
            window.orderFrontRegardless()
            #expect(window.contentViewController != nil)
            controller.close()
            #expect(window.contentViewController == nil)
            #expect(window.contentView == nil)
            #expect(finishes == index)
            #expect(model.phase == .paused)
        }
        #expect(defaults.bool(forKey: OnboardingPolicy.seenKey))
    }

    @Test("空的持久偏好应显示首次引导")
    func emptyPreferencesPresent() {
        #expect(OnboardingPolicy.shouldPresent(persistentDomain: [:]))
    }

    @Test("任何历史业务键均视为老用户", arguments: OnboardingPolicy.legacyBusinessKeys.sorted())
    func anyHistoricalKeySuppressesOnboarding(key: String) {
        // 只判断键是否存在，值为 false、0 或旧格式也意味着曾使用过。
        #expect(!OnboardingPolicy.shouldPresent(persistentDomain: [key: false]))
    }

    @Test("已有已看标记时不显示引导")
    func seenMarkerSuppressesOnboarding() {
        #expect(!OnboardingPolicy.shouldPresent(persistentDomain: [OnboardingPolicy.seenKey: true]))
    }

    @Test("无关的系统偏好不会阻止首次引导")
    func unrelatedPreferenceStillPresents() {
        #expect(OnboardingPolicy.shouldPresent(persistentDomain: ["AppleLanguages": ["en"]]))
    }
}
