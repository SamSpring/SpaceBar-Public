import Foundation
import Testing
@testable import SpacersCore

private func removedIcon(_ bundle: String, _ x: Double, _ width: Double,
                         identifier: String = "", top: Double = 0, height: Double = 30) -> LayoutIcon {
    LayoutIcon(bundleID: bundle, appName: "Test", identifier: identifier, label: "",
        displayID: "main", left: x, top: top, width: width, height: height)
}
private struct RemovedOverflowFixture {
    // Captured 28 November: native overflow destroys two leading proxies,
    // while Codex becomes the visible control's stacked hidden item. All
    // remaining visible left items shift by 98 pt, right items stay fixed.
    var before = removedIcon("own", 1078, 502)
    var after = removedIcon("own", 980, 600)
    var old = [removedIcon("A", 228, 26), removedIcon("B", 254, 23),
        removedIcon("C", 277, 26), removedIcon("D", 303, 26),
        removedIcon("E", 329, 26), removedIcon("stats", 355, 127),
        removedIcon("right", 1580, 24)]
    var new = [removedIcon("C", 171, 26), removedIcon("D", 205, 26),
        removedIcon("E", 231, 26), removedIcon("stats", 257, 127),
        removedIcon("right", 1580, 24),
        removedIcon("com.apple.MenuBarAgent", 180, 18, identifier: "menu-bar-overflow-indicator", top: 1, height: 27)]
    var matches: [UUID: UUID] { Dictionary(uniqueKeysWithValues: zip(old.dropFirst(2), new).map { ($0.id, $1.id) }) }
    var invalidated: Set<UUID> { Set(old.prefix(2).map(\.id)) }
    func verify(invalidated: Set<UUID>? = nil, matches: [UUID: UUID]? = nil) -> FlexResizeResult {
        FlexNativeOverflow.verifyGrowth(originalLength: 498, requestedLength: 596,
            before: before, after: after, othersBefore: old, othersAfter: new,
            matches: matches ?? self.matches, invalidatedOverflowObjects: invalidated ?? self.invalidated)
    }
}

@Test func capturedInvalidatedLeadingOverflowPrefixCanStayCentered() {
    let f = RemovedOverflowFixture()
    #expect(FlexResizeSafety.isCoherent([f.before] + f.old))
    #expect(!FlexResizeSafety.isCoherent([f.after] + f.new))
    #expect(f.verify() == .applied)
    #expect(f.after.left + f.after.width / 2 == 1280)
    #expect(f.verify(invalidated: []) == .retry) // No native proof: previous policy remains conservative.
}

@Test func overflowRemovalRequiresEveryMissingProxyToBeConfirmed() {
    let f = RemovedOverflowFixture()
    #expect(f.verify(invalidated: [f.old[0].id]) == .retry)
    #expect(f.verify(invalidated: f.invalidated.union([UUID()])) == .retry)
    var partial = f.matches; partial.removeValue(forKey: f.old[3].id)
    #expect(f.verify(matches: partial) == .retry)
    var extra = f; extra.new.append(removedIcon("new-app", 1800, 20))
    #expect(extra.verify() == .retry)
}

@Test func missingMiddleOrRightObjectsAreNeverTreatedAsOverflow() {
    var f = RemovedOverflowFixture()
    f.old.insert(removedIcon("visible-before-prefix", 202, 26), at: 0)
    f.new.insert(removedIcon("visible-before-prefix", 104, 26), at: 0)
    var pairs = Dictionary(uniqueKeysWithValues: zip(f.old.dropFirst(3), f.new.dropFirst()).map { ($0.id, $1.id) })
    pairs[f.old[0].id] = f.new[0].id
    #expect(f.verify(invalidated: Set(f.old[1...2].map(\.id)), matches: pairs) == .retry)
    f = RemovedOverflowFixture()
    f.new.remove(at: 4)
    #expect(f.verify(invalidated: f.invalidated.union([f.old[6].id])) == .retry)
}

