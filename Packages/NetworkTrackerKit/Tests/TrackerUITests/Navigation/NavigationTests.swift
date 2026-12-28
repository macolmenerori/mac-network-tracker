import Foundation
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
  private let early = Date(timeIntervalSince1970: 1_000)
  private let late = Date(timeIntervalSince1970: 2_000)

  @Test func aNormalLaunchOpensTheWindow() {
    let current = AppInstance(pid: 10, launchDate: early)
    #expect(
      LaunchPolicy(current: current, others: [], isLoginLaunch: false) == .run(opensWindow: true))
  }

  @Test func aLoginLaunchDoesNotOpenTheWindow() {
    let current = AppInstance(pid: 10, launchDate: early)
    #expect(
      LaunchPolicy(current: current, others: [], isLoginLaunch: true) == .run(opensWindow: false))
  }

  @Test func theLaterCopyHandsOver() {
    // PIDs start again from low numbers, so the date counts first.
    let first = AppInstance(pid: 90, launchDate: early)
    let second = AppInstance(pid: 10, launchDate: late)
    check(first, winsOver: second)
  }

  @Test func copiesLaunchedTogetherAgreeOnOne() {
    check(
      AppInstance(pid: 10, launchDate: early), winsOver: AppInstance(pid: 11, launchDate: early))
  }

  @Test func missingLaunchDates() {
    check(AppInstance(pid: 11, launchDate: late), winsOver: AppInstance(pid: 10, launchDate: nil))
    check(AppInstance(pid: 10, launchDate: nil), winsOver: AppInstance(pid: 11, launchDate: nil))
  }

  @Test func theEarliestOfSeveralCopiesIsChosen() {
    let current = AppInstance(pid: 30, launchDate: late)
    let first = AppInstance(pid: 20, launchDate: early)
    let other = AppInstance(pid: 10, launchDate: late)
    #expect(
      LaunchPolicy(current: current, others: [other, first], isLoginLaunch: false)
        == .handOver(to: first, opensWindow: true))
  }

  /// Looks at it from both copies, because each decides for itself.
  private func check(_ winner: AppInstance, winsOver loser: AppInstance) {
    for isLoginLaunch in [false, true] {
      #expect(
        LaunchPolicy(current: winner, others: [loser], isLoginLaunch: isLoginLaunch)
          == .run(opensWindow: !isLoginLaunch))
      #expect(
        LaunchPolicy(current: loser, others: [winner], isLoginLaunch: isLoginLaunch)
          == .handOver(to: winner, opensWindow: !isLoginLaunch))
    }
  }
}
