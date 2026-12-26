import Darwin
import Dispatch
import Foundation

enum NettopOutput: Sendable {
  /// Bytes and the time they arrived.
  case bytes([UInt8], Date)
  /// The process ended. The reason is for the log.
  case exited(reason: String)
}

/// A running `nettop`, or a stand-in for it in tests.
protocol NettopSession: Sendable {
  /// Ends the process and returns once it is gone. Harmless if it has already ended.
  func stop() async
}

struct NettopLaunchError: Error, CustomStringConvertible {
  var operation: String
  var code: Int32
  var description: String { "\(operation): \(String(cString: strerror(code)))" }
}

/// Owns one `nettop` process and its pseudo-terminal.
///
/// The actor runs on the queue of its dispatch sources, so their handlers can use its state.
actor NettopProcess: NettopSession {
  static let arguments = [
    "-P", "-L", "0", "-s", "1", "-n", "-x", "-t", "external", "-J", "time,bytes_in,bytes_out",
  ]
  private static let killDelay: DispatchTimeInterval = .seconds(1)

  nonisolated let pid: pid_t
  private nonisolated let queue: DispatchSerialQueue
  nonisolated var unownedExecutor: UnownedSerialExecutor { queue.asUnownedSerialExecutor() }

  private let master: Int32
  private var slave: Int32?
  private let readSource: any DispatchSourceRead
  private let exitSource: any DispatchSourceProcess
  private let onOutput: @Sendable (NettopOutput) -> Void
  private var buffer = [UInt8](repeating: 0, count: 64 * 1024)
  private var isReaped = false
  private var isStopping = false
  private var stopWaiters: [CheckedContinuation<Void, Never>] = []

  /// Starts `nettop`. `onOutput` is called in order, on a private queue.
  static func launch(
    onOutput: @escaping @Sendable (NettopOutput) -> Void
  ) throws -> NettopProcess {
    let terminal = try PseudoTerminal()
    do {
      let pid = try spawn(onTerminal: terminal.slavePath)
      return NettopProcess(pid: pid, terminal: terminal, onOutput: onOutput)
    } catch {
      close(terminal.slave)
      close(terminal.master)
      throw error
    }
  }

  private init(
    pid: pid_t, terminal: PseudoTerminal, onOutput: @escaping @Sendable (NettopOutput) -> Void
  ) {
    let queue = DispatchSerialQueue(label: "io.github.macolmenerori.NetworkTracker.nettop")
    let master = terminal.master
    let readSource = DispatchSource.makeReadSource(fileDescriptor: master, queue: queue)
    let exitSource = DispatchSource.makeProcessSource(
      identifier: pid, eventMask: .exit, queue: queue)

    self.pid = pid
    self.queue = queue
    self.master = master
    self.slave = terminal.slave
    self.readSource = readSource
    self.exitSource = exitSource
    self.onOutput = onOutput

    // The handlers keep this object alive until `reap()` cancels the sources.
    readSource.setEventHandler { self.assumeIsolated { $0.readAvailableOutput() } }
    readSource.setCancelHandler { close(master) }
    exitSource.setEventHandler { self.assumeIsolated { $0.reap() } }
    readSource.activate()
    exitSource.activate()
  }

  func stop() async {
    guard !isReaped else { return }
    if !isStopping {
      isStopping = true
      kill(pid, SIGTERM)
      queue.asyncAfter(deadline: .now() + Self.killDelay) {
        self.assumeIsolated { $0.killIfStillRunning() }
      }
    }
    await withCheckedContinuation { stopWaiters.append($0) }
  }

  private func killIfStillRunning() {
    // Until it is reaped, the PID cannot belong to another process.
    guard !isReaped else { return }
    kill(pid, SIGKILL)
    reap()
  }

  private func readAvailableOutput() {
    while !readSource.isCancelled {
      let count = read(master, &buffer, buffer.count)
      if count > 0 {
        closeSlave()
        onOutput(.bytes(Array(buffer[..<count]), Date()))
      } else if count < 0, errno == EINTR {
        continue
      } else {
        // At the end of the output the source would fire without pause.
        if count == 0 || errno != EAGAIN { readSource.cancel() }
        return
      }
    }
  }

  /// Our copy is only needed until `nettop` has the terminal open: when the last copy closes,
  /// the terminal can lose its raw mode.
  private func closeSlave() {
    guard let slave else { return }
    close(slave)
    self.slave = nil
  }

  private func reap() {
    guard !isReaped else { return }
    var status: Int32 = 0
    while waitpid(pid, &status, 0) < 0, errno == EINTR {}
    isReaped = true

    readAvailableOutput()
    closeSlave()
    readSource.cancel()
    exitSource.cancel()

    let signal = status & 0x7f
    onOutput(
      .exited(reason: signal == 0 ? "exit code \((status >> 8) & 0xff)" : "signal \(signal)"))
    for waiter in stopWaiters { waiter.resume() }
    stopWaiters = []
  }

  /// Starts `nettop` so that it cannot outlive this app.
  ///
  /// If the app dies, the kernel closes the master side of the terminal. `nettop` then gets
  /// `SIGHUP`, but only if the terminal is its *controlling* terminal. Otherwise it keeps
  /// running and uses a full CPU core. Tested on macOS 27.3.1:
  /// - Failed: `POSIX_SPAWN_SETSID` with the slave opened by a file action. The process got no
  ///   controlling terminal and became such an orphan.
  /// - Works: `POSIX_SPAWN_SETSID` with a shell that opens the slave by path. The terminal
  ///   becomes the controlling terminal, and `exec` replaces the shell, so the PID is
  ///   `nettop`'s and no wrapper keeps running.
  private static func spawn(onTerminal slavePath: String) throws -> pid_t {
    let command =
      "exec /usr/bin/nettop \(arguments.joined(separator: " ")) <\"$0\" >\"$0\" 2>/dev/null"

    var actions: posix_spawn_file_actions_t?
    try check("posix_spawn_file_actions_init", posix_spawn_file_actions_init(&actions))
    defer { posix_spawn_file_actions_destroy(&actions) }
    for descriptor in STDIN_FILENO...STDERR_FILENO {
      try check(
        "posix_spawn_file_actions_addopen",
        posix_spawn_file_actions_addopen(&actions, descriptor, "/dev/null", O_RDWR, 0))
    }

    var attributes: posix_spawnattr_t?
    try check("posix_spawnattr_init", posix_spawnattr_init(&attributes))
    defer { posix_spawnattr_destroy(&attributes) }
    let flags =
      POSIX_SPAWN_SETSID | POSIX_SPAWN_CLOEXEC_DEFAULT | POSIX_SPAWN_SETSIGDEF
      | POSIX_SPAWN_SETSIGMASK
    try check("posix_spawnattr_setflags", posix_spawnattr_setflags(&attributes, Int16(flags)))

    // An ignored SIGHUP would be inherited, for example from `nohup`, and leave an orphan.
    var defaultSignals = sigset_t()
    sigfillset(&defaultSignals)
    sigdelset(&defaultSignals, SIGKILL)
    sigdelset(&defaultSignals, SIGSTOP)
    try check(
      "posix_spawnattr_setsigdefault", posix_spawnattr_setsigdefault(&attributes, &defaultSignals))
    var blockedSignals = sigset_t()
    sigemptyset(&blockedSignals)
    try check(
      "posix_spawnattr_setsigmask", posix_spawnattr_setsigmask(&attributes, &blockedSignals))

    var argv = ["/bin/sh", "-c", command, slavePath].map { strdup($0) } + [nil]
    var environment = [strdup("PATH=/usr/bin:/bin"), nil]
    defer { for string in argv + environment { free(string) } }

    var pid: pid_t = 0
    try check(
      "posix_spawn", posix_spawn(&pid, "/bin/sh", &actions, &attributes, &argv, &environment))
    return pid
  }

  private static func check(_ operation: String, _ code: Int32) throws {
    guard code == 0 else { throw NettopLaunchError(operation: operation, code: code) }
  }
}

