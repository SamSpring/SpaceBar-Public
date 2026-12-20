import Foundation
import Testing
@testable import SpacersCore

private func overflowIcon(_ bundle: String, _ x: Double, _ width: Double, top: Double = 0, height: Double = 30) -> LayoutIcon {
    LayoutIcon(bundleID: bundle, appName: "Test", identifier: "", label: "",
        displayID: "main", left: x, top: top, width: width, height: height)
}

private struct OverflowFixture {
    var before = overflowIcon("own", 1179, 268)
    var after = overflowIcon("own", 1113, 334)
    var old = [overflowIcon("A", 566, 26), overflowIcon("B", 592, 33),
        overflowIcon("C", 625, 26), overflowIcon("D", 651, 26),
        overflowIcon("stats", 677, 125), overflowIcon("right", 1447, 24)]
    var new = [overflowIcon("A", 525, 26), overflowIcon("B", 518, 33),
        overflowIcon("C", 559, 26), overflowIcon("D", 585, 26),
        overflowIcon("stats", 611, 125), overflowIcon("right", 1447, 24),
        overflowIcon("com.apple.MenuBarAgent", 534, 17.5, top: 1, height: 27)]
    var matches: [UUID: UUID] { Dictionary(uniqueKeysWithValues: zip(old, new).map { ($0.id, $1.id) }) }
    func verify(matches explicit: [UUID: UUID]? = nil) -> FlexResizeResult {
        FlexNativeOverflow.verifyGrowth(originalLength: 264, requestedLength: 330,
            before: before, after: after, othersBefore: old, othersAfter: new, matches: explicit ?? matches)
    }
}

@Test func capturedNativeOverflowAllowsCenteringOnlyThroughTheSeparatePolicy() {
    let f = OverflowFixture()
    #expect(FlexResizeSafety.verifyGrowth(originalLength: 264, requestedLength: 330,
        before: f.before, after: f.after, othersBefore: f.old, othersAfter: f.new) == .retry)
    #expect(FlexNativeOverflow.isRecognized(spacer: f.after, others: f.new))
    #expect(FlexNativeOverflow.hiddenCount(spacer: f.after, others: f.new) == 2)
    #expect(f.verify() == .applied)
}

@Test func nativeOverflowCanContinueGrowingWithoutNeedingACoherentHiddenGroup() {
    let f = OverflowFixture()
    var next = f.new
    // The hidden group and native control stay at the boundary. All visible
    // left neighbors move by the requested delta; right neighbors stay fixed.
    for i in 2...4 { next[i].left -= 8 }
    let own = overflowIcon("own", 1105, 342)
    let matches = Dictionary(uniqueKeysWithValues: zip(f.new, next).map { ($0.id, $1.id) })
    #expect(FlexNativeOverflow.verifyGrowth(originalLength: 330, requestedLength: 338,
        before: f.after, after: own, othersBefore: f.new, othersAfter: next, matches: matches) == .applied)
}

@Test func nativeOverflowAllowsAnAlreadyHiddenProxyToDisappearWithoutLosingVisibleOrder() {
    // Live capture: the hidden 23 pt item disappeared behind a control
    // already shared with two other hidden items. Stats moved left as a unit.
    let before = overflowIcon("own", 1077, 504)
    let after = overflowIcon("own", 979, 602)
    let old = [overflowIcon("retrolemetry", 306, 26), overflowIcon("blackout", 306, 26),
        overflowIcon("dock", 309, 23), overflowIcon("sidek", 340, 26),
        overflowIcon("launcher", 366, 26), overflowIcon("docker", 392, 33),
        overflowIcon("divider", 425, 16), overflowIcon("stats", 441, 131),
        overflowIcon("right", 1581, 24), overflowIcon("com.apple.MenuBarAgent", 315, 18, top: 1, height: 27)]
    var next = old
    for (index, left) in [(0, 309.0), (1, 309), (3, 309), (4, 309), (5, 302), (6, 319), (7, 343), (9, 318)] {
        next[index].left = left
    }
    next[9].identifier = "menu-bar-overflow-indicator"
    let remaining = next.filter { $0.id != old[2].id }
    func verify(_ icons: [LayoutIcon], invalidated: Set<UUID>) -> FlexResizeResult {
        let matches = Dictionary(uniqueKeysWithValues: icons.map { ($0.id, $0.id) })
        return FlexNativeOverflow.verifyGrowth(originalLength: 500, requestedLength: 598,
            before: before, after: after, othersBefore: old, othersAfter: icons, matches: matches,
            invalidatedOverflowObjects: invalidated)
    }
    #expect(verify(remaining, invalidated: [old[2].id]) == .applied)
    #expect(verify(remaining, invalidated: []) == .retry)
    #expect(verify(remaining.filter { $0.id != old[4].id }, invalidated: [old[2].id, old[4].id]) == .retry)
}

