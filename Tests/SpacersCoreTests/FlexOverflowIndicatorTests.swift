import Foundation
import Testing
@testable import SpacersCore

private func indicatorIcon(_ bundle: String, _ x: Double, _ width: Double,
                           identifier: String = "", top: Double = 0, height: Double = 30) -> LayoutIcon {
    LayoutIcon(bundleID: bundle, appName: "Test", identifier: identifier, label: "",
        displayID: "main", left: x, top: top, width: width, height: height)
}

private struct IndicatorFixture {
    // Sanitized subset of the 11 November native stop: the indicator moves
    // across Docker and one Stats item; every other verified object stays in
    // its relative order. The native host grows exactly 98 pt at a fixed edge.
    var before = indicatorIcon("own", 1116, 426)
    var after = indicatorIcon("own", 1018, 524)
    var old = [indicatorIcon("A", 345, 26), indicatorIcon("B", 371, 26),
        indicatorIcon("com.apple.MenuBarAgent", 404, 18, identifier: "menu-bar-overflow-indicator", top: 1, height: 27),
        indicatorIcon("docker", 429, 33), indicatorIcon("stats", 462, 127),
        indicatorIcon("stats", 589, 35), indicatorIcon("stats", 624, 35),
        indicatorIcon("right", 1542, 24), indicatorIcon("clock", 2422, 118)]
    var new = [indicatorIcon("A", 247, 26), indicatorIcon("B", 273, 26),
        indicatorIcon("com.apple.MenuBarAgent", 466, 18, identifier: "menu-bar-overflow-indicator", top: 1, height: 27),
        indicatorIcon("docker", 299, 33), indicatorIcon("stats", 332, 127),
        indicatorIcon("stats", 491, 35), indicatorIcon("stats", 526, 35),
        indicatorIcon("right", 1542, 24), indicatorIcon("clock", 2419.5, 118)]
    var matches: [UUID: UUID] { Dictionary(uniqueKeysWithValues: zip(old, new).map { ($0.id, $1.id) }) }
    func verify(matches: [UUID: UUID]? = nil) -> FlexResizeResult {
        let paired = FlexResizeSafety.withProxyContinuity(before: old, after: new, matches: matches ?? self.matches)
        return FlexResizeSafety.verifyGrowth(originalLength: 422, requestedLength: 520,
            before: before, after: after, othersBefore: paired.before, othersAfter: paired.after)
    }
}

@Test func capturedNativeOverflowIndicatorRelocationDoesNotPauseCenter() {
    let f = IndicatorFixture()
    #expect(FlexResizeSafety.isCoherent([f.before] + f.old))
    #expect(FlexResizeSafety.isCoherent([f.after] + f.new))
    #expect(f.verify() == .applied)
    #expect(f.after.left + f.after.width / 2 == 1280)
    #expect(f.old[2].identifier == "menu-bar-overflow-indicator") // No saved identity mutation.
}

@Test func indicatorGeometryOrLabelAloneCannotBypassTheOrderCheck() {
    var f = IndicatorFixture()
    #expect(f.verify(matches: [:]) == .unsafeOrder)
    f.old[2].identifier = ""; f.new[2].identifier = ""
    f.old[2].label = "Show Hidden Menu Bar Items"; f.new[2].label = f.old[2].label
    #expect(f.verify() == .unsafeOrder)
    f = IndicatorFixture()
    f.new[2].identifier = "another-control"
    #expect(f.verify() == .unsafeOrder)
    f = IndicatorFixture()
    f.old[2].bundleID = "third-party"; f.new[2].bundleID = "third-party"
    #expect(f.verify() == .unsafeOrder)
}

@Test func relocatingIndicatorStillRequiresEveryNativeObjectToBeVerified() {
    let f = IndicatorFixture()
    for index in [0, 2, 5, 8] {
        var partial = f.matches; partial.removeValue(forKey: f.old[index].id)
        #expect(f.verify(matches: partial) != .applied)
    }
    var duplicate = f.matches; duplicate[f.old[0].id] = duplicate[f.old[1].id]
    #expect(f.verify(matches: duplicate) != .applied)
    var missing = f; missing.new.removeLast()
    #expect(missing.verify(matches: f.matches) != .applied)
}

