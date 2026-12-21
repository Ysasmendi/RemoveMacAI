import Foundation

/// Optional per-user maintenance. The login agent also keeps the knowledge
/// graph stopped when that change is in the undo journal.
enum Automation {
  /// Storage items a weekly clean-up may move. All of them rebuild or download
  /// again on their own, and they all go to the Trash.
  static let cleanable = ["derived-data", "device-support", "ios-firmware", "installers"]

  struct State: Codable, Equatable {
    var watch = false
    var lastBuild: String?
    var weeklyClean: [String] = []

    init() {}

    // Older files may also contain activation details. Only read and save settings.
    init(from decoder: Decoder) throws {
      let c = try decoder.container(keyedBy: CodingKeys.self)
      watch = try c.decodeIfPresent(Bool.self, forKey: .watch) ?? false
      lastBuild = try c.decodeIfPresent(String.self, forKey: .lastBuild)
      weeklyClean = try c.decodeIfPresent([String].self, forKey: .weeklyClean) ?? []
    }
  }

  static var url: URL { Engine.folder.appendingPathComponent("automation.json") }

  static func load() -> State {
    // Import choices from previous versions without overwriting their file.
    let source = FileManager.default.fileExists(atPath: url.path) ? url : Engine.folder.appendingPathComponent("pro.json")
    guard let data = try? Data(contentsOf: source), let state = try? JSONDecoder().decode(State.self, from: data) else { return State() }
    return state
  }

  @discardableResult
  static func save(_ state: State) -> String? {
    do {
      try FileManager.default.createDirectory(at: Engine.folder, withIntermediateDirectories: true)
      try JSONEncoder().encode(state).write(to: url, options: .atomic)
      return nil
    } catch { return error.localizedDescription }
  }

  // MARK: background agents

  static let watchLabel = "io.github.omlahore.removemacai.watch"
  static let cleanLabel = "io.github.omlahore.removemacai.clean"
  static var agentsFolder = NSHomeDirectory() + "/Library/LaunchAgents"
  static func agentPath(_ label: String) -> String { agentsFolder + "/" + label + ".plist" }

  /// The program the agents run: this binary, inside the app when there is one.
  static var binary: String { stable(Bundle.main.executableURL?.resolvingSymlinksInPath().path ?? CommandLine.arguments[0]) }

