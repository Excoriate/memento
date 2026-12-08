import SwiftUI

struct SyncSettings: View {
  let sync: GitHubSync
  @State private var name = ""
  @State private var token = ""
  @State private var disconnecting = false

  var body: some View {
    Form {
      if let repo = sync.repository {
        Section {
          LabeledContent("Repository", value: repo.name)
          LabeledContent("Visibility", value: repo.isPrivate ? "Private" : "Public")
          LabeledContent("Branch", value: repo.branch)
          LabeledContent("File", value: "memento/snippets.json")
          if let date = sync.lastSync {
            LabeledContent("Last sync") { Text(date, format: .dateTime) }
          }
        }
        Section {
          Toggle(
            "Sync on launch and every five minutes",
            isOn: Binding(
              get: { sync.automatic }, set: { sync.setAutomatic($0) }))
          HStack {
            Button("Disconnect…") { disconnecting = true }
            Spacer()
            Button("Sync Now") { Task { await sync.sync() } }.buttonStyle(.borderedProminent)
          }
        } footer: {
          Text(
            "Concurrent edits keep both versions. Deletions require review. Shortcuts stay on this Mac."
          )
        }
        .confirmationDialog("Disconnect GitHub?", isPresented: $disconnecting) {
          Button("Disconnect", role: .destructive) { sync.disconnect() }
        } message: {
          Text(
            "Remove the saved token and sync state from this Mac. Both libraries keep their snippets."
          )
        }
      } else {
        Section {
          TextField("Repository", text: $name, prompt: Text("owner/repository"))
            .autocorrectionDisabled()
          SecureField("Access token", text: $token)
          HStack {
            Link(
              "Create a fine-grained token",
              destination: URL(string: "https://github.com/settings/personal-access-tokens/new")!)
            Spacer()
            Button("Review Repository…") {
              let secret = token.trimmingCharacters(in: .whitespacesAndNewlines)
              token = ""
              Task {
                await sync.connect(
                  name: name.trimmingCharacters(in: .whitespacesAndNewlines), token: secret)
              }
            }.disabled(name.isEmpty || token.isEmpty).buttonStyle(.borderedProminent)
          }
        } header: {
          Label("Sync through GitHub", systemImage: "arrow.triangle.2.circlepath")
        } footer: {
          Text(
            "Choose one GitHub.com repository and grant Contents read and write access. Memento stores the token in Keychain after confirmation."
          )
        }
        Section {
          Text(
            "Each sync merges the entire library with memento/snippets.json on the default branch. Notes and history are plain text. Use a private repository for personal snippets."
          )
        }
      }
      if sync.busy {
        ProgressView("Contacting GitHub…").controlSize(.small)
      } else if let message = sync.message {
        Label(message, systemImage: sync.failed ? "exclamationmark.triangle" : "checkmark.circle")
          .foregroundStyle(sync.failed ? Color.orange : Color.secondary)
          .fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
      }
    }.formStyle(.grouped).disabled(sync.busy)
  }
}
