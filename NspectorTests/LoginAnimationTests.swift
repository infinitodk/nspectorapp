import XCTest
@testable import Nspector

final class LoginAnimationTests: XCTestCase {
    func testReducedMotionUsesAStillFrameAndPausesTheTimeline() {
        let policy = LoginMotionPolicy(reduceMotion: true, isActive: true, lowPower: false, isTyping: false)
        XCTAssertTrue(policy.isPaused)
        XCTAssertEqual(policy.time(elapsed: 0), policy.time(elapsed: 900))
    }
    func testBackgroundPausesAndLowPowerAndTypingLimitFrameRate() {
        XCTAssertTrue(LoginMotionPolicy(reduceMotion: false, isActive: false, lowPower: false, isTyping: false).isPaused)
        XCTAssertEqual(LoginMotionPolicy(reduceMotion: false, isActive: true, lowPower: true, isTyping: false).frameInterval, 1.0 / 12)
        XCTAssertEqual(LoginMotionPolicy(reduceMotion: false, isActive: true, lowPower: false, isTyping: true).frameInterval, 1.0 / 18)
        XCTAssertEqual(LoginMotionPolicy(reduceMotion: false, isActive: true, lowPower: false, isTyping: false).frameInterval, 1.0 / 30)
    }
    func testScanAndConfirmationsAreBoundedAndRepeatWithoutGrowingState() {
        for step in 0...1000 {
            let time = Double(step) * 0.1
            let frame = LoginSceneFrame(time: time)
            XCTAssertTrue((0...1).contains(frame.scan))
            XCTAssertTrue((0...1).contains(frame.scanOpacity))
            XCTAssertTrue((-4...4).contains(frame.float))
            for level in 0..<3 { XCTAssertTrue((0...1).contains(frame.confirmation(for: level))) }
        }
        XCTAssertEqual(LoginSceneFrame(time: 2).scan, LoginSceneFrame(time: 11).scan, accuracy: 0.00001)
        XCTAssertLessThan(LoginSceneFrame(time: 0.5).scan, LoginSceneFrame(time: 5).scan)
        XCTAssertEqual(LoginSceneFrame(time: 1).confirmation(for: 2), 0)
        XCTAssertEqual(LoginSceneFrame(time: 6).confirmation(for: 2), 1)
    }
}