  /// Homebrew deletes the folder of the old version when it upgrades, so this
  /// uses the link that always points at the current one.
  static func stable(_ path: String) -> String {
    path.replacingOccurrences(of: #"/Cellar/removemacai/[^/]+/"#, with: "/opt/removemacai/", options: .regularExpression)
  }

  static func installedAgent(_ label: String) -> [String: Any]? {
    guard let data = try? Data(contentsOf: URL(fileURLWithPath: agentPath(label))) else { return nil }
    return try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
  }

  /// Points agents whose program is gone, such as after a Homebrew upgrade, at this one.
  static func repairAgents() {
    guard getuid() != 0, ProcessInfo.processInfo.environment["REMOVEMACAI_UNDO"] == nil else { return }
    for label in [watchLabel, cleanLabel, Updates.label] {
      guard let plist = installedAgent(label), let program = plist["ProgramArguments"] as? [String],
        let old = program.first, !FileManager.default.fileExists(atPath: old)
      else { continue }
      _ = install(label, arguments: Array(program.dropFirst()), weekly: plist["RunAtLoad"] == nil)
    }
  }

  /// A launch agent that runs at login, or every Sunday at noon.
  static func agent(label: String, arguments: [String], weekly: Bool) -> [String: Any] {
    var plist: [String: Any] = ["Label": label, "ProgramArguments": arguments, "ProcessType": "Background"]
    if weekly { plist["StartCalendarInterval"] = ["Weekday": 0, "Hour": 12, "Minute": 0] } else { plist["RunAtLoad"] = true }
    return plist
  }

  static func install(_ label: String, arguments: [String], weekly: Bool) -> String? {
    try? FileManager.default.createDirectory(atPath: agentsFolder, withIntermediateDirectories: true)
    let path = agentPath(label)
    let previous = try? Data(contentsOf: URL(fileURLWithPath: path))
    let plist = agent(label: label, arguments: [binary] + arguments, weekly: weekly) as NSDictionary
    guard plist.write(toFile: path, atomically: true) else { return String(localized: "Could not write \(path).") }
    _ = Engine.launchctl(["bootout", "gui/\(Engine.uid)/\(label)"])
    let start = ["bootstrap", "gui/\(Engine.uid)", path]
    let run = Engine.launchctl(start)
    if run.ok { return nil }
    // A failed job must not look installed or replace a working login check.
    if let previous {
      do {
        try previous.write(to: URL(fileURLWithPath: path), options: .atomic)
        _ = Engine.launchctl(start)
      } catch { return error.localizedDescription }
    } else {
      try? FileManager.default.removeItem(atPath: path)
    }
    return run.output.trimmed.isEmpty ? "launchctl (\(run.status))" : run.output.trimmed
  }

  static func remove(_ label: String) {
    _ = Engine.launchctl(["bootout", "gui/\(Engine.uid)/\(label)"])
    try? FileManager.default.removeItem(atPath: agentPath(label))
  }

  static func installWatch() -> String? {
    install(watchLabel, arguments: ["automation", "check"], weekly: false)
  }

  @discardableResult
  static func setWatch(_ on: Bool) -> String? {
    let previous = load()
    var state = previous
    state.watch = on
    state.lastBuild = on ? build : nil
    if let error = save(state) { return error }
    if on {
      if let error = installWatch() {
        save(previous)
        return error
      }
    } else if Engine.loadJournal().entries[KnowledgeGraph.key] == nil {
      remove(watchLabel)
    }
    return nil
  }

  @discardableResult
  static func setWeeklyClean(_ ids: [String]) -> String? {
    let previous = load()
    var state = previous
    state.weeklyClean = ids.filter(cleanable.contains)
    if let error = save(state) { return error }
    if state.weeklyClean.isEmpty {
      remove(cleanLabel)
    } else if let error = install(cleanLabel, arguments: ["automation", "sweep"], weekly: true) {
      save(previous)
      return error
    }
    return nil
  }

  // MARK: what the agents do

  /// The running macOS, build included, so a security update counts too.
  static var build: String { ProcessInfo.processInfo.operatingSystemVersionString }

  /// Per-user settings RemoveMacAI changed that aren't in place any more.
  /// Profile settings are left out: macOS doesn't reset those, and changing
  /// the profile needs the person's approval.
  static func drifted(journaled: Set<String>, state: (Tweak) -> TweakState) -> [Tweak] {
    Tweaks.all.filter {
      journaled.contains($0.id) && !$0.inProfile && [TweakState.notApplied, .partial].contains(state($0))
        // Without Full Disk Access its state is unknown, not reset.
        && !($0.changes == [.knowledgeGraph] && KnowledgeGraph.access() == .denied)
    }
  }

  /// Offer a manual repair once per update when automatic repair is off.
  /// Leave lastBuild alone while the login agent needs it.
  static func resetByUpdate(state tweakState: (Tweak) -> TweakState) -> [Tweak] {
    var state = load()
    guard getuid() != 0, !state.watch, state.lastBuild != build else { return [] }
    let first = state.lastBuild == nil
    state.lastBuild = build
    save(state)
    return first ? [] : drifted(journaled: Set(Engine.loadJournal().entries.values.map(\.tweak)), state: tweakState)
  }

  /// Waits between knowledge graph checks. The self-test makes it instant.
  static var pause: (TimeInterval) -> Void = { Thread.sleep(forTimeInterval: $0) }

  /// macOS turns the knowledge graph's views back on at a restart, sometimes a
  /// minute or two after login, so this checks at every login and then a few
  /// more times over the next five minutes.
  static func keepKnowledgeGraph() {
    var failed = false
    for attempt in 0..<6 {
      if attempt > 0 { pause(60) }
      // Undo can happen while this agent is waiting between checks.
      guard Engine.loadJournal().entries[KnowledgeGraph.key] != nil else { return }
      if KnowledgeGraph.access() == .denied {
        notify(String(localized: "RemoveMacAI can't check the personal knowledge graph. Give it Full Disk Access again in System Settings > Privacy & Security."))
        return
      }
      failed = KnowledgeGraph.state(journaled: true) != .applied && !KnowledgeGraph.apply().isEmpty
    }
    if failed { notify(String(localized: "The personal knowledge graph is back on. Open RemoveMacAI to turn it off again.")) }
  }

  /// Runs at login. After a macOS update, puts back the settings it reset and
  /// says when the profile needs approving again.
  static func check() {
    var state = load()
    defer { keepKnowledgeGraph() }
    guard state.watch, state.lastBuild != build else { return }
    let first = state.lastBuild == nil
    state.lastBuild = build
    save(state)
    if first { return }
    let snapshot = Snapshot()
    let back = drifted(journaled: Set(Engine.loadJournal().entries.values.map(\.tweak)), state: snapshot.state)
    var lines: [String] = []
    if !back.isEmpty {
      var plan = Plan()
      plan.apply = back
      let problems = Engine.runLocal(plan)
      lines.append(String(localized: "The macOS update reset \(back.count) of your settings, and RemoveMacAI put them back."))
      if !problems.isEmpty { lines.append(String(localized: "Some didn't change. Open RemoveMacAI to see them.")) }
    }
    if snapshot.profile.stale {
      lines.append(String(localized: "This macOS has Apple Intelligence features the profile doesn't cover yet. Open RemoveMacAI to turn them off."))
    }
    if !lines.isEmpty { notify(lines.joined(separator: " ")) }
  }

  /// Only the paths this user owns, so the weekly clean-up never asks for a password.
  static func ownPaths(_ item: StorageItem) -> StorageItem {
    var item = item
    item.paths = item.paths.filter {
      (try? FileManager.default.attributesOfItem(atPath: $0)[.ownerAccountID] as? NSNumber)?.uint32Value == getuid()
    }
    item.bytes = item.paths.reduce(0) { $0 + Storage.size($1) }
    return item
  }

  /// What the weekly clean-up would move right now. Slow; call it off the main thread.
  static func sweepable(_ ids: [String]) -> [StorageItem] {
    Storage.scan()
      .filter { ids.contains($0.id) && cleanable.contains($0.id) && !$0.permanent }
      .map(ownPaths)
      .filter { !$0.paths.isEmpty }
  }

  /// Runs every Sunday: moves the chosen items to the Trash.
  static func sweep() {
    let state = load()
    guard !state.weeklyClean.isEmpty else { return }
    let items = sweepable(state.weeklyClean)
    guard !items.isEmpty else { return }
    let result = Storage.clean(items)
    let moved = items.reduce(Int64(0)) { $0 + $1.bytes } - result.protectedBytes
    if moved > 0 {
      notify(String(localized: "Moved \(Term.size(moved)) of files that rebuild themselves to the Trash. Empty the Trash to free the space."))
    }
  }

  static func notify(_ text: String) {
    let quoted = text.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
    Shell.run("/usr/bin/osascript", ["-e", "display notification \"\(quoted)\" with title \"RemoveMacAI\""])
  }

  // MARK: command line

  static func command(_ args: [String]) -> Bool {
    switch args.first {
    case nil, "status":
      status()
      return true
    case "watch", "clean":
      let on: Bool
      switch args.dropFirst().first {
      case "on": on = true
      case "off": on = false
      default: Term.fail("use \(args[0]) on or \(args[0]) off")
      }
      if args[0] == "watch" {
        if let problem = setWatch(on) { Term.fail(problem) }
        print(Term.green("✓") + (on ? " After each macOS update, RemoveMacAI puts back the settings it reset." : " Watching for macOS updates is off."))
      } else {
        let ids = Array(args.dropFirst(2))
        for id in ids where !cleanable.contains(id) { Term.fail("\"\(id)\" can't be cleaned every week. Choose from: \(cleanable.joined(separator: ", "))") }
        if let problem = setWeeklyClean(on ? (ids.isEmpty ? cleanable : ids) : []) { Term.fail(problem) }
        print(Term.green("✓") + (on ? " Every Sunday, RemoveMacAI moves \(load().weeklyClean.joined(separator: ", ")) to the Trash." : " The weekly clean-up is off."))
      }
      return true
    case "check":
      check()
      return true
    case "sweep":
      sweep()
      return true
    default:
      Term.fail("unknown automation command \"\(args[0])\". Use status, watch or clean")
    }
  }

  static func status() {
    let state = load()
    print(Term.bold("Automation"))
    print("  After macOS updates:  " + (state.watch ? Term.green("puts settings back") : Term.dim("off")))
    print("  Weekly clean-up:      " + (state.weeklyClean.isEmpty ? Term.dim("off") : Term.green(state.weeklyClean.joined(separator: ", "))))
  }
}
