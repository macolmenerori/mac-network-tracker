/// What a click on the menu bar icon does.
public enum StatusItemAction: Sendable, Hashable {
  case showMenu
  case openMainWindow

  public init(isRightClick: Bool, isControlPressed: Bool) {
    self = isRightClick || isControlPressed ? .openMainWindow : .showMenu
  }
}
