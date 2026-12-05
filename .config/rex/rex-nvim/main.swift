import AppKit
import Foundation

struct RexBlockSize: Decodable {
  let columns: Int
  let rows: Int
  let cell_width_px: Int
  let cell_height_px: Int
}

struct RexFormatResponse: Decodable {
  let content: String
  let id: Int?
  let total: Int?
}

struct LastFocusedSession: Decodable {
  let sessionID: String?
}

struct RexSessionList: Decodable {
  struct Session: Decodable {
    let session_id: String
    let label: String?
  }
  let sessions: [Session]?
}

struct RexSessionView: Decodable {
  struct Window: Decodable {
    let window_id: String
    let focused_block_id: String?
  }
  let active_window_id: String?
  let windows: [Window]?
}

private func logError(_ message: String) {
  let logDir = FileManager.default.homeDirectoryForCurrentUser
    .appendingPathComponent("Library/Logs")
  try? FileManager.default.createDirectory(at: logDir, withIntermediateDirectories: true)
  let logURL = logDir.appendingPathComponent("rex-nvim-opener.log")
  let formatter = ISO8601DateFormatter()
  let line = "[\(formatter.string(from: Date()))] \(message)\n"
  guard let data = line.data(using: .utf8) else { return }
  if FileManager.default.fileExists(atPath: logURL.path),
     let handle = try? FileHandle(forWritingTo: logURL) {
    defer { try? handle.close() }
    _ = try? handle.seekToEnd()
    try? handle.write(contentsOf: data)
  } else {
    try? data.write(to: logURL)
  }
}

private func findExecutable(candidates: [String]) -> String? {
  let fm = FileManager.default
  for path in candidates {
    if fm.isExecutableFile(atPath: path) {
      return path
    }
  }
  return nil
}

private func findRexBinary() -> String? {
  let home = FileManager.default.homeDirectoryForCurrentUser.path
  return findExecutable(candidates: [
    "\(home)/Library/Application Support/com.superlogical.rex/RexServer/Versions/Current/Rex Server.app/Contents/MacOS/rex",
    "/opt/homebrew/bin/rex",
    "/usr/local/bin/rex",
  ])
}

private func findYaziBinary() -> String {
  let home = FileManager.default.homeDirectoryForCurrentUser.path
  return findExecutable(candidates: [
    "/opt/homebrew/bin/yazi",
    "/usr/local/bin/yazi",
    "\(home)/.cargo/bin/yazi",
    "/usr/bin/yazi",
  ]) ?? "yazi"
}

private func findNvimBinary() -> String {
  let home = FileManager.default.homeDirectoryForCurrentUser.path
  return findExecutable(candidates: [
    "\(home)/.local/share/bob/nvim-bin/nvim",
    "/opt/homebrew/bin/nvim",
    "/usr/local/bin/nvim",
    "/usr/bin/nvim",
  ]) ?? "nvim"
}

private func runCommand(_ executable: String, _ arguments: [String]) -> (Int32, Data, Data) {
  let proc = Process()
  proc.executableURL = URL(fileURLWithPath: executable)
  proc.arguments = arguments

  var env = ProcessInfo.processInfo.environment
  let home = FileManager.default.homeDirectoryForCurrentUser.path
  let extraPath = "\(home)/.local/share/bob/nvim-bin:\(home)/.local/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin"
  env["PATH"] = extraPath + (env["PATH"].map { ":\($0)" } ?? "")
  proc.environment = env

  let outPipe = Pipe()
  let errPipe = Pipe()
  proc.standardOutput = outPipe
  proc.standardError = errPipe

  do {
    try proc.run()
    let outData = outPipe.fileHandleForReading.readDataToEndOfFile()
    let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
    proc.waitUntilExit()
    return (proc.terminationStatus, outData, errData)
  } catch {
    return (-1, Data(), Data(error.localizedDescription.utf8))
  }
}