@Test func actualApplicationReorderingStillPausesEvenIfTheIndicatorAlsoMoves() {
    var f = IndicatorFixture()
    f.new[4].left = 299; f.new[3].left = 426 // Coherent swap of the 127/33 pt objects.
    #expect(FlexResizeSafety.isCoherent([f.after] + f.new))
    #expect(f.verify() == .unsafeOrder)
    f.after = f.before
    #expect(f.verify() == .unsafeOrder) // Own lag cannot hide a genuine swap.
}

@Test func indicatorExceptionDoesNotAllowAnIconToCrossTheSpacer() {
    var f = IndicatorFixture()
    f.new[7].left = 800 // Keeps relative other-object order, crosses the spacer.
    #expect(FlexResizeSafety.isCoherent([f.after] + f.new))
    #expect(f.verify() == .unsafeOrder)
    f = IndicatorFixture(); f.new[2].left = 1800
    #expect(f.verify() == .unsafeOrder)
}

@Test func changingWidthsAndUnsettledOwnFramesRetryRatherThanApproveOrPause() {
    var f = IndicatorFixture(); f.new[4].width = 126
    #expect(f.verify() == .retry)
    f = IndicatorFixture(); f.after = f.before
    #expect(f.verify() == .retry)
    f = IndicatorFixture(); f.after.left -= 3
    #expect(f.verify() == .retry)
}

@Test func malformedOrMultipleIndicatorsDoNotGetAnOrderException() {
    var f = IndicatorFixture(); f.new[2].height = 30
    #expect(f.verify() == .unsafeOrder)
    f = IndicatorFixture()
    f.old.append(indicatorIcon("com.apple.MenuBarAgent", 700, 18, identifier: "menu-bar-overflow-indicator", top: 1, height: 27))
    f.new.append(indicatorIcon("com.apple.MenuBarAgent", 602, 18, identifier: "menu-bar-overflow-indicator", top: 1, height: 27))
    #expect(f.verify() != .applied)
    f = IndicatorFixture(); f.new[2].left = f.new[5].left
    #expect(f.verify() == .retry) // Overlapping native reads remain unproven.
}

@Test func anonymousSystemSlotMustExplainEveryPositionDuringStatsRelocation() {
    var f = IndicatorFixture()
    f.before = indicatorIcon("own", 1095, 468)
    f.after = indicatorIcon("own", 997, 566)
    f.old = [indicatorIcon("stats", 558, 35),
        indicatorIcon("com.apple.MenuBarAgent", 600, 18, top: 1, height: 27),
        indicatorIcon("stats", 625, 35), indicatorIcon("stats", 660, 35),
        indicatorIcon("stats", 695, 59), indicatorIcon("clock", 1563, 26)]
    f.new = [indicatorIcon("stats", 460, 35),
        indicatorIcon("com.apple.MenuBarAgent", 572, 18, top: 1, height: 27),
        indicatorIcon("stats", 495, 35), indicatorIcon("stats", 530, 35),
        indicatorIcon("stats", 597, 59), indicatorIcon("clock", 1563, 26)]
    #expect(f.verify() == .applied)
    var changed = f
    changed.new[5].left += 2
    #expect(changed.verify() == .unsafeOrder)
    changed = f
    changed.new[2].left = 530
    changed.new[3].left = 495
    #expect(changed.verify() == .unsafeOrder)
    changed = f
    changed.new[1].left += 1
    #expect(changed.verify() == .unsafeOrder)
    changed = f
    changed.new[1].identifier = "unrelated-control"
    #expect(changed.verify() != .applied)
    var partial = f.matches
    partial.removeValue(forKey: f.old[3].id)
    #expect(f.verify(matches: partial) != .applied)
}
