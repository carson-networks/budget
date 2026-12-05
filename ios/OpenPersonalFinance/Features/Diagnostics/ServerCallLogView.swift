import Domain
import Fakes
import Features
import SwiftUI

struct ServerCallLogView: View {
    struct Destination: Hashable {}

    @Environment(DiagnosticsModel.self) private var model

    var body: some View {
        List {
            if model.callLogEntries.isEmpty {
                ContentUnavailableView(
                    "No Server Calls Yet",
                    systemImage: "network",
                    description: Text("Requests to budget-server will appear here.")
                )
            } else {
                ForEach(model.callLogEntries) { entry in
                    CallLogRow(entry: entry)
                }
            }
        }
        .navigationTitle("Server Call Log")
        .refreshable { await model.loadCallLog() }
        .task { await model.loadCallLog() }
    }
}

private struct CallLogRow: View {
    let entry: APICallEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(entry.method)
                    .font(.headline)
                Spacer()
                Text(Self.outcomeTitle(for: entry.outcome))
                    .font(.caption)
                    .foregroundStyle(Self.outcomeColor(for: entry.outcome))
            }
            HStack {
                Text(entry.summary)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Spacer()
                Text("\(entry.durationMs) ms")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            Text(entry.date.formatted(date: .abbreviated, time: .shortened))
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
    }

    private static func outcomeTitle(for outcome: APICallEntry.Outcome) -> String {
        switch outcome {
        case .success: "Success"
        case .unimplemented: "Unimplemented"
        case .unauthenticated: "Unauthenticated"
        case .unreachable: "Unreachable"
        case .failed: "Failed"
        }
    }

    private static func outcomeColor(for outcome: APICallEntry.Outcome) -> Color {
        switch outcome {
        case .success: .green
        case .unimplemented: .secondary
        case .unauthenticated, .unreachable, .failed: .red
        }
    }
}

#Preview {
    let entries = [
        APICallEntry(method: "GetStatus", durationMs: 42, outcome: .success, summary: "0.30.0"),
        APICallEntry(method: "GetStatus", durationMs: 18, outcome: .unauthenticated, summary: "unauthenticated"),
    ]
    NavigationStack {
        ServerCallLogView()
    }
    .environment(
        DiagnosticsModel(
            source: FakeFinanceDataSource.sample(),
            callLog: InMemoryCallLogStore(entries: entries),
            api: FakeBudgetAPI(),
            settingsStore: InMemorySettingsStore()
        ))
}
