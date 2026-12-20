import Foundation

/// Native overflow keeps hidden status objects in the host, stacked behind a
/// small system control. Their invisible order cannot be read from those
/// overlapping frames. Accept only a leading hidden group, retaining every
/// verified object and checking the order/positions that remain visible.
public enum FlexNativeOverflow {
    private struct View {
        let control: UUID?
        let hidden: Set<UUID>
        var activities: [LayoutIcon] = []
    }

    public static func isRecognized(spacer: LayoutIcon, others: [LayoutIcon]) -> Bool {
        view(spacer: spacer, others: others)?.control != nil
    }

    public static func hiddenCount(spacer: LayoutIcon, others: [LayoutIcon]) -> Int {
        view(spacer: spacer, others: others)?.hidden.count ?? 0
    }

    private static func view(spacer: LayoutIcon, others: [LayoutIcon]) -> View? {
        let all = [spacer] + others
        guard Set(all.map(\.id)).count == all.count,
              all.allSatisfy({ $0.displayID == spacer.displayID &&
                  [$0.left, $0.top, $0.width, $0.height].allSatisfy(\.isFinite) && $0.width > 0 && $0.height > 0 }) else { return nil }
        func isActivity(_ icon: LayoutIcon) -> Bool {
            icon.bundleID == "com.apple.MenuBarAgent" && icon.identifier.hasPrefix("live-activity-pill-")
        }
        if FlexResizeSafety.isCoherent(all) {
            // Before overflow starts the activity already leads the status
            // items, even though there is no chevron to pin it against yet.
            let sorted = all.sorted { $0.left < $1.left }
            let leading = sorted.prefix(while: isActivity)
            // When macOS omits every hidden proxy, the verified chevron
            // itself may be the first item after the pinned activities.
            let controls = others.filter {
                $0.bundleID == "com.apple.MenuBarAgent" && $0.identifier == "menu-bar-overflow-indicator"
            }
            var view = View(control: nil, hidden: [], activities: Array(leading))
            if controls.count == 1, let control = controls.first,
               control.id == sorted.dropFirst(leading.count).first?.id,
               control.left + control.width < spacer.left, control.width <= 32,
               control.height < spacer.height, control.height >= spacer.height - 8 {
                view = View(control: control.id, hidden: [], activities: Array(leading))
            }
            return view
        }
        var candidates: [View] = []
        for control in others where control.bundleID == "com.apple.MenuBarAgent" &&
            control.width <= 32 && control.height <= spacer.height - 1 && control.height >= spacer.height - 8 &&
            control.top >= spacer.top - 1 && control.top + control.height <= spacer.top + spacer.height + 1 &&
            control.left + control.width < spacer.left {
            let end = control.left + control.width
            let hidden = Set(others.filter { icon in
                icon.id != control.id && abs(icon.left + icon.width - end) <= 2 &&
                min(icon.left + icon.width, end) - max(icon.left, control.left) > 1
            }.map(\.id))
            guard !hidden.isEmpty else { continue }
            let visible = others.filter { $0.id != control.id && !hidden.contains($0.id) }
            // macOS can pin Live Activities ahead of the chevron. A wide
            // hidden item may extend behind them, but visible frames must
            // still be disjoint. Never classify a regular icon by size.
            let activities = visible.filter { $0.left < end - 1 }.sorted { $0.left < $1.left }
            guard activities.allSatisfy({
                isActivity($0) && $0.left + $0.width <= control.left
            }),
                  FlexResizeSafety.isCoherent([spacer, control] + visible) else { continue }
            candidates.append(View(control: control.id, hidden: hidden, activities: activities))
        }
        return candidates.count == 1 ? candidates[0] : nil
    }

