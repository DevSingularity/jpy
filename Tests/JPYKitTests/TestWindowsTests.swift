import Foundation
import Testing

/// One field with the keyboard in a window of a test is enough for macOS to end the whole run, seconds later and in the middle of another test.
@Suite struct TestWindowsTests {
    @Test func everyFileWithAWindowKeepsOtherProcessesOut() throws {
        let folder = URL(filePath: #filePath).deletingLastPathComponent()
        let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil).filter { $0.pathExtension == "swift" && $0.lastPathComponent != "TestWindowsTests.swift" }
        #expect(files.count > 50)
        let opens = #/NS(Window|Panel)\(|[a-z]Panel\(\)|NSHostingView\(|NotchController\(|makeFirstResponder\(/#
        let open = try files.filter { file in
            let text = try String(contentsOf: file, encoding: .utf8)
            return text.contains(opens) && !text.contains("TestWindows.refusesOtherProcesses") && !text.contains("AccessibilityTree.")
        }
        #expect(open.map(\.lastPathComponent).sorted() == [], "Call TestWindows.refusesOtherProcesses before the first window")
    }
}
