import XCTest
@testable import LappetCore

final class FormattingTests: XCTestCase {
    func testClockRoundsUpToWholeSeconds() {
        XCTAssertEqual(formatClock(0), "0:00")
        XCTAssertEqual(formatClock(0.2), "0:01")
        XCTAssertEqual(formatClock(75), "1:15")
        XCTAssertEqual(formatClock(3725), "1:02:05")
        XCTAssertEqual(formatClock(-4), "0:00")
    }

    func testDeviceNameDropsTheOwner() {
        XCTAssertEqual(shortDeviceName("Sam’s AirPods Pro"), "AirPods Pro")
        XCTAssertEqual(shortDeviceName("Sam's Headphones"), "Headphones")
        XCTAssertEqual(shortDeviceName("Studio Speakers"), "Studio Speakers")
    }

    func testHeadphoneSymbols() {
        XCTAssertEqual(HeadphonesMonitor.symbol(for: "AirPods Max"), "airpodsmax")
        XCTAssertEqual(HeadphonesMonitor.symbol(for: "Sam's AirPods Pro"), "airpodspro")
        XCTAssertEqual(HeadphonesMonitor.symbol(for: "Some Speaker"), "headphones")
    }

    func testHUDSymbolFollowsLevel() {
        XCTAssertEqual(hudSymbol(.init(kind: .volume, level: 0.8, muted: true)), "speaker.slash.fill")
        XCTAssertEqual(hudSymbol(.init(kind: .volume, level: 0.2, muted: false)), "speaker.wave.1.fill")
        XCTAssertEqual(hudSymbol(.init(kind: .volume, level: 0.9, muted: false)), "speaker.wave.3.fill")
        XCTAssertEqual(hudSymbol(.init(kind: .brightness, level: 0.1, muted: false)), "sun.min.fill")
    }

    func testNowPlayingPositionExtrapolates() {
        var now = NowPlaying()
        now.title = "Track"
        now.duration = 100
        now.elapsed = 10
        now.rate = 1
        now.timestamp = Date(timeIntervalSince1970: 1_000)
        now.isPlaying = true
        XCTAssertEqual(now.position(at: Date(timeIntervalSince1970: 1_030)), 40, accuracy: 0.001)
        // Never past the end.
        XCTAssertEqual(now.position(at: Date(timeIntervalSince1970: 2_000)), 100, accuracy: 0.001)
        // Paused: stays where it was.
        now.isPlaying = false
        XCTAssertEqual(now.position(at: Date(timeIntervalSince1970: 1_030)), 10, accuracy: 0.001)
    }

    func testLineReaderSplitsAcrossChunks() {
        final class Box: @unchecked Sendable { var lines: [String] = [] }
        let box = Box()
        let reader = LineReader { box.lines.append(String(decoding: $0, as: UTF8.self)) }
        reader.feed(Data("{\"a\":1}\n{\"b\"".utf8))
        reader.feed(Data(":2}\n\n".utf8))
        XCTAssertEqual(box.lines, ["{\"a\":1}", "{\"b\":2}"])
    }

    func testConverterTargets() {
        let photo = URL(fileURLWithPath: "/tmp/photo.jpeg")
        XCTAssertEqual(FileConverter.targets(for: photo), [.png, .heic, .pdf])
        XCTAssertEqual(FileConverter.defaultTarget(for: photo), .png)
        XCTAssertEqual(FileConverter.defaultTarget(for: URL(fileURLWithPath: "/tmp/shot.png")), .jpg)
        XCTAssertEqual(FileConverter.defaultTarget(for: URL(fileURLWithPath: "/tmp/clip.mov")), .mp4)
        XCTAssertEqual(FileConverter.defaultTarget(for: URL(fileURLWithPath: "/tmp/clip.mp4")), .m4a)
        XCTAssertNil(FileConverter.defaultTarget(for: URL(fileURLWithPath: "/tmp/song.m4a")))
        XCTAssertTrue(FileConverter.targets(for: URL(fileURLWithPath: "/tmp/notes.txt")).isEmpty)
    }

    func testPomodoroSequence() {
        typealias Phase = TimerStore.Phase
        XCTAssertEqual(Phase.next(after: .focus, round: 1), .shortBreak)
        XCTAssertEqual(Phase.next(after: .focus, round: 3), .shortBreak)
        XCTAssertEqual(Phase.next(after: .focus, round: 4), .longBreak)
        XCTAssertEqual(Phase.next(after: .shortBreak, round: 2), .focus)
        XCTAssertEqual(Phase.next(after: .longBreak, round: 4), .focus)
        XCTAssertEqual(Phase.round(enteringFocusFrom: .shortBreak, round: 2), 3)
        XCTAssertEqual(Phase.round(enteringFocusFrom: .longBreak, round: 4), 1)
    }
}
