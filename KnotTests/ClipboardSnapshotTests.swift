import Testing
import AppKit
@testable import Knot

@MainActor
struct ClipboardSnapshotTests {
    private func board() -> NSPasteboard { NSPasteboard(name: NSPasteboard.Name("jt-test-\(UUID().uuidString)")) }

    @Test func textWinsAndImageIsNotRead() {
        let pb = board()
        pb.clearContents()
        let item = NSPasteboardItem()
        item.setString("hello", forType: .string)
        item.setData(Data(count: 30 * 1024 * 1024), forType: .tiff)
        pb.writeObjects([item])
        let snap = ClipboardMonitor.snapshot(pb)
        #expect(snap.string == "hello")
        #expect(snap.png == nil)
    }

    @Test func oversizedTIFFIsNotConverted() {
        let pb = board()
        pb.clearContents()
        pb.setData(Data(count: ClipboardFilter.maxImageBytes + 1), forType: .tiff)
        #expect(ClipboardMonitor.snapshot(pb).png == nil)
    }

    @Test func oversizedRTFIsDropped() {
        let pb = board()
        pb.clearContents()
        let item = NSPasteboardItem()
        item.setString("plain", forType: .string)
        item.setData(Data(count: ClipboardStore.maxTextBytes + 1), forType: .rtf)
        pb.writeObjects([item])
        let snap = ClipboardMonitor.snapshot(pb)
        #expect(snap.rtf == nil)
        #expect(snap.string == "plain")
    }
}
