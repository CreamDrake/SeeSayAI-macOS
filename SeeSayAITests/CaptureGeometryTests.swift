import XCTest
@testable import SeeSayAI

@MainActor
final class CaptureGeometryTests: XCTestCase {
    func testRegionOnUpperDisplayUsesNegativeQuartzY() {
        XCTAssertEqual(CaptureGeometry.quartzRect(from: CGRect(x: 0, y: 1000, width: 300, height: 200), primaryTop: 900), CGRect(x: 0, y: -300, width: 300, height: 200))
    }
    func testRegionOnLeftDisplayPreservesNegativeX() {
        let original = CGRect(x: -900, y: 200, width: 300, height: 150)
        let quartz = CaptureGeometry.quartzRect(from: original, primaryTop: 900)
        XCTAssertEqual(quartz, CGRect(x: -900, y: 550, width: 300, height: 150))
        XCTAssertEqual(CaptureGeometry.appKitRect(from: quartz, primaryTop: 900), original)
    }
    func testReverseDragClampsToDisplayBounds() {
        let bounds = CGRect(x: 0, y: 0, width: 100, height: 100)
        XCTAssertEqual(CaptureGeometry.dragRect(from: CGPoint(x: 120, y: 120), to: CGPoint(x: -20, y: -20), within: bounds), bounds)
    }
    func testFractionalCoordinatesAreNotRoundedBeforeCapture() {
        XCTAssertEqual(CaptureGeometry.quartzRect(from: CGRect(x: 0.25, y: 10.75, width: 30.5, height: 20.25), primaryTop: 900), CGRect(x: 0.25, y: 869, width: 30.5, height: 20.25))
    }
}
