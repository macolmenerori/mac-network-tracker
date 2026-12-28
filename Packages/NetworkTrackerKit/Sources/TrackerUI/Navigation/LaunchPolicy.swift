/// What the app does when it starts.
public enum LaunchPolicy: Sendable, Hashable {
  /// The only copy: track usage.
  case run(opensWindow: Bool)
  /// Another copy is already tracking: exit before touching any data.
  case handOver(opensWindow: Bool)

  public init(isOnlyInstance: Bool, isLoginLaunch: Bool) {
    self =
      isOnlyInstance
      ? .run(opensWindow: !isLoginLaunch) : .handOver(opensWindow: !isLoginLaunch)
  }
}