    public static func verifyGrowth(originalLength: Double, requestedLength: Double,
        before: LayoutIcon, after: LayoutIcon?, othersBefore: [LayoutIcon], othersAfter: [LayoutIcon],
        matches: [UUID: UUID], invalidatedOverflowObjects: Set<UUID> = []) -> FlexResizeResult {
        guard let after, after.displayID == before.displayID,
              originalLength.isFinite, requestedLength.isFinite, requestedLength > originalLength,
              abs(after.width - before.width - requestedLength + originalLength) <= 2,
              abs(after.left + after.width - before.left - before.width) <= 2,
              let oldView = view(spacer: before, others: othersBefore),
              let newView = view(spacer: after, others: othersAfter),
              oldView.control != nil || newView.control != nil || !invalidatedOverflowObjects.isEmpty else { return .retry }
        // Pinned activities follow the system control independently of the
        // spacer. Verify them in order before checking the movable icons.
        guard oldView.activities.count == newView.activities.count else { return .retry }
        let verifiedControl = othersAfter.contains {
            $0.id == newView.control && $0.identifier == "menu-bar-overflow-indicator"
        }
        for (item, other) in zip(oldView.activities, newView.activities) {
            // The host may recreate the pill when the chevron first appears.
            // Only a unique native identifier can bridge that replacement.
            let recreated = oldView.control == nil && verifiedControl && matches[item.id] == nil && !matches.values.contains(other.id) &&
                othersBefore.filter { $0.identityKey == item.identityKey }.count == 1 &&
                othersAfter.filter { $0.identityKey == other.identityKey }.count == 1
            guard matches[item.id] == other.id || recreated, item.identifier == other.identifier,
                  abs(item.width - other.width) <= 2 else { return .retry }
        }
        func movable(_ icons: [LayoutIcon], _ view: View) -> [LayoutIcon] {
            let pinned = Set(view.activities.map(\.id))
            return icons.filter { $0.id != view.control && !pinned.contains($0.id) }.sorted { $0.left < $1.left }
        }
        let oldAll = movable(othersBefore, oldView)
        let new = movable(othersAfter, newView)
        // A native menu extra can lose its AX object or get a new one
        // behind the chevron. Never infer its identity from size or title.
        let nativeBefore = Dictionary(grouping: oldAll, by: \.identityKey)
        let nativeAfter = Dictionary(grouping: new, by: \.identityKey)
        var pairedIDs = matches
        var omittedSystem = Set<UUID>()
        if verifiedControl {
            let prefix = "com.apple.menuextra."
            for item in oldAll where item.bundleID == "com.apple.MenuBarAgent" &&
                item.identifier.hasPrefix(prefix) && item.identifier.count > prefix.count &&
                nativeBefore[item.identityKey]?.count == 1 && matches[item.id] == nil &&
                item.left + item.width <= before.left + 1 {
                if let candidates = nativeAfter[item.identityKey] {
                    guard candidates.count == 1, let replacement = candidates.first,
                          newView.hidden.contains(replacement.id),
                          !matches.values.contains(replacement.id) else { return .retry }
                    pairedIDs[item.id] = replacement.id
                } else {
                    omittedSystem.insert(item.id)
                }
            }
        }
        let omitted = invalidatedOverflowObjects.union(omittedSystem)
        let newByID = Dictionary(uniqueKeysWithValues: new.map { ($0.id, $0) })
        let missing = oldAll.filter { pairedIDs[$0.id].flatMap { newByID[$0] } == nil }
        // A uniquely named system item can disappear between retained
        // hidden proxies. Anonymous app losses still need a strict prefix.
        let systemOnly = invalidatedOverflowObjects.isEmpty && !omittedSystem.isEmpty
        let oldVisible = oldAll.filter {
            !oldView.hidden.contains($0.id) && !(systemOnly && pairedIDs[$0.id].map(newView.hidden.contains) == true)
        }
        let missingVisible = missing.filter { !oldView.hidden.contains($0.id) }
        if !missing.isEmpty {
            // Hidden proxies overlap, so their frame order cannot establish
            // which ones may disappear first. The prefix check applies to
            // previously visible items. App proxies require invalidation
            // with their owners alive. Named system items require the chevron.
            guard Set(missing.map(\.id)) == omitted,
                  invalidatedOverflowObjects.isDisjoint(with: omittedSystem),
                  invalidatedOverflowObjects.count <= 8,
                  oldVisible.prefix(missingVisible.count).map(\.id) == missingVisible.map(\.id) else { return .retry }
            let hiddenBoundary: Double
            if let controlID = newView.control {
                guard let control = othersAfter.first(where: { $0.id == controlID }),
                      control.identifier == "menu-bar-overflow-indicator" else { return .retry }
                hiddenBoundary = control.left + control.width
            } else {
                // The native host can omit the control too. Both views must
                // then be coherent, and only an explicitly invalidated prefix
                // wholly before the first retained object may disappear.
                guard oldView.control == nil, let first = new.first else { return .retry }
                hiddenBoundary = first.left
            }
            let growth = requestedLength - originalLength
            guard missing.allSatisfy({
                ($0.bundleID != "com.apple.MenuBarAgent" || omittedSystem.contains($0.id)) &&
                $0.left + $0.width <= before.left + 1 &&
                $0.left + $0.width - growth <= hiddenBoundary + 2
            }) else { return .retry }
        } else if !invalidatedOverflowObjects.isEmpty { return .retry }
        let old = oldAll.filter { !omitted.contains($0.id) }
        let destinations = old.compactMap { pairedIDs[$0.id] }
        // Every pre-existing object must be accounted for, including hidden
        // anonymous objects, except the separately verified leading
        // overflow prefix above. Only the native control may otherwise appear/go.
        guard !old.isEmpty, old.count == new.count, destinations.count == old.count,
              Set(destinations).count == old.count, Set(destinations) == Set(newByID.keys) else { return .retry }
        var paired: [UUID: LayoutIcon] = [:]
        for item in old {
            guard let id = pairedIDs[item.id], let other = newByID[id],
                  other.bundleID == item.bundleID, other.displayID == item.displayID,
                  abs(other.width - item.width) <= 2 else { return .retry }
            paired[item.id] = other
        }
        let growth = requestedLength - originalLength
        let oldLeft = old.filter { $0.left + $0.width <= before.left + 1 }
        let oldRight = old.filter { $0.left >= before.left + before.width - 1 }
        guard oldLeft.count + oldRight.count == old.count else { return .retry }
        let common = old.filter { !oldView.hidden.contains($0.id) && !newView.hidden.contains(paired[$0.id]!.id) }
        let commonAfterIDs = Set(common.map { paired[$0.id]!.id })
        guard common.map({ paired[$0.id]!.id }) == new.filter({ commonAfterIDs.contains($0.id) }).map(\.id) else { return .unsafeOrder }
        for item in oldRight {
            let other = paired[item.id]!
            guard !newView.hidden.contains(other.id), other.left >= after.left + after.width - 1 else { return .unsafeOrder }
            guard abs(other.left - item.left) <= 2 else { return .retry }
        }
        let oldVisibleLeft = oldLeft.filter { !oldView.hidden.contains($0.id) }
        var visibleStarted = false
        for item in oldVisibleLeft {
            let other = paired[item.id]!
            if newView.hidden.contains(other.id) {
                if visibleStarted { return .unsafeOrder }
            } else {
                visibleStarted = true
                guard other.left + other.width <= after.left + 1 else { return .unsafeOrder }
                guard abs(other.left - item.left + growth) <= 2 else { return .retry }
            }
        }
        // Previously hidden objects may reappear only as a leading left group.
        let newlyVisible = Set(oldLeft.filter { oldView.hidden.contains($0.id) && !newView.hidden.contains(paired[$0.id]!.id) }.map { paired[$0.id]!.id })
        var existingVisibleStarted = false
        for item in new where !newView.hidden.contains(item.id) && item.left + item.width <= after.left + 1 {
            if newlyVisible.contains(item.id) {
                if existingVisibleStarted { return .unsafeOrder }
            } else { existingVisibleStarted = true }
        }
        for item in oldLeft {
            let other = paired[item.id]!
            guard other.left + other.width <= after.left + 1 else { return .unsafeOrder }
        }
        return .applied
    }
}
