import Domain
import Fakes
import Features
import SwiftUI

struct ServerSetupView: View {
    @Environment(SettingsModel.self) private var model

    var body: some View {
        NavigationStack {
            Form {
                ServerConnectionSection(showSaveButton: false)
                Section {
                    Button {
                        Task { await model.save() }
                    } label: {
                        HStack {
                            Spacer()
                            if model.isSaving {
                                ProgressView()
                            } else {
                                Text("Continue")
                            }
                            Spacer()
                        }
                    }
                    .disabled(!model.canSave)
                }
            }
            .navigationTitle("Connect to Server")
        }
    }
}

#Preview {
    ServerSetupView()
        .environment(SettingsModel(settingsStore: InMemorySettingsStore(), api: FakeBudgetAPI()))
}
