import Testing
@testable import StandLockCore

@Suite("OnboardingChoices Tests")
struct OnboardingChoicesTests {

    @Test func defaultsKeepTheSceneAndLeaveLoginOff() {
        let choices = OnboardingChoices(scene: .hourglass)
        #expect(choices.scene == .hourglass)
        #expect(!choices.launchAtLogin)
    }

    @Test func stepsRunInOrder() {
        #expect(OnboardingStep.allCases == [.welcome, .scene, .menuBar])
        #expect(OnboardingStep.welcome.previous == nil)
        #expect(OnboardingStep.welcome.next == .scene)
        #expect(OnboardingStep.scene.previous == .welcome)
        #expect(OnboardingStep.scene.next == .menuBar)
        #expect(OnboardingStep.menuBar.next == nil)
    }
}