@Test func invalidatedPrefixCannotHideAVisibleReorderOrAnchorMove() {
    var f = RemovedOverflowFixture()
    f.new[1].left = 231; f.new[2].left = 205
    #expect(f.verify() == .unsafeOrder)
    f = RemovedOverflowFixture(); f.after.left += 3
    #expect(f.verify() == .retry)
    f = RemovedOverflowFixture(); f.new[4].left += 3
    #expect(f.verify() == .retry)
    f = RemovedOverflowFixture(); f.new[3].width -= 3
    #expect(f.verify() == .retry)
}

@Test func disappearanceRequiresTheExactSystemOverflowControlAndCoveredGeometry() {
    var f = RemovedOverflowFixture(); f.new[5].identifier = ""
    #expect(f.verify() == .retry)
    f = RemovedOverflowFixture(); f.new[5].bundleID = "third-party"
    #expect(f.verify() == .retry)
    f = RemovedOverflowFixture(); f.old[1].left = 340
    #expect(f.verify() == .retry)
    f = RemovedOverflowFixture(); f.old[0].bundleID = "com.apple.MenuBarAgent"
    #expect(f.verify() == .retry)
}

@Test func anAlreadyHiddenLeadingPrefixMayBeInvalidatedOnFurtherGrowth() {
    var f = RemovedOverflowFixture()
    f.before = removedIcon("own", 1018, 562)
    f.old[0].left = 183; f.old[1].left = 186
    for i in 2...5 { f.old[i].left -= 60 }
    f.old.append(removedIcon("com.apple.MenuBarAgent", 192, 18,
        identifier: "menu-bar-overflow-indicator", top: 1, height: 27))
    #expect(FlexNativeOverflow.isRecognized(spacer: f.before, others: f.old))
    #expect(FlexNativeOverflow.verifyGrowth(originalLength: 558, requestedLength: 596,
        before: f.before, after: f.after, othersBefore: f.old, othersAfter: f.new,
        matches: f.matches, invalidatedOverflowObjects: f.invalidated) == .applied)
}

@Test func capturedNativePrefixRemovalCanOmitTheOverflowControl() {
    var f = RemovedOverflowFixture()
    f.before.left = 1092; f.before.width = 474
    f.after.left = 994; f.after.width = 572
    for i in f.old.indices { f.old[i].left += 14 }
    // Build 44's native failure: all retained objects translate exactly by
    // 98 pt, including the first. The system omits the two invalidated proxies
    // and its overflow control; remaining frames are completely coherent.
    f.new.removeLast()
    for i in f.new.indices { f.new[i].left = f.old[i + 2].left - (i < 4 ? 98 : 0) }
    #expect(FlexResizeSafety.isCoherent([f.before] + f.old))
    #expect(FlexResizeSafety.isCoherent([f.after] + f.new))
    #expect(FlexNativeOverflow.verifyGrowth(originalLength: 470, requestedLength: 568,
        before: f.before, after: f.after, othersBefore: f.old, othersAfter: f.new,
        matches: f.matches, invalidatedOverflowObjects: f.invalidated) == .applied)
    #expect(FlexNativeOverflow.verifyGrowth(originalLength: 470, requestedLength: 568,
        before: f.before, after: f.after, othersBefore: f.old, othersAfter: f.new,
        matches: f.matches) == .retry)
    f.new[0].left += 3
    #expect(FlexNativeOverflow.verifyGrowth(originalLength: 470, requestedLength: 568,
        before: f.before, after: f.after, othersBefore: f.old, othersAfter: f.new,
        matches: f.matches, invalidatedOverflowObjects: f.invalidated) == .retry)
}

