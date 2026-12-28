import Foundation

/// Holds events until the loader asks for them. One reader at a time.
@MainActor
final class EventQueue {
    private var events: [Event] = []
    private var failure: LoaderError?
    private var reader: CheckedContinuation<Event, any Error>?
    /// Tells a timeout whether the read it belongs to is still the current one.
    private var readCount = 0

    var isEmpty: Bool { events.isEmpty }

    func push(_ event: Event) {
        if let reader = takeReader() {
            reader.resume(returning: event)
        } else {
            events.append(event)
        }
    }

    /// Ends the current read and all later ones with an error.
    func fail(_ error: LoaderError) {
        failure = error
        takeReader()?.resume(throwing: error)
    }

    func removeAll() {
        events.removeAll()
    }

    func next(timeout: Duration) async throws -> Event {
        try Task.checkCancellation()
        if !events.isEmpty {
            return events.removeFirst()
        }
        if let failure {
            throw failure
        }

        readCount += 1
        let read = readCount
        let timer = Task {
            try await Task.sleep(for: timeout)
            if read == readCount {
                takeReader()?.resume(throwing: LoaderError.noAnswer)
            }
        }
        defer { timer.cancel() }

        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                if Task.isCancelled {
                    continuation.resume(throwing: CancellationError())
                } else {
                    reader = continuation
                }
            }
        } onCancel: {
            Task { @MainActor in
                if read == readCount {
                    takeReader()?.resume(throwing: CancellationError())
                }
            }
        }
    }

    private func takeReader() -> CheckedContinuation<Event, any Error>? {
        defer { reader = nil }
        return reader
    }
}
