import Foundation

/// macOS can move its overflow indicator between otherwise ordered status
/// objects during a resize. The native adapter marks that control using its
/// actual AX identifier plus verified proxy/owner continuity. Never infer it
/// from a small frame, label, or a generic system bundle alone.
enum FlexOverflowIndicator {
    static func verifyRelocation(originalLength: Double, requestedLength: Double,
        before: LayoutIcon, after: LayoutIcon, othersBefore: [LayoutIcon], othersAfter: [LayoutIcon]) -> FlexResizeResult? {
        let old = othersBefore.sorted { $0.left < $1.left }
        let new = othersAfter.sorted { $0.left < $1.left }
        let oldMarkers = old.filter { $0.identifier.hasPrefix("SpaceBar.Resize.Overflow.") }
        let newMarkers = new.filter { $0.identifier.hasPrefix("SpaceBar.Resize.Overflow.") }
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
