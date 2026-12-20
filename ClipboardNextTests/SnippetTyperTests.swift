import XCTest
@testable import ClipboardNext

final class SnippetTyperTests: XCTestCase {
    @MainActor
    func testFocusChangeStopsBeforeSendingToAnotherTarget() async {
        let queue = makeQueue("hello")
        let scheduler = TypingFakeScheduler()
        var targetCurrent = true
        var typed = ""
        let typer = SnippetTyper(queue: queue, captureTarget: { { targetCurrent } }, send: {
            typed += $0
            return true
        }, schedule: scheduler.schedule)
        typer.start(speed: 25)
        scheduler.fire()
        targetCurrent = false
        scheduler.fire()
        XCTAssertEqual(typed, "h")
        XCTAssertFalse(typer.isTyping)
        XCTAssertEqual(typer.message, "Typing stopped: focus changed.")
        XCTAssertEqual(queue.index, 0)
    }

    @MainActor
    func testCancellationInvalidatesAlreadyScheduledWork() async {
        let queue = makeQueue("hello")
        let scheduler = TypingFakeScheduler()
        var typed = ""
        let typer = SnippetTyper(queue: queue, captureTarget: { { true } }, send: {
            typed += $0
            return true
        }, schedule: scheduler.schedule)
        typer.start(speed: 25)
        scheduler.fire()
        typer.cancel()
        scheduler.fire()
        XCTAssertEqual(typed, "h")
        XCTAssertFalse(typer.isTyping)
    }

    @MainActor
    func testQueueChangesAndMultilineTextNeverType() async {
        let queue = makeQueue("hello")
        let scheduler = TypingFakeScheduler()
        var typed = ""
        let typer = SnippetTyper(queue: queue, captureTarget: { { true } }, send: {
            typed += $0
            return true
        }, schedule: scheduler.schedule)
        typer.start(speed: 25)
        queue.pause()
        scheduler.fire()
        XCTAssertEqual(typed, "")
        queue.update([Snippet(text: "first\nsecond")])
        queue.start()
        typer.start(speed: 25)
        scheduler.fire()
        XCTAssertEqual(typed, "")
        XCTAssertEqual(typer.message, "Only nonempty, single-line snippets can be typed.")
    }

    @MainActor
    func testFocusIsRecheckedBeforeFirstCharacter() async {
        let queue = makeQueue("hello")
        let scheduler = TypingFakeScheduler()
        var targetCurrent = true
        var typed = ""
        let typer = SnippetTyper(queue: queue, captureTarget: { { targetCurrent } }, send: {
            typed += $0
            return true
        }, schedule: scheduler.schedule)
        typer.start(speed: 25)
        targetCurrent = false
        scheduler.fire()
        XCTAssertEqual(typed, "")
        XCTAssertFalse(typer.isTyping)
    }

    @MainActor
    func testPauseAndResumeInvalidatesTypingEvenIfTheSnippetIsUnchanged() async {
        let queue = makeQueue("hello")
        let scheduler = TypingFakeScheduler()
        var typed = ""
        let typer = SnippetTyper(queue: queue, captureTarget: { { true } }, send: {
            typed += $0
            return true
        }, schedule: scheduler.schedule)
        typer.start(speed: 25)
        queue.pause()
        queue.resume()
        scheduler.fire()
        XCTAssertEqual(typed, "")
        XCTAssertFalse(typer.isTyping)
    }

    @MainActor
    func testUnavailableTargetOrInputStopsWithoutContinuing() async {
        let queue = makeQueue("hello")
        let scheduler = TypingFakeScheduler()
        var sends = 0
        let unavailable = SnippetTyper(queue: queue, captureTarget: { nil }, send: { _ in
            sends += 1
            return true
        }, schedule: scheduler.schedule)
        unavailable.start(speed: 25)
        XCTAssertEqual(sends, 0)
        let rejected = SnippetTyper(queue: queue, captureTarget: { { true } }, send: { _ in
            sends += 1
            return false
        }, schedule: scheduler.schedule)
        rejected.start(speed: 25)
        scheduler.fire()
        scheduler.fire()
        XCTAssertEqual(sends, 1)
        XCTAssertFalse(rejected.isTyping)
    }

    @MainActor
    private func makeQueue(_ text: String) -> DemoQueue {
        let queue = DemoQueue(clipboard: TypingFakeClipboard(), storageURL: URL(fileURLWithPath: "/unused"),
                              saveSnippets: { _ in true }, loadFromStorage: false)
        queue.update([Snippet(text: text)])
        queue.start()
        return queue
    }

    @MainActor
    private final class TypingFakeClipboard: ClipboardAccess {
        var changeCount = 0
        func write(_ text: String) throws { changeCount += 1 }
    }

    @MainActor
    private final class TypingFakeScheduler {
        var actions: [@MainActor () -> Void] = []
        func schedule(_ milliseconds: Int, _ action: @escaping @MainActor () -> Void) -> (() -> Void) {
            actions.append(action)
            return {}
        }
        func fire() {
            let pending = actions
            actions = []
            pending.forEach { $0() }
        }
    }
}
