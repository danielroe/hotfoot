// Records one window to a file until it is interrupted.
// usage: record PROCESS_ID OUTPUT.mp4
import AppKit
import ScreenCaptureKit

final class Recorder: NSObject, SCRecordingOutputDelegate {
    let (ended, end) = AsyncStream<Void>.makeStream()
    func recordingOutputDidStartRecording(_ output: SCRecordingOutput) {
        print("recording")
        fflush(stdout)
    }
    func recordingOutputDidFinishRecording(_ output: SCRecordingOutput) { end.finish() }
    func recordingOutput(_ output: SCRecordingOutput, didFailWithError error: Error) { fail("\(error)") }
}

func fail(_ why: String) -> Never {
    FileHandle.standardError.write(Data("record: \(why)\n".utf8))
    exit(1)
}

func record(_ pid: Int32, to path: String) async throws {
    let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
    let windows = content.windows.filter { $0.owningApplication?.processID == pid && $0.windowLayer == 0 }
    guard let window = windows.max(by: { $0.frame.width < $1.frame.width }) else {
        fail("process \(pid) has no window on screen")
    }

    let config = SCStreamConfiguration()
    config.width = Int(window.frame.width) * 2
    config.height = Int(window.frame.height) * 2
    config.minimumFrameInterval = CMTime(value: 1, timescale: 60)
    config.queueDepth = 8
    config.showsCursor = false
    config.ignoreShadowsSingleWindow = true

    let recorder = Recorder()
    let output = SCRecordingOutputConfiguration()
    output.outputURL = URL(fileURLWithPath: path)
    let filter = SCContentFilter(desktopIndependentWindow: window)
    let stream = SCStream(filter: filter, configuration: config, delegate: nil)
    try stream.addRecordingOutput(SCRecordingOutput(configuration: output, delegate: recorder))

    signal(SIGINT, SIG_IGN)
    let (stops, stop) = AsyncStream<Void>.makeStream()
    let interrupt = DispatchSource.makeSignalSource(signal: SIGINT, queue: .global())
    interrupt.setEventHandler { stop.finish() }
    interrupt.resume()

    try await stream.startCapture()
    for await _ in stops {}
    try await stream.stopCapture()
    for await _ in recorder.ended {}
}

guard CommandLine.arguments.count == 3, let pid = Int32(CommandLine.arguments[1]) else {
    fail("usage: record PROCESS_ID OUTPUT.mp4")
}
// ScreenCaptureKit aborts in a process that has no connection to the window server.
_ = NSApplication.shared
try await record(pid, to: CommandLine.arguments[2])
