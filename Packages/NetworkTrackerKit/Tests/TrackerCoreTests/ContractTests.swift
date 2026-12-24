import Testing
import TrackerCore

struct ContractTests {
  @Test func byteCountsAddUpSeparately() {
    var bytes = ByteCount(received: 5_000_000_000, sent: 1) + ByteCount(received: 1, sent: 2)
    bytes += ByteCount(received: 0, sent: 10)
    #expect(bytes == ByteCount(received: 5_000_000_001, sent: 13))
    #expect(bytes.total == 5_000_000_014)
  }

  @Test func processesOfOneAppShareAGroup() {
    let app = AppIdentity(bundleID: "com.example.app", name: "Example", path: "/Example.app")
    let main = ProcessIdentity(key: "a", processName: "Example", executablePath: nil, app: app)
    let helper = ProcessIdentity(key: "b", processName: "Helper", executablePath: nil, app: app)
    #expect(main.groupKey == "app:com.example.app")
    #expect(helper.groupKey == main.groupKey)
    #expect(helper.groupName == "Example")
  }

  @Test func appWithoutBundleIDIsGroupedByPath() {
    let app = AppIdentity(bundleID: nil, name: "Example", path: "/Example.app")
    let process = ProcessIdentity(key: "a", processName: "Example", executablePath: nil, app: app)
    #expect(process.groupKey == "app:/Example.app")
  }

  @Test func otherProcessesAreTheirOwnGroup() {
    let process = ProcessIdentity(
      key: "path:/usr/bin/curl", processName: "curl", executablePath: "/usr/bin/curl", app: nil)
    #expect(process.groupKey == "path:/usr/bin/curl")
    #expect(process.groupName == "curl")
  }
}