private func parseLineFromFragment(_ fragment: String?) -> Int? {
  guard let frag = fragment, !frag.isEmpty else { return nil }
  let trimmed = frag.hasPrefix("L") || frag.hasPrefix("l") ? String(frag.dropFirst()) : frag
  let digits = trimmed.prefix { $0.isNumber }
  return digits.isEmpty ? nil : Int(digits)
}

private func parseTrailingLine(path: String) -> (String, Int?) {
  guard let colon = path.lastIndex(of: ":") else { return (path, nil) }
  let tail = path[path.index(after: colon)...]
  guard !tail.isEmpty, tail.allSatisfy({ $0.isNumber }), let line = Int(tail) else {
    return (path, nil)
  }
  let base = String(path[..<colon])
  if FileManager.default.fileExists(atPath: base) {
    return (base, line)
  }
  return (path, nil)
}

private func canonicalPath(_ path: String) -> String {
  URL(fileURLWithPath: path).resolvingSymlinksInPath().standardizedFileURL.path
}

private func lookupLineFromBlockVT(rexBin: String, sessionID: String, blockID: String, filePath: String) -> Int? {
  let (code, outData, _) = runCommand(
    rexBin,
    ["block", "call", "-s", sessionID, "-b", blockID, "format", "{\"format\":\"vt\",\"max_bytes\":983040}"]
  )
  guard code == 0,
        let resp = try? JSONDecoder().decode(RexFormatResponse.self, from: outData) else {
    return nil
  }

  var vtText = resp.content
  // If scrollback exceeded 960 KiB, fetch the tail chunk where recent links live.
  if let blobID = resp.id, let total = resp.total, total > vtText.utf8.count {
    let tailWindow = 262144
    let offset = max(0, total - tailWindow)
    let (bCode, bOut, _) = runCommand(
      rexBin,
      ["block", "call", "-s", sessionID, "-b", blockID, "blob_read", "{\"id\":\(blobID),\"offset\":\(offset)}"]
    )
    if bCode == 0,
       let tailResp = try? JSONDecoder().decode(RexFormatResponse.self, from: bOut) {
      vtText = tailResp.content
    }
  }

  // Scan OSC 8 hyperlinks: ESC ] 8 ; params ; file://... (ST or BEL)
  let pattern = "\u{1B}\\]8;[^;\u{1B}]*;(file://[^\u{1B}\u{07}]+)"
  guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
  let ns = vtText as NSString
  let matches = regex.matches(in: vtText, range: NSRange(location: 0, length: ns.length))
  guard !matches.isEmpty else { return nil }

  let targetCanonical = canonicalPath(filePath)
  // Walk backwards so we match the most recently printed link for this file.
  for match in matches.reversed() {
    guard match.numberOfRanges >= 2 else { continue }
    let rawURL = ns.substring(with: match.range(at: 1))
    guard let parsed = URL(string: rawURL), parsed.isFileURL else { continue }
    let (candidatePath, trailingLine) = parseTrailingLine(path: parsed.path)
    if canonicalPath(candidatePath) == targetCanonical {
      return parseLineFromFragment(parsed.fragment) ?? trailingLine
    }
  }
  return nil
}

