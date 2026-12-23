import XCTest
@testable import LojoMailWatch

/// Watch unit tests for the companion model. Core tests cover the mailbox rules; these confirm the Watch model starts.
@MainActor
final class WatchMailModelTests: XCTestCase {
    func testModelStartsWithoutCrashingOnAWatchSimulator() {
        let model = WatchMailModel()
        model.start()
        XCTAssertFalse(model.state.title.isEmpty)
        XCTAssertFalse(model.state.detail.isEmpty)
    }
}
