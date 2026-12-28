import Testing
import TrackerUI

struct NavigationTests {
  @Test(arguments: [
    (false, false, StatusItemAction.showMenu),
    (true, false, .openMainWindow),
    (false, true, .openMainWindow),
    (true, true, .openMainWindow),
  ])
  func clicks(isRightClick: Bool, isControlPressed: Bool, expected: StatusItemAction) {
    #expect(
      StatusItemAction(isRightClick: isRightClick, isControlPressed: isControlPressed)
        == expected)
  }

  @Test(arguments: OpenRequest.allCases)
  func onlyTheSettingsRequestOpensSettings(request: OpenRequest) {
    #expect(request.page == (request == .openSettings ? .settings : .main))
  }
}

struct LaunchPolicyTests {
  @Test(arguments: [
    (true, false, LaunchPolicy.run(opensWindow: true)),
    (true, true, .run(opensWindow: false)),
    (false, false, .handOver(opensWindow: true)),
    (false, true, .handOver(opensWindow: false)),
  ])
  func launches(isOnlyInstance: Bool, isLoginLaunch: Bool, expected: LaunchPolicy) {
    #expect(
      LaunchPolicy(isOnlyInstance: isOnlyInstance, isLoginLaunch: isLoginLaunch) == expected)
  }
}