private func resolveFocusedTarget(rexBin: String) -> (String?, String?) {
  var sessionID: String?
  if let defaults = UserDefaults(suiteName: "com.superlogical.rex"),
     let raw = defaults.data(forKey: "Workspace.lastFocusedSession"),
     let parsed = try? JSONDecoder().decode(LastFocusedSession.self, from: raw),
     let sid = parsed.sessionID, !sid.isEmpty {
    sessionID = sid
  }

  let (lsCode, lsOut, _) = runCommand(rexBin, ["ls", "--json"])
  let sessions: [RexSessionList.Session] = (lsCode == 0)
    ? ((try? JSONDecoder().decode(RexSessionList.self, from: lsOut).sessions) ?? [])
    : []

  if let sid = sessionID, !sessions.contains(where: { $0.session_id == sid }) {
    sessionID = nil
  }
  if sessionID == nil {
    let buckets: Set<String> = ["snoozed", "retired"]
    sessionID = sessions.first(where: { !buckets.contains($0.label ?? "") })?.session_id
      ?? sessions.first?.session_id
  }

  guard let sid = sessionID else { return (nil, nil) }

  let (viewCode, viewOut, _) = runCommand(rexBin, ["api", "call", "-s", sid, "session.view"])
  guard viewCode == 0,
        let view = try? JSONDecoder().decode(RexSessionView.self, from: viewOut) else {
    return (sid, nil)
  }

  let activeWin = view.windows?.first(where: { $0.window_id == view.active_window_id })
    ?? view.windows?.first
  return (sid, activeWin?.focused_block_id)
}

private func bestFitSplitDirection(rexBin: String, sessionID: String, blockID: String) -> String {
  let (code, outData, _) = runCommand(
    rexBin,
    ["block", "call", "-s", sessionID, "-b", blockID, "size"]
  )
  guard code == 0,
        let size = try? JSONDecoder().decode(RexBlockSize.self, from: outData),
        size.columns > 0, size.rows > 0,
        size.cell_width_px > 0, size.cell_height_px > 0 else {
    return "right"
  }
  let width = size.columns * size.cell_width_px
  let height = size.rows * size.cell_height_px
  return width >= height ? "right" : "below"
}

