import Foundation

/// Snapshot undo stack. Edits with the same coalesce key close together (a slider drag) undo as one step.
public struct History<T> {
    private var past: [T] = [], future: [T] = []
    private var lastKey: String?, lastTime = Date.distantPast
    private var inGroup = false, groupRecorded = false
    private let limit = 200

    public init() {}

    public var canUndo: Bool { !past.isEmpty }
    public var canRedo: Bool { !future.isEmpty }

    /// Everything recorded between begin and end (one drag gesture) undoes as one step, however long it takes.
    public mutating func beginGroup() { inGroup = true; groupRecorded = false }
    public mutating func endGroup() { inGroup = false; lastKey = nil }

    public mutating func record(_ before: T, coalesce key: String? = nil, now: Date = .now) {
        defer { lastKey = key; lastTime = now }
        if inGroup {
            if groupRecorded { return }
            groupRecorded = true
            return push(before)
        }
        if let key, key == lastKey, now.timeIntervalSince(lastTime) < 0.6 { return }
        push(before)
    }

    private mutating func push(_ before: T) {
        past.append(before)
        if past.count > limit { past.removeFirst() }
        future.removeAll()
    }

    public mutating func undo(_ current: T) -> T? {
        guard let p = past.popLast() else { return nil }
        future.append(current); lastKey = nil
        return p
    }

    public mutating func redo(_ current: T) -> T? {
        guard let f = future.popLast() else { return nil }
        past.append(current); lastKey = nil
        return f
    }
}
