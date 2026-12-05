import Domain
import Fakes
import Features
import SwiftUI

struct ServerConnectionSection: View {
    @Environment(SettingsModel.self) private var model
    var showSaveButton = true

    var body: some View {
        Section {
            TextField(
                "Endpoint URL",
                text: Binding(
                    get: { model.endpointText },
                    set: { model.updateEndpoint($0) }
                ),
                prompt: Text("https://budget.example.com/api")
            )
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .keyboardType(.URL)
            .textContentType(.URL)

            SecureField(
                "API Key",
                text: Binding(
                    get: { model.apiKeyText },
                    set: { model.updateAPIKey($0) }
                )
            )
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()

            if let message = model.validationMessage {
                Text(message)
                    .font(.footnote)
                    .foregroundStyle(.red)
            } else if let hint = model.missingAPISuffixHint {
                Text(hint)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            if let keyName = model.connectedKeyName {
                LabeledContent("Key Name", value: keyName)
            }

            Button {
                Task { await model.testConnection() }
            } label: {
                HStack {
                    Text("Test Connection")
                    Spacer()
                    if model.isTesting {
                        ProgressView()
                    }
                }
            }
            .disabled(!model.canTest)

            if let message = model.testResultMessage, let tone = model.testResultTone {
                ConnectionTestStatusRow(message: message, tone: tone)
            }

            if showSaveButton {
                Button("Save") {
                    Task { await model.save() }
                }
                .disabled(!model.canSave || !model.hasUnsavedChanges)
            }

            if model.saveFailed {
                Text("Couldn't save server settings. Try again.")
                    .font(.footnote)
                    .foregroundStyle(.red)
            }
        } header: {
            Text("Server")
        } footer: {
            Text("Create an API key on your budget-server and paste it here. Credentials are stored in the Keychain.")
        }
        .task { await model.refreshKeyName() }
    }
}

private struct ConnectionTestStatusRow: View {
    let message: String
    let tone: SettingsModel.TestResultTone

    var body: some View {
        Label(message, systemImage: symbolName)
            .font(.footnote)
            .foregroundStyle(color)
    }

    private var symbolName: String {
        switch tone {
        case .success: "checkmark.circle.fill"
        case .info: "checkmark.circle"
        case .failure: "exclamationmark.triangle.fill"
        }
    }

    private var color: Color {
        switch tone {
        case .success: .green
        case .info: .secondary
        case .failure: .red
        }
    }
}

#Preview {
    let model = SettingsModel(settingsStore: InMemorySettingsStore(), api: FakeBudgetAPI())
    List {
        ServerConnectionSection()
    }
    .environment(model)
    .task {
        model.updateEndpoint("https://budget.example.com/api")
    }
}