private func openInRexYazi(url: URL) {
  guard let rexBin = findRexBinary() else {
    logError("rex binary not found for \(url.absoluteString)")
    return
  }

  var targetPath = url.path
  if let host = url.host, !host.isEmpty, host.lowercased() != "localhost" {
    if host == "~" {
      targetPath = FileManager.default.homeDirectoryForCurrentUser.path + targetPath
    } else {
      targetPath = "/\(host)\(targetPath)"
    }
  }
  if targetPath.isEmpty {
    targetPath = FileManager.default.homeDirectoryForCurrentUser.path
  }

  var isDir: ObjCBool = false
  let exists = FileManager.default.fileExists(atPath: targetPath, isDirectory: &isDir)
  let targetURL = URL(fileURLWithPath: targetPath)
  let workDir = (exists && !isDir.boolValue)
    ? targetURL.deletingLastPathComponent().path
    : targetPath
  let label = "yazi: \(targetURL.lastPathComponent)"
  let yaziBin = findYaziBinary()

  let (sessionID, blockID) = resolveFocusedTarget(rexBin: rexBin)
  var args: [String] = []
  if let sid = sessionID, let bid = blockID {
    let splitDir = bestFitSplitDirection(rexBin: rexBin, sessionID: sid, blockID: bid)
    args += ["split", "-s", sid, "-b", bid, "--split", splitDir, "-c", workDir, "--label", label, "--", yaziBin, targetPath]
  } else if let sid = sessionID {
    args += ["run", "-s", sid, "-c", workDir, "--label", label, "--", yaziBin, targetPath]
  } else {
    args += ["run", "-c", workDir, "--label", label, "--", yaziBin, targetPath]
  }

  let (code, _, errData) = runCommand(rexBin, args)
  if code != 0 {
    let errText = String(data: errData, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    logError("rex \(args.joined(separator: " ")) failed (exit \(code)): \(errText)")
    return
  }

  if let rexApp = NSRunningApplication.runningApplications(withBundleIdentifier: "com.superlogical.rex").first {
    rexApp.activate(options: [])
  }
}

private func openInRexNvim(url: URL) {
  if url.scheme?.lowercased() == "yazi" {
    openInRexYazi(url: url)
    return
  }
  guard url.isFileURL else { return }

  var isDir: ObjCBool = false
  let rawPath = url.path
  let (filePath, trailingLine) = parseTrailingLine(path: rawPath)

  if FileManager.default.fileExists(atPath: filePath, isDirectory: &isDir), isDir.boolValue {
    NSWorkspace.shared.open(URL(fileURLWithPath: filePath))
    return
  }

  guard let rexBin = findRexBinary() else {
    logError("rex binary not found for \(filePath)")
    return
  }

  var line = parseLineFromFragment(url.fragment) ?? trailingLine
  let (sessionID, blockID) = resolveFocusedTarget(rexBin: rexBin)

  if line == nil, let sid = sessionID, let bid = blockID {
    line = lookupLineFromBlockVT(rexBin: rexBin, sessionID: sid, blockID: bid, filePath: filePath)
  }

  let fileURL = URL(fileURLWithPath: filePath)
  let parentDir = fileURL.deletingLastPathComponent().path
  let label = fileURL.lastPathComponent
  let nvimBin = findNvimBinary()

  var args: [String] = []
  if let sid = sessionID, let bid = blockID {
    let splitDir = bestFitSplitDirection(rexBin: rexBin, sessionID: sid, blockID: bid)
    args += ["split", "-s", sid, "-b", bid, "--split", splitDir, "-c", parentDir, "--label", label, "--", nvimBin]
  } else if let sid = sessionID {
    args += ["run", "-s", sid, "-c", parentDir, "--label", label, "--", nvimBin]
  } else {
    args += ["run", "-c", parentDir, "--label", label, "--", nvimBin]
  }

  if let lineNum = line, lineNum > 0 {
    args.append("+\(lineNum)")
  }
  args.append(filePath)

  let (code, _, errData) = runCommand(rexBin, args)
  if code != 0 {
    let errText = String(data: errData, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    logError("rex \(args.joined(separator: " ")) failed (exit \(code)): \(errText)")
    return
  }

  if let rexApp = NSRunningApplication.runningApplications(withBundleIdentifier: "com.superlogical.rex").first {
    rexApp.activate(options: [])
  }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
  private var shutdownTimer: Timer?
  private var handledAny = false

  private func scheduleExit(delay: TimeInterval = 0.4) {
    shutdownTimer?.invalidate()
    shutdownTimer = Timer.scheduledTimer(withTimeInterval: delay, repeats: false) { _ in
      Task { @MainActor in
        NSApp.terminate(nil)
      }
    }
  }

  func applicationDidFinishLaunching(_ notification: Notification) {
    // Support direct CLI invocation: RexNvim /path/to/file[:line]
    let cliArgs = Array(CommandLine.arguments.dropFirst()).filter { !$0.hasPrefix("-psn_") }
    if !cliArgs.isEmpty {
      handledAny = true
      for arg in cliArgs {
        let url: URL
        if (arg.hasPrefix("file://") || arg.hasPrefix("yazi://")), let parsed = URL(string: arg) {
          url = parsed
        } else {
          url = URL(fileURLWithPath: arg)
        }
        openInRexNvim(url: url)
      }
      scheduleExit(delay: 0.1)
      return
    }
    // LaunchServices delivers open(urls:) shortly after launch; exit if none arrive.
    scheduleExit(delay: handledAny ? 0.4 : 1.5)
  }

  func application(_ application: NSApplication, open urls: [URL]) {
    handledAny = true
    for url in urls {
      openInRexNvim(url: url)
    }
    scheduleExit(delay: 0.4)
  }

  func application(_ sender: NSApplication, openFile filename: String) -> Bool {
    handledAny = true
    openInRexNvim(url: URL(fileURLWithPath: filename))
    scheduleExit(delay: 0.4)
    return true
  }
}

@main
enum RexNvimMain {
  @MainActor
  static func main() {
    let app = NSApplication.shared
    app.setActivationPolicy(.prohibited)
    let delegate = AppDelegate()
    app.delegate = delegate
    app.run()
  }
}
