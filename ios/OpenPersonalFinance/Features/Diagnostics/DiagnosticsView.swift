import Domain
import Fakes
import Features
import SwiftUI

struct DiagnosticsView: View {
    @Environment(DiagnosticsModel.self) private var model

    var body: some View {
        List {
            Section("Wallet Access") {
                LabeledContent("Authorization", value: model.authorization.map { String(describing: $0) } ?? "Checking")
                if let failure = model.failure {
                    Text(Self.message(for: failure))
                        .foregroundStyle(.red)
                }
            }
            Section("Server") {
                NavigationLink(
                    "Server Call Log (\(model.callLogEntries.count))", value: ServerCallLogView.Destination())
            }
        }
        .navigationTitle("Diagnostics")
        .navigationDestination(for: ServerCallLogView.Destination.self) { _ in
            ServerCallLogView()
        }
        .refreshable { await model.load() }
        .task { await model.loadIfNeeded() }
    }

    private static func message(for failure: DiagnosticsModel.Failure) -> String {
        switch failure {
        case .notAuthorized: "Wallet access is off."
        case .dataUnavailable: "Wallet data is locked. Unlock your iPhone and pull to refresh."
        case .other: "Reading Wallet data failed. Pull to refresh."
        }
    }
}

#Preview {
    NavigationStack {
        DiagnosticsView()
    }
    .environment(
        DiagnosticsModel(
            source: FakeFinanceDataSource.sample(),
            callLog: InMemoryCallLogStore()
        )
    )
}
