import Foundation
import Testing
@testable import SpacersCore

@Test func sliderTakeoverRevokesAnAlreadyStagedAutomaticGrowth() throws {
    var ownership = FlexResizeOwnership()
    let id = UUID()
    let oldRequest = ownership.begin(itemID: id, original: 498, target: 596)
    let old = try #require(oldRequest)
    var liveWidth = old.targetWidth
    ownership.markStaged(old)
    // Mouse-down restores the staged growth before slider tracking starts.
    if let rollback = ownership.cancel(currentWidth: liveWidth) { liveWidth = rollback.originalWidth }
    #expect(liveWidth == 498)
    #expect(!ownership.owns(old))
    // The old verification resumes after a newer manually chosen width.
    liveWidth = 558
    if ownership.owns(old) { liveWidth = old.originalWidth }
    #expect(liveWidth == 558)
    let oldFinished = ownership.finish(old)
    #expect(!oldFinished)
}

@Test func supersededVerificationCannotClearOrRollBackANewerResize() throws {
    var ownership = FlexResizeOwnership()
    let id = UUID()
    let oldRequest = ownership.begin(itemID: id, original: 498, target: 596)
    let old = try #require(oldRequest)
    _ = ownership.cancel(currentWidth: 498)
    let newRequest = ownership.begin(itemID: id, original: 498, target: 596)
    let newer = try #require(newRequest)
    #expect(old != newer) // Same native size and item still need a fresh owner.
    ownership.markStaged(newer)
    let oldFinished = ownership.finish(old)
    #expect(!oldFinished)
    #expect(ownership.owns(newer))
    let newFinished = ownership.finish(newer)
    #expect(newFinished)
}

@Test func takeoverLeavesAChangedOrNotYetStagedNativeWidthAlone() throws {
    var ownership = FlexResizeOwnership()
    let id = UUID()
    let firstRequest = ownership.begin(itemID: id, original: 498, target: 596)
    _ = try #require(firstRequest)
    let canceled = ownership.cancel(currentWidth: 596)
    #expect(canceled == nil) // Capacity scan had not applied anything.
    let request = ownership.begin(itemID: id, original: 498, target: 596)
    let active = try #require(request)
    ownership.markStaged(active)
    let rollback = ownership.cancel(currentWidth: 24)
    #expect(rollback == nil) // Arrange already supplied a newer size.
    #expect(!ownership.owns(active))
}

@Test func onlyOneValidResizeCanOwnNativeWritesAtATime() throws {
    var ownership = FlexResizeOwnership()
    let id = UUID()
    let invalidOriginal = ownership.begin(itemID: id, original: .nan, target: 596)
    #expect(invalidOriginal == nil)
    let invalidTarget = ownership.begin(itemID: id, original: 498, target: 0)
    #expect(invalidTarget == nil)
    let request = ownership.begin(itemID: id, original: 1, target: 596)
    let active = try #require(request)
    let concurrent = ownership.begin(itemID: UUID(), original: 498, target: 558)
    #expect(concurrent == nil)
    ownership.markStaged(active)
    let finished = ownership.finish(active)
    #expect(finished)
    let canceled = ownership.cancel(currentWidth: 596)
    #expect(canceled == nil) // Accepted growth needs no rollback.
}