@Test func overflowMayResolveWhenTheNativeMenuBoundaryMovesLeft() {
    let f = OverflowFixture()
    var next = f.new.dropLast().map { $0 }
    next[0].left = 499; next[1].left = 525
    for i in 2...4 { next[i].left -= 1 }
    let own = overflowIcon("own", 1112, 335)
    let matches = Dictionary(uniqueKeysWithValues: zip(f.new, next).map { ($0.id, $1.id) })
    #expect(FlexResizeSafety.isCoherent([own] + next))
    #expect(FlexNativeOverflow.verifyGrowth(originalLength: 330, requestedLength: 331,
        before: f.after, after: own, othersBefore: f.new, othersAfter: next, matches: matches) == .applied)
}

@Test func actualVisibleReorderingIsStillAStopWithNativeOverflow() {
    var f = OverflowFixture()
    let original = f.matches
    let left = f.new[2].left
    f.new[2].left = f.new[3].left; f.new[3].left = left
    #expect(f.verify(matches: original) == .unsafeOrder)
}

@Test func overflowNeverAuthorizesMovingRightIconsOrTheSpacerAnchor() {
    var f = OverflowFixture()
    f.new[5].left += 8
    #expect(f.verify() == .retry)
    f = OverflowFixture(); f.after.left += 8
    #expect(f.verify() == .retry)
    f = OverflowFixture(); f.after = f.before
    #expect(f.verify() == .retry)
}

@Test func overflowRequiresEveryNativeObjectWithUniqueVerifiedOwnership() {
    let f = OverflowFixture()
    var partial = f.matches; partial.removeValue(forKey: f.old[0].id)
    #expect(f.verify(matches: partial) == .retry)
    var duplicate = f.matches; duplicate[f.old[0].id] = duplicate[f.old[1].id]
    #expect(f.verify(matches: duplicate) == .retry)
    var missing = f; missing.new.removeFirst()
    #expect(missing.verify(matches: f.matches) == .retry)
    var foreign = f; foreign.new[0].bundleID = "different-owner"
    #expect(foreign.verify() == .retry)
    var extra = f; extra.new.append(overflowIcon("new-app", 1800, 20))
    #expect(extra.verify(matches: f.matches) == .retry)
}

@Test func unrelatedOverlapsCannotBeMistakenForNativeOverflow() {
    var f = OverflowFixture()
    f.new[6].bundleID = "other-app"
    #expect(!FlexNativeOverflow.isRecognized(spacer: f.after, others: f.new))
    #expect(f.verify() == .retry)
    f = OverflowFixture(); f.new[6].height = 30
    #expect(f.verify() == .retry)
    f = OverflowFixture(); f.new.append(overflowIcon("nonleading", 400, 20))
    #expect(!FlexNativeOverflow.isRecognized(spacer: f.after, others: f.new))
    f = OverflowFixture(); f.new[3].left = f.new[2].left
    #expect(f.verify() == .retry)
    f = OverflowFixture(); f.new.append(f.new[0])
    #expect(f.verify() == .retry)
}

@Test func previousFlexSettingsRemainOptedOutUntilExplicitlyChanged() throws {
    let json = Data("{\"isEnabled\":true,\"minimumWidth\":428,\"maximumWidth\":3000,\"minimumGap\":6}".utf8)
    let previous = try JSONDecoder().decode(FlexSettings.self, from: json)
    #expect(previous.allowsLeftOverflow == nil)
    var item = ItemConfiguration(kind: .flexSpacer)
    item.flex = previous; item.width = 264
    let original = item
    item.flex?.allowsLeftOverflow = true
    let config = Configuration(items: [item])
    try config.validate()
    let restored = try JSONDecoder().decode(Configuration.self, from: JSONEncoder().encode(config))
    #expect(restored.items[0].id == original.id)
    #expect(restored.items[0].autosaveName == original.autosaveName)
    #expect(restored.items[0].width == 264)
    #expect(restored.items[0].flex?.allowsLeftOverflow == true)
    var roundTrip = restored.items[0]; roundTrip.flex?.allowsLeftOverflow = nil
    #expect(roundTrip == original)
}

