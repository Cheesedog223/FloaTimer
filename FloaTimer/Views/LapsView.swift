import AppKit
import SwiftUI

/// Full lap list, detached from the overlay, with plain-text copy.
struct LapsView: View {
    @ObservedObject var timer: TimerModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if timer.engine.laps.isEmpty {
                Text("No laps yet. Press the flag while the stopwatch runs.")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                Table(timer.engine.laps.reversed()) {
                    TableColumn("Lap") { Text("\($0.id)") }.width(40)
                    TableColumn("Lap time") { Text(format($0.duration)) }.width(min: 80, ideal: 100)
                    TableColumn("Split") { Text(format($0.split)) }.width(min: 80, ideal: 100)
                }
                .font(.body.monospacedDigit())
            }
            HStack {
                Spacer()
                Button("Copy as Text") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(timer.engine.lapsAsText(), forType: .string)
                }
                .disabled(timer.engine.laps.isEmpty)
            }
        }
        .padding(12)
        .frame(minWidth: 320, minHeight: 240)
    }

    private func format(_ time: TimeInterval) -> String {
        TimeFormatter.string(from: time, precision: .hundredths)
    }
}