/// `nettop` writes each sample at once only to a terminal. Raw mode keeps the output unchanged.
private struct PseudoTerminal {
  let master: Int32
  let slave: Int32
  let slavePath: String

  init() throws {
    // Close-on-exec: a copy of the master in another child would keep `nettop` alive.
    let master = posix_openpt(O_RDWR | O_NOCTTY | O_CLOEXEC)
    guard master >= 0 else { throw NettopLaunchError(operation: "posix_openpt", code: errno) }
    var slave: Int32 = -1

    func fail(_ operation: String, _ code: Int32 = errno) -> NettopLaunchError {
      if slave >= 0 { close(slave) }
      close(master)
      return NettopLaunchError(operation: operation, code: code)
    }

    guard grantpt(master) == 0 else { throw fail("grantpt") }
    guard unlockpt(master) == 0 else { throw fail("unlockpt") }
    var name = [CChar](repeating: 0, count: Int(PATH_MAX))
    guard ptsname_r(master, &name, name.count) == 0 else { throw fail("ptsname_r") }
    guard fcntl(master, F_SETFL, O_NONBLOCK) == 0 else { throw fail("fcntl") }

    slave = open(name, O_RDWR | O_NOCTTY | O_CLOEXEC)
    guard slave >= 0 else { throw fail("open") }
    var settings = termios()
    guard tcgetattr(slave, &settings) == 0 else { throw fail("tcgetattr") }
    cfmakeraw(&settings)
    guard tcsetattr(slave, TCSANOW, &settings) == 0 else { throw fail("tcsetattr") }

    self.master = master
    self.slave = slave
    self.slavePath = name.withUnsafeBufferPointer { buffer in
      String(decoding: buffer.prefix { $0 != 0 }.map(UInt8.init(bitPattern:)), as: UTF8.self)
    }
  }
}
