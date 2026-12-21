import SwiftUI

struct AutomationView: View {
  @State private var state = Automation.load()
  @State private var problem: String?
  @State private var cleanable: Int64 = 0

  var body: some View {
    Form {
      Section {
        Toggle("Put settings back after macOS updates", isOn: Binding(
          get: { state.watch },
          set: { on in change { Automation.setWatch(on) } }))
        Text("At login, RemoveMacAI restores settings you changed with it and tells you if the profile needs approval again.")
          .font(.callout).foregroundStyle(.secondary)
          .fixedSize(horizontal: false, vertical: true)
      }
      Section {
        Toggle("Clean up every Sunday", isOn: Binding(
          get: { !state.weeklyClean.isEmpty },
          set: { on in change { Automation.setWeeklyClean(on ? Automation.cleanable : []) } }))
        Text("The clean-up moves Xcode build data and device support, iPhone and iPad updates, and old macOS installers to the Trash. It never asks for your password.")
          .font(.callout).foregroundStyle(.secondary)
          .fixedSize(horizontal: false, vertical: true)
        if cleanable > 0 {
          Text("This Mac has \(UISize.of(cleanable)) of those files right now.")
            .font(.callout.weight(.medium))
        }
      }
      if let problem {
        Section { Text(problem).foregroundStyle(.orange).textSelection(.enabled) }
      }
      if let graph = Tweaks.tweak(KnowledgeGraph.key), graph.supported {
        Section("Personal knowledge graph") { KnowledgeGraphPrivacyRow(tweak: graph) }
      }
    }
    .formStyle(.grouped)
    .navigationTitle("Automation")
    .task(id: state.weeklyClean) {
      let ids = state.weeklyClean.isEmpty ? Automation.cleanable : state.weeklyClean
      let bytes = await Task.detached { Automation.sweepable(ids).reduce(Int64(0)) { $0 + $1.bytes } }.value
      if !Task.isCancelled { cleanable = bytes }
    }
  }

  func change(_ body: () -> String?) {
    problem = body().map(localizedMessage)
    state = Automation.load()
  }
}
