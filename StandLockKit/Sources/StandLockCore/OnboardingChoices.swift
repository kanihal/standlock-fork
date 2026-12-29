import Foundation

/// The screens of the first-launch onboarding, in the order they show.
public enum OnboardingStep: Int, CaseIterable, Sendable {
    case welcome, scene, menuBar

    public var next: OnboardingStep? { Self(rawValue: rawValue + 1) }
    public var previous: OnboardingStep? { Self(rawValue: rawValue - 1) }
}

/// What the user picked during onboarding. Nothing is stored until Done.
public struct OnboardingChoices: Equatable, Sendable {
    public var scene: MenuScene
    public var launchAtLogin = false

    public init(scene: MenuScene) {
        self.scene = scene
    }
}
