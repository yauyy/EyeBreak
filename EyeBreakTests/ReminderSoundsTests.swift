import Foundation
import Testing
@testable import EyeBreak

@MainActor
struct ReminderSoundsTests {
    private final class Clip: ReminderAudio {
        private(set) var playing = false
        func play() -> Bool { playing = true; return true }
        func stop() -> Bool { playing = false; return true }
    }

    @Test("连环提醒补发后恢复工作时段外、停止护眼提示，都不会打断事项声音")
    func independentReminderChannels() {
        var clips: [Clip] = []
        let sounds = ReminderSounds { _ in
            let clip = Clip()
            clips.append(clip)
            return clip
        }
        let model = EyeBreakModel(
            workInterval: 1200, restDuration: 20, reminder: sounds,
            isWorkTime: { false }, usesSystemTimer: false
        )
        sounds.deliverChainReminder()
        model.restore(.init(phase: .offHours, remaining: 0, savedAt: Date()))
        #expect(model.phase == .offHours)
        #expect(clips.map(\.playing) == [true])
        sounds.deliverReminder(restDuration: 20)
        #expect(clips.map(\.playing) == [true, true])
        sounds.cancelPendingReminders()
        #expect(clips.map(\.playing) == [true, false])
        sounds.deliverChainReminder()
        #expect(clips.map(\.playing) == [false, false, true])
        sounds.choice = .off
        sounds.deliverChainReminder()
        #expect(clips.map(\.playing) == [false, false, false])
    }

    @Test("默认提示音是清脆，对应系统声音 Glass")
    func defaultChoice() {
        let sounds = ReminderSounds()
        #expect(sounds.choice == .glass)
        #expect(sounds.choice.systemName == "Glass")
    }

    @Test("切换提示音会通知保存")
    func choiceChangeIsReported() {
        let sounds = ReminderSounds()
        var saved: ReminderSound?
        sounds.onChoiceChanged = { saved = $0 }
        sounds.choice = .purr
        #expect(saved == .purr)
    }

    @Test("关闭选项没有对应的系统声音")
    func offHasNoSound() {
        #expect(ReminderSound.off.systemName == nil)
        #expect(ReminderSound.allCases.filter { $0 != .off }.allSatisfy { $0.systemName != nil })
    }
}
