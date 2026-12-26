import Foundation

public enum UsageDatabaseError: LocalizedError, Equatable {
  /// The file contains migrations that this version does not know.
  case createdByNewerVersion
  case negativeByteCount(processKey: String)

  public var errorDescription: String? {
    switch self {
    case .createdByNewerVersion:
      "The usage history was created by a newer version of Network Tracker. Update the app to open it."
    case .negativeByteCount(let processKey):
      "The usage of \(processKey) was not saved because it contains a negative number of bytes."
    }
  }
}
