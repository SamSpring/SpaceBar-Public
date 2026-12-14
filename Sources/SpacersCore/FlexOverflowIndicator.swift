import Foundation

/// macOS can move its overflow indicator between otherwise ordered status
/// objects during a resize. The native adapter marks that control using its
/// actual AX identifier plus verified proxy/owner continuity. Never infer it
/// from a small frame, label, or a generic system bundle alone.
enum FlexOverflowIndicator {
    // Some native reads omit the AX identifier. Require one matched,
    // anonymous host control in a fully occupied 32 pt slot on both reads.
    private static func anonymousSlot(in items: [LayoutIcon], spacer: LayoutIcon) -> LayoutIcon? {
        let indices = items.indices.filter { i in
            let item = items[i]
            return item.identifier.hasPrefix("SpaceBar.Resize.AnonymousSystem.") &&
                item.width == 18 && item.height == 27 && item.top == spacer.top + 1 &&
                spacer.height == 30 && i > 0 && i + 1 < items.count &&
                items[i - 1].left + items[i - 1].width == item.left - 7 &&
                items[i + 1].left == item.left + item.width + 7
        }
        return indices.count == 1 ? items[indices[0]] : nil
    }

    static func verifyRelocation(originalLength: Double, requestedLength: Double,
        before: LayoutIcon, after: LayoutIcon, othersBefore: [LayoutIcon], othersAfter: [LayoutIcon]) -> FlexResizeResult? {
        let old = othersBefore.sorted { $0.left < $1.left }
        let new = othersAfter.sorted { $0.left < $1.left }
        var oldMarkers = old.filter { $0.identifier.hasPrefix("SpaceBar.Resize.Overflow.") }
        var newMarkers = new.filter { $0.identifier.hasPrefix("SpaceBar.Resize.Overflow.") }
        if oldMarkers.isEmpty && newMarkers.isEmpty {
            guard let prior = anonymousSlot(in: old, spacer: before),
                  let next = anonymousSlot(in: new, spacer: after),
                  prior.identifier == next.identifier else { return nil }
            // Remove the system slot from both coordinate spaces. Every
            // paired app must then move by exactly the requested growth
            // on the left, or stay fixed on the right.
            func normalized(_ item: LayoutIcon, _ slot: LayoutIcon, _ spacer: LayoutIcon) -> Double {
                if item.left >= spacer.left + spacer.width { return item.left }
                return item.left - spacer.left + (item.left < slot.left ? 32 : 0)
            }
            let lhs = old.filter { $0.id != prior.id }, rhs = new.filter { $0.id != next.id }
            guard abs(after.left + after.width - before.left - before.width) <= 0.5,
                  abs(after.width - before.width - requestedLength + originalLength) <= 0.5,
                  zip(lhs, rhs).allSatisfy({ a, b in
                      abs(normalized(a, prior, before) - normalized(b, next, after)) <= 0.5 &&
                      a.width == b.width && a.height == b.height && a.top == b.top
                  }) else { return nil }
            oldMarkers = [prior]
            newMarkers = [next]
        }
        guard oldMarkers.count == 1, newMarkers.count == 1,
              let marker = oldMarkers.first, let moved = newMarkers.first,
              marker.identifier == moved.identifier,
              old.count == new.count, !old.isEmpty,
              (old + new).allSatisfy({ $0.identifier.hasPrefix("SpaceBar.Resize.") }),
              Set(old.map(\.identifier)).count == old.count,
              Set(new.map(\.identifier)).count == new.count,
              Set(old.map(\.identifier)) == Set(new.map(\.identifier)) else { return nil }
        for (control, spacer) in [(marker, before), (moved, after)] {
            guard control.bundleID == "com.apple.MenuBarAgent",
                  control.displayID == spacer.displayID,
                  [control.top, control.height].allSatisfy(\.isFinite),
                  control.width <= 32, control.height >= spacer.height - 8,
                  control.height <= spacer.height - 1, control.top >= spacer.top - 1,
                  control.top + control.height <= spacer.top + spacer.height + 1,
                  control.left + control.width < spacer.left else { return nil }
        }
        guard abs(marker.width - moved.width) <= 0.5,
              abs(marker.height - moved.height) <= 0.5,
              old.firstIndex(where: { $0.identifier == marker.identifier }) !=
                new.firstIndex(where: { $0.identifier == moved.identifier }) else { return nil }
        let remainingOld = old.filter { $0.identifier != marker.identifier }
        let remainingNew = new.filter { $0.identifier != moved.identifier }
        guard remainingOld.map(\.identifier) == remainingNew.map(\.identifier) else { return nil }
        var widthsStable = true
        for (item, counterpart) in zip(remainingOld, remainingNew) {
            guard item.bundleID == counterpart.bundleID,
                  item.displayID == counterpart.displayID else { return nil }
            let staysLeft = item.left + item.width <= before.left + 1 &&
                counterpart.left + counterpart.width <= after.left + 1
            let staysRight = item.left >= before.left + before.width - 1 &&
                counterpart.left >= after.left + after.width - 1
            guard staysLeft || staysRight else { return .unsafeOrder }
            if abs(item.width - counterpart.width) > 0.5 { widthsStable = false }
        }
        let sizeApplied = abs(after.width - before.width - requestedLength + originalLength) <= 2
        let anchorStable = abs(after.left + after.width - before.left - before.width) <= 2
        return widthsStable && sizeApplied && anchorStable ? .applied : .retry
    }
}
