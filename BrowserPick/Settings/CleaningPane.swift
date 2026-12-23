import BrowserPickCore
import SwiftUI

struct CleaningPane: View {
    @Bindable var settings: AppSettings
    @State private var newParameter = ""
    @State private var sample = "https://www.google.com/url?q=https%3A%2F%2Fexample.com%2Fpage%3Futm_source%3Dnewsletter%26id%3D7"
    @State private var confirmReset = false

    var body: some View {
        Form {
            Section {
                Toggle("Clean links before opening them", isOn: $settings.linkCleaningEnabled)
                    .help("Strips tracking parameters and unwraps redirect links. Pure text processing — nothing is fetched.")
                    .accessibilityIdentifier("cleaning.master")
            } footer: {
                Text("Cleaning happens entirely on your Mac by reading the link's text. BrowserPick never visits a link to find out where it goes.")
            }

            Section("Unwrap redirect links") {
                Toggle("Google (google.com/url?q=…)", isOn: $settings.cleaningOptions.unwrapGoogle)
                Toggle("Slack (slack-redir.net)", isOn: $settings.cleaningOptions.unwrapSlack)
                Toggle("Outlook Safe Links", isOn: $settings.cleaningOptions.unwrapOutlook)
                Toggle("HubSpot tracking links (when the target is in the link)", isOn: $settings.cleaningOptions.unwrapHubSpot)
                Toggle("Facebook (l.facebook.com)", isOn: $settings.cleaningOptions.unwrapFacebook)
            }
            .disabled(!settings.linkCleaningEnabled)

            Section {
                Toggle("Remove tracking parameters", isOn: $settings.cleaningOptions.stripTracking)
                    .help("Removes the parameters listed below")
                List {
                    ForEach(settings.cleaningOptions.parameters, id: \.self) { parameter in
                        HStack {
                            Text(parameter).font(.body.monospaced())
                            Spacer()
                            Button {
                                settings.cleaningOptions.parameters.removeAll { $0 == parameter }
                            } label: {
                                Image(systemName: "minus.circle.fill").foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                            .help("Stop removing \(parameter)")
                            .accessibilityLabel("Remove \(parameter)")
                        }
                    }
                }
                .frame(minHeight: 160)
                HStack {
                    TextField("Add parameter", text: $newParameter, prompt: Text("e.g. ref or campaign_*"))
                        .onSubmit(add)
                    Button("Add", action: add).disabled(newParameter.trimmingCharacters(in: .whitespaces).isEmpty)
                    Button("Restore Defaults…") { confirmReset = true }
                        .help("Replace the list with BrowserPick's defaults")
                }
            } header: {
                Text("Tracking parameters")
            } footer: {
                Text("End a name with * to match a prefix, like utm_*.")
            }
            .disabled(!settings.linkCleaningEnabled)

            Section("Try it") {
                TextField("Link", text: $sample)
                    .font(.callout.monospaced())
                if let url = URL(string: sample) {
                    let result = URLCleaner.clean(url, options: settings.cleaningOptions)
                    LabeledContent("Result") {
                        Text(result.cleaned.absoluteString)
                            .font(.callout.monospaced())
                            .textSelection(.enabled)
                            .foregroundStyle(result.changed ? .primary : .secondary)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .confirmationDialog("Restore the default parameter list?", isPresented: $confirmReset) {
            Button("Restore Defaults", role: .destructive) { settings.cleaningOptions.parameters = CleaningOptions.defaultParameters }
        } message: {
            Text("Parameters you added will be removed.")
        }
    }

    private func add() {
        let value = newParameter.trimmingCharacters(in: .whitespaces)
        guard !value.isEmpty, !settings.cleaningOptions.parameters.contains(value) else { return }
        settings.cleaningOptions.parameters.append(value)
        newParameter = ""
    }
}
