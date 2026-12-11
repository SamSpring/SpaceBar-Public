import Foundation

/// A suspended automatic resize must not write after a manual adjustment has
/// taken ownership. In particular, its delayed rollback must not undo a newer
/// slider value or Arrange action, even if the native lengths happen to match.
public struct FlexResizeOwnership: Sendable {
    public struct Ticket: Equatable, Sendable {
        public let itemID: UUID
        public let originalWidth: Double
        public let targetWidth: Double
        fileprivate let revision: UInt64
    }
    public private(set) var current: Ticket?
    private var revision: UInt64 = 0
    private var staged = false
    public init() {}

    public mutating func begin(itemID: UUID, original: Double, target: Double) -> Ticket? {
        guard current == nil, original.isFinite, target.isFinite,
              (1...3000).contains(original), (1...3000).contains(target) else { return nil }
        revision &+= 1
        let ticket = Ticket(itemID: itemID, originalWidth: original, targetWidth: target, revision: revision)
        current = ticket; staged = false
        return ticket
    }
    public func owns(_ ticket: Ticket) -> Bool { current == ticket }
    public mutating func markStaged(_ ticket: Ticket) {
        if owns(ticket) { staged = true }
    }
    @discardableResult public mutating func finish(_ ticket: Ticket) -> Bool {
        guard owns(ticket) else { return false }
        current = nil; staged = false
        return true
    }
    /// Return a synchronous rollback only while the staged size is still ours.
    /// Invalidating first prevents old asynchronous completions from writing.
    public mutating func cancel(currentWidth: Double?) -> Ticket? {
        let rollback = current.flatMap { ticket in
            staged && currentWidth.map { abs($0 - ticket.targetWidth) < 0.5 } == true ? ticket : nil
        }
        current = nil; staged = false
        return rollback
    }
}