@Test func liveActivityBesideOverflowDoesNotBlockGrowthOrMaskReordering() {
    let before = overflowIcon("own", 1060, 492)
    let after = overflowIcon("own", 1008, 544)
    var pill = overflowIcon("com.apple.MenuBarAgent", 457, 51, top: 3, height: 24)
    pill.identifier = "live-activity-pill-com.apple.accessibility.AXVisualSupportAgent"
    var control = overflowIcon("com.apple.MenuBarAgent", 523, 18, top: 1, height: 27)
    control.identifier = "menu-bar-overflow-indicator"
    let old = [pill, control, overflowIcon("stats", 420, 120), overflowIcon("A", 514, 26),
               overflowIcon("stats", 548, 35), overflowIcon("stats", 583, 35),
               overflowIcon("stats", 618, 35), overflowIcon("stats", 653, 35),
               overflowIcon("right", 1552, 25)]
    var new = old
    for i in 0...3 { new[i].left += 18 }
    new[4].left = 523
    new[5].left = 523
    new[6].left -= 52
    new[7].left -= 52
    var pairs = Dictionary(uniqueKeysWithValues: old.map { ($0.id, $0.id) })
    func verify() -> FlexResizeResult {
        FlexNativeOverflow.verifyGrowth(originalLength: 488, requestedLength: 540,
            before: before, after: after, othersBefore: old, othersAfter: new, matches: pairs)
    }
    #expect(FlexNativeOverflow.hiddenCount(spacer: before, others: old) == 2)
    #expect(verify() == .applied)
    new[6].left += 35
    new[7].left -= 35
    #expect(verify() == .unsafeOrder)
    new[6].left -= 35
    new[7].left += 35
    new[0].identifier = "another-item"
    #expect(verify() != .applied)
    new[0].identifier = pill.identifier
    new[0].bundleID = "third.party"
    #expect(verify() != .applied)
    new[0].bundleID = pill.bundleID
    pairs.removeValue(forKey: pill.id)
    #expect(verify() != .applied)
}

@Test func growingFromArrangeIntoOverflowKeepsTheLiveActivityAndAppOrder() {
    let before = overflowIcon("own", 1573, 28)
    let after = overflowIcon("own", 1007, 594)
    var pill = overflowIcon("com.apple.MenuBarAgent", 631, 51, top: 3, height: 24)
    pill.identifier = "live-activity-pill-com.apple.accessibility.AXVisualSupportAgent"
    var mirror = overflowIcon("com.apple.MenuBarAgent", 704, 22)
    mirror.identifier = "com.apple.menuextra.screen-mirroring"
    var control = overflowIcon("com.apple.MenuBarAgent", 253, 18, top: 1, height: 27)
    control.identifier = "menu-bar-overflow-indicator"
    var old = [pill, mirror, overflowIcon("A", 740, 26), overflowIcon("B", 766, 26),
               overflowIcon("C", 844, 19), overflowIcon("D", 863, 26), overflowIcon("right", 1601, 25)]
    var new = old
    new[0].left = 187
    new[0].id = UUID()
    new[1] = control
    new[2].left = 244
    new[3].left = 244
    new[4].left = 278
    new[5].left = 297
    var pairs = Dictionary(uniqueKeysWithValues: old.dropFirst(2).map { ($0.id, $0.id) })
    func verify() -> FlexResizeResult {
        FlexNativeOverflow.verifyGrowth(originalLength: 24, requestedLength: 590,
            before: before, after: after, othersBefore: old, othersAfter: new, matches: pairs)
    }
    #expect(verify() == .applied)
    old[1].identifier = "other-control"
    #expect(verify() != .applied)
    old[1] = mirror
    new[0].identifier += "-different"
    #expect(verify() != .applied)
    new[0].identifier = pill.identifier
    new[1].identifier = ""
    #expect(verify() != .applied)
    new[1] = control
    pairs.removeValue(forKey: old[2].id)
    #expect(verify() != .applied)
}
