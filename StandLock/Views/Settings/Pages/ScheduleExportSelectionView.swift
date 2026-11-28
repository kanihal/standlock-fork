import SwiftUI
import StandLockCore

/// A fresh selection for each export; the saved file follows the order shown here.
struct ScheduleExportSelectionView: View {
    let schedules: [Schedule]
    let onCancel: () -> Void
    let onExport: ([Schedule]) -> Void
    @State private var selectedIDs: Set<UUID>

    init(schedules: [Schedule], onCancel: @escaping () -> Void, onExport: @escaping ([Schedule]) -> Void) {
        self.schedules = schedules
        self.onCancel = onCancel
        self.onExport = onExport
        _selectedIDs = State(initialValue: Set(schedules.map(\.id)))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Export Schedules")
                .font(.headline)
            Text("Choose the schedules to include in the file.")
                .foregroundStyle(.secondary)
            HStack {
                Button("Select All") { selectedIDs = Set(schedules.map(\.id)) }
                    .disabled(selectedIDs.count == schedules.count)
                Button("Deselect All") { selectedIDs = [] }
                    .disabled(selectedIDs.isEmpty)
                Spacer()
                Text("\(selectedIDs.count) of \(schedules.count) selected")
                    .foregroundStyle(.secondary)
            }
            .font(.caption)

            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(schedules) { schedule in
                        Toggle(isOn: selection(for: schedule.id)) {
                            HStack {
                                Text(verbatim: schedule.name)
                                Spacer()
                                Text(schedule.isEnabled ? "Enabled" : "Disabled")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .toggleStyle(.checkbox)
                    }
                }
                .padding(12)
            }
            .frame(height: min(280, CGFloat(schedules.count) * 32 + 24))
            .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 8))

            HStack {
                Spacer()
                Button("Cancel", action: onCancel)
                    .keyboardShortcut(.cancelAction)
                Button("Export…") {
                    onExport(schedules.filter { selectedIDs.contains($0.id) })
                }
                .keyboardShortcut(.defaultAction)
                .disabled(selectedIDs.isEmpty)
            }
        }
        .padding(24)
        .frame(width: 440)
    }

    private func selection(for id: UUID) -> Binding<Bool> {
        Binding(
            get: { selectedIDs.contains(id) },
            set: { if $0 { selectedIDs.insert(id) } else { selectedIDs.remove(id) } }
        )
    }
}