@Test func multipleNativeMenuExtrasCanEnterOverflowTogether() {
    var f = RemovedOverflowFixture()
    for i in 0...1 {
        f.old[i].bundleID = "com.apple.MenuBarAgent"
        f.old[i].identifier = "com.apple.menuextra.test-\(i)"
    }
    #expect(f.verify(invalidated: []) == .applied)
    var changed = f
    changed.old[1].identifier = changed.old[0].identifier
    #expect(changed.verify(invalidated: []) == .retry)
    changed = f
    changed.old[0].bundleID = "third.party"
    #expect(changed.verify(invalidated: []) == .retry)
    changed = f
    changed.new[5].identifier = ""
    #expect(changed.verify(invalidated: []) == .retry)
    changed = f
    changed.new[1].left = 231
    changed.new[2].left = 205
    #expect(changed.verify(invalidated: []) == .unsafeOrder)
    changed = f
    changed.new[4].left += 10
    #expect(changed.verify(invalidated: []) == .retry)
}

@Test func mixedOverflowStillRequiresAppInvalidationAndLeadingGeometry() {
    var f = RemovedOverflowFixture()
    f.old[1].bundleID = "com.apple.MenuBarAgent"
    f.old[1].identifier = "com.apple.menuextra.volume"
    let proof: Set<UUID> = [f.old[0].id]
    #expect(f.verify(invalidated: proof) == .applied)
    #expect(f.verify(invalidated: []) == .retry)
    f.old[1].left = 1610
    #expect(f.verify(invalidated: proof) == .retry)
}

@Test func nativeMenuExtraCanBeRecreatedBehindAnExistingChevron() {
    var f = RemovedOverflowFixture()
    f.before = removedIcon("own", 1018, 562)
    f.old[0].left = 183; f.old[1].left = 186
    for i in 2...5 { f.old[i].left -= 60 }
    f.old.append(removedIcon("com.apple.MenuBarAgent", 192, 18,
        identifier: "menu-bar-overflow-indicator", top: 1, height: 27))
    for i in 0...2 {
        f.old[i].bundleID = "com.apple.MenuBarAgent"
        f.old[i].identifier = "com.apple.menuextra.test-\(i)"
    }
    f.new[0].bundleID = f.old[2].bundleID
    f.new[0].identifier = f.old[2].identifier
    var pairs = f.matches
    pairs.removeValue(forKey: f.old[2].id)
    func verify() -> FlexResizeResult {
        FlexNativeOverflow.verifyGrowth(originalLength: 558, requestedLength: 596,
            before: f.before, after: f.after, othersBefore: f.old, othersAfter: f.new, matches: pairs)
    }
    #expect(verify() == .applied)
    f.new[0].identifier = "com.apple.menuextra.different"
    #expect(verify() == .retry)
}

@Test func retainedHiddenProxyCanPrecedeAnOmittedSystemItem() {
    var f = RemovedOverflowFixture()
    f.old[1].bundleID = "com.apple.MenuBarAgent"
    f.old[1].identifier = "com.apple.menuextra.test"
    var pairs = f.matches
    let retained = removedIcon("A", 171, 26)
    f.new.append(retained)
    pairs[f.old[0].id] = retained.id
    #expect(f.verify(invalidated: [], matches: pairs) == .applied)
    f.new[6].left = 130
    #expect(f.verify(invalidated: [], matches: pairs) != .applied)
}

@Test func namedSystemItemsCanLeaveOnlyTheChevronBehind() {
    var f = RemovedOverflowFixture()
    for i in 0...2 {
        f.old[i].bundleID = "com.apple.MenuBarAgent"
        f.old[i].identifier = "com.apple.menuextra.test-\(i)"
    }
    var pairs = f.matches
    pairs.removeValue(forKey: f.old[2].id)
    f.new.removeFirst()
    // The projected end at 205 lies outside the chevron ending at 198.
    #expect(f.verify(invalidated: [], matches: pairs) == .retry)
    f.old[2].width = 19
    #expect(f.verify(invalidated: [], matches: pairs) == .applied)
    f.new.removeLast()
    #expect(f.verify(invalidated: [], matches: pairs) == .retry)
}
