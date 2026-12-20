import Foundation
import os
import Synchronization

public struct VoiceTrigger: Sendable, Equatable {
    public var soundID: Int
    public var gain: Float
    public var pan: Float
    public var pitchRate: Float

    public init(soundID: Int, gain: Float, pan: Float, pitchRate: Float) {
        self.soundID = soundID
        self.gain = gain
        self.pan = min(max(pan, -1.0), 1.0)
        self.pitchRate = min(max(pitchRate, 0.5), 2.0)
    }
}

/// Multi-producer / single-consumer ring buffer.
/// Producers serialize via a tiny unfair lock; the real-time audio consumer `pop()` is 100% wait-free and lock-free.
public final class LockFreeRingBuffer<Element: Sendable>: @unchecked Sendable {
    public let capacity: Int
    private let mask: Int
    private let buffer: UnsafeMutablePointer<Element?>
    private let head = Atomic<Int>(0) // Written by consumer, read by producer
    private let tail = Atomic<Int>(0) // Written by producer, read by consumer
    private let producerLock = OSAllocatedUnfairLock()

    public init(capacity: Int = 128) {
        precondition(capacity > 1 && (capacity & (capacity - 1)) == 0, "Capacity must be a power of 2 greater than 1.")
        self.capacity = capacity
        self.mask = capacity - 1
        self.buffer = UnsafeMutablePointer<Element?>.allocate(capacity: capacity)
        self.buffer.initialize(repeating: nil, count: capacity)
    }

    deinit {
        buffer.deinitialize(count: capacity)
        buffer.deallocate()
    }

    /// Thread-safe push for producers. Returns `false` if the buffer is full.
    @discardableResult
    public func push(_ element: Element) -> Bool {
        producerLock.withLock {
            let currentTail = tail.load(ordering: .relaxed)
            let currentHead = head.load(ordering: .acquiring)
            if currentTail &- currentHead >= capacity {
                return false
            }
            buffer[currentTail & mask] = element
            tail.store(currentTail &+ 1, ordering: .releasing)
            return true
        }
    }

    /// Wait-free, lock-free pop intended exclusively for the single real-time consumer thread.
    public func pop() -> Element? {
        let currentHead = head.load(ordering: .relaxed)
        let currentTail = tail.load(ordering: .acquiring)
        if currentHead == currentTail {
            return nil
        }
        let index = currentHead & mask
        let element = buffer[index]
        buffer[index] = nil
        head.store(currentHead &+ 1, ordering: .releasing)
        return element
    }

    public var isEmpty: Bool {
        head.load(ordering: .acquiring) == tail.load(ordering: .acquiring)
    }
}
