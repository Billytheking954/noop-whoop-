import Foundation

/// Each transition gets a new identity. A timer, double tap or late completion from a
/// previous state can never dismiss or retry a different operation at the same onset.
struct SleepUndoPresentation {
    struct Banner: Identifiable {
        enum Phase { case ready, restoring, retry, replaced }
        let id = UUID()
        let snapshot: SleepDeletionSnapshot
        let phase: Phase
        var canUndo: Bool { phase == .ready || phase == .retry }
    }

    private(set) var banner: Banner?

    mutating func present(_ snapshot: SleepDeletionSnapshot) {
        banner = Banner(snapshot: snapshot, phase: .ready)
    }

    mutating func expire(_ id: UUID) {
        guard banner?.id == id, banner?.phase != .restoring else { return }
        banner = nil
    }

    mutating func begin(_ id: UUID) -> Banner? {
        guard let current = banner, current.id == id, current.canUndo else { return nil }
        let request = Banner(snapshot: current.snapshot, phase: .restoring)
        banner = request
        return request
    }

    mutating func complete(_ id: UUID, outcome: SleepUndoOutcome) {
        guard let current = banner, current.id == id, current.phase == .restoring else { return }
        switch outcome {
        case .restored: banner = nil
        case .replaced: banner = Banner(snapshot: current.snapshot, phase: .replaced)
        case .busy, .unavailable: banner = Banner(snapshot: current.snapshot, phase: .retry)
        }
    }
}
