import MementoCore
import SwiftUI

struct AgentSettings: View {
  @Environment(\.accessibilityReduceMotion) private var reduced
  @State private var client = AgentInstallation.Client.all
  @State private var issue: String?
  @State private var copied = false
  @State private var showPaths = false
  @State private var removing = false
  @State private var revision = 0
  private let setup = AgentInstallation(contents: Bundle.main.bundleURL.appending(path: "Contents"))
  private let example =
    "Use Memento to find my saved review prompts. Show matching titles and folders only. Don’t save or run anything."

  var body: some View {
    let links = setup.links(client)
    let ready = links.allSatisfy(\.usable)
    let conflict = links.first { $0.state == .conflict }
    let broken = links.first { $0.status == "broken" }
    let removable = links.dropFirst(client == .all ? 0 : 1).contains { $0.state == .linked }
    ScrollView {
      VStack(alignment: .leading, spacing: 13) {
        HStack(spacing: 14) {
          Image(systemName: ready ? "checkmark" : "terminal")
            .font(.system(size: 23, weight: .semibold)).foregroundStyle(.white)
            .frame(width: 50, height: 50)
            .background(
              (ready ? Color.green : .indigo).gradient, in: RoundedRectangle(cornerRadius: 13)
            )
            .contentTransition(.symbolEffect(.replace))
          VStack(alignment: .leading, spacing: 4) {
            Text(ready ? "Memento is linked" : "Connect your agents").font(.title2.bold())
            Text(
              ready
                ? "Start a new chat. Your agent may ask for permission."
                : "Reuse saved prompts and keep useful code from a chat."
            )
            .foregroundStyle(.secondary)
          }
        }
        Picker("Set up", selection: $client) {
          ForEach(AgentInstallation.Client.allCases, id: \.self) { Text($0.label).tag($0) }
        }.onChange(of: client) {
          issue = nil
          copied = false
        }
        VStack(spacing: 0) {
          ForEach(links) { link in
            if link.id != links.first?.id { Divider().padding(.leading, 40) }
            HStack(spacing: 10) {
              Image(
                systemName: link.usable
                  ? "checkmark.circle.fill"
                  : link.state != .missing ? "exclamationmark.triangle.fill" : "circle.dashed"
              )
              .foregroundStyle(
                link.usable ? Color.green : link.state != .missing ? Color.orange : Color.secondary
              )
              .frame(width: 18).accessibilityLabel(link.status)
              Text(link.label).fontWeight(.medium)
              Spacer()
              if showPaths {
                Button((link.id as NSString).abbreviatingWithTildeInPath) {
                  NSWorkspace.shared.activateFileViewerSelecting([
                    link.state == .missing ? link.target : link.path
                  ])
                }.buttonStyle(.plain).font(.caption.monospaced()).foregroundStyle(.secondary)
                  .lineLimit(1).truncationMode(.middle).help(link.id)
              } else {
                Text(
                  link.usable
                    ? "Linked" : link.state == .missing ? "Ready to link" : "Needs attention"
                )
                .font(.callout).foregroundStyle(.secondary)
              }
            }.padding(.horizontal, 12).frame(height: 32)
              .accessibilityElement(children: .contain)
          }
        }.background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 12))
        if let message = issue
          ?? conflict.map({
            "Move the existing item at \($0.id) before setting up this selection. Memento leaves it untouched."
          })
          ?? broken.map({
            "The link at \($0.id) cannot open its target. Restore the app, then check again."
          })
        {
          Text(message).foregroundStyle(.primary).textSelection(.enabled)
        }
        if ready {
          Text(example).font(.callout).textSelection(.enabled).fixedSize(
            horizontal: false, vertical: true)
          Button {
            NSPasteboard.general.clearContents()
            copied = NSPasteboard.general.setString(example, forType: .string)
          } label: {
            Label(
              copied ? "Prompt copied" : "Copy a first prompt",
              systemImage: copied ? "checkmark" : "doc.on.doc")
          }
          .buttonStyle(.borderedProminent).help(example)
          Text(
            "If the skill is blocked, check your agent’s permissions for memento. The CLI is at ~/.local/bin/memento."
          ).font(.callout).foregroundStyle(.secondary)
        } else {
          Text(
            "Agents can search and add snippets. GitHub sync can share additions with your repository. You can remove these links anytime."
          )
          .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
          Button {
            change(install: true)
          } label: {
            Label("Set Up Memento", systemImage: "link").frame(maxWidth: .infinity)
          }
          .buttonStyle(.borderedProminent).controlSize(.large).disabled(
            conflict != nil || broken != nil)
        }
        HStack {
          Button(showPaths ? "Hide Paths" : "Show Paths") { showPaths.toggle() }
          Button("View Skill") {
            NSWorkspace.shared.activateFileViewerSelecting([setup.skill.appending(path: "SKILL.md")]
            )
          }
          Button("Check Again") {
            issue = nil
            revision += 1
          }
          Spacer()
          if removable { Button("Remove Links…") { removing = true } }
        }.controlSize(.small)
      }.padding(24).animation(reduced ? nil : .smooth(duration: 0.18), value: revision)
    }
    .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification))
    { _ in revision += 1 }
    .confirmationDialog("Remove Memento links?", isPresented: $removing) {
      Button("Remove Links", role: .destructive) { change(install: false) }
    } message: {
      Text(
        client == .all
          ? "Remove this app’s CLI and skill links. Your snippets stay in place."
          : "Remove the selected skill link. Codex and Pi share theirs. The CLI and your snippets stay in place."
      )
    }
  }

  private func change(install: Bool) {
    do {
      _ = try install ? setup.install(client) : setup.remove(client)
      issue = nil
    } catch { issue = error.localizedDescription }
    copied = false
    revision += 1
  }
}
