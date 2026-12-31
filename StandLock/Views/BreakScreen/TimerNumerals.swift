import SwiftUI
import StandLockCore

struct TimerNumerals: View {
    let remainingSeconds: TimeInterval
    let palette: BreakPalette

    private var timeText: Text {
        if let left = breakHoursAndMinutes(secondsRemaining: remainingSeconds) {
            return Text("\(left.hours) hrs, \(left.minutes) mins")
        }
        let seconds = max(0, Int(remainingSeconds))
        return Text(verbatim: String(format: "%02d:%02d", seconds / 60, seconds % 60))
    }

    var body: some View {
        timeText
            .font(.system(size: 14, weight: .regular, design: .monospaced))
            .monospacedDigit()
            .foregroundStyle(palette.inkSoft)
            .contentTransition(.identity)
            .transaction { $0.animation = nil }
            .accessibilityLabel(Text("Break time remaining"))
            .accessibilityValue(timeText)
    }
}
