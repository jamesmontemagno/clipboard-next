import Foundation
import Observation

@MainActor
@Observable
final class SnippetTyper {
    private(set) var isTyping = false
    private(set) var progress = 0
    private(set) var total = 0
    private(set) var message: String?

    @ObservationIgnored private let queue: DemoQueue
    @ObservationIgnored private let captureTarget: () -> (() -> Bool)?
    @ObservationIgnored private let send: (String) -> Bool
    @ObservationIgnored private let schedule: @MainActor (Int, @escaping @MainActor () -> Void) -> (() -> Void)
    @ObservationIgnored private var pending: (() -> Void)?
    @ObservationIgnored private var generation = 0

    init(
        queue: DemoQueue,
        captureTarget: @escaping () -> (() -> Bool)?,
        send: @escaping (String) -> Bool,
        schedule: @escaping @MainActor (Int, @escaping @MainActor () -> Void) -> (() -> Void) = SnippetTyper.schedule
    ) {
        self.queue = queue
        self.captureTarget = captureTarget
        self.send = send
        self.schedule = schedule
    }

    func start(speed: Int) {
        guard !isTyping else { return }
        guard queue.status == .running, let snippet = queue.current else {
            message = "Start the queue before typing."
            return
        }
        let scalars = Array(snippet.text.unicodeScalars)
        guard !scalars.isEmpty, !scalars.contains(where: {
            CharacterSet.controlCharacters.contains($0) || $0.value == 0x2028 || $0.value == 0x2029
        }) else {
            message = "Only nonempty, single-line snippets can be typed."
            return
        }
        guard let targetIsCurrent = captureTarget() else {
            message = "Focus an accessible text field in another app and check typing permissions."
            return
        }
        generation += 1
        let token = generation
        let queueGeneration = queue.generation
        isTyping = true
        progress = 0
        total = scalars.count
        message = "Typing 0/\(total)"
        let delay = max(1, 1000 / min(max(speed, 1), 120))
        func step() {
            guard self.generation == token, self.isTyping else { return }
            guard self.queue.status == .running, self.queue.generation == queueGeneration,
                  self.queue.current == snippet else {
                self.finish("Typing stopped: the queue changed.")
                return
            }
            guard targetIsCurrent() else {
                self.finish("Typing stopped: focus changed.")
                return
            }
            guard self.send(String(scalars[self.progress])) else {
                self.finish("Typing stopped: input was unavailable.")
                return
            }
            self.progress += 1
            self.message = "Typing \(self.progress)/\(self.total)"
            if self.progress == self.total {
                self.finish("Sent \(self.progress)/\(self.total); check the target.")
            } else {
                self.pending = self.schedule(delay, step)
            }
        }
        pending = schedule(250, step)
    }

    func cancel() {
        guard isTyping else { return }
        finish("Typing canceled (\(progress)/\(total)).")
    }

    private func finish(_ message: String) {
        generation += 1
        pending?()
        pending = nil
        isTyping = false
        self.message = message
    }

    private static func schedule(_ milliseconds: Int, _ action: @escaping @MainActor () -> Void) -> (() -> Void) {
        let task = Task {
            do { try await Task.sleep(for: .milliseconds(milliseconds)) }
            catch { return }
            action()
        }
        return { task.cancel() }
    }
}
