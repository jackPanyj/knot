import Testing
import Foundation
import CoreGraphics
import AppKit
@testable import Knot

struct RecordGeometryTests {
    /// 选区是全局 AppKit 坐标（左下原点）；录屏要的是这块屏内的左上原点坐标
    @Test func sourceRectOnMainScreen() {
        let r = RecordGeometry.sourceRect(selection: CGRect(x: 100, y: 600, width: 300, height: 200),
                                          screenFrame: CGRect(x: 0, y: 0, width: 1440, height: 900))
        #expect(r == CGRect(x: 100, y: 100, width: 300, height: 200))
    }

    @Test func sourceRectOnSecondScreen() {
        let r = RecordGeometry.sourceRect(selection: CGRect(x: 1500, y: 100, width: 200, height: 100),
                                          screenFrame: CGRect(x: 1440, y: 0, width: 1920, height: 1080))
        #expect(r == CGRect(x: 60, y: 880, width: 200, height: 100))
    }

    /// H.264 要求宽高是偶数
    @Test func evenPixelSize() {
        #expect(RecordGeometry.pixelSize(CGSize(width: 300, height: 200), scale: 2) == (600, 400))
        #expect(RecordGeometry.pixelSize(CGSize(width: 301, height: 201), scale: 1) == (300, 200))
        #expect(RecordGeometry.pixelSize(CGSize(width: 1, height: 1), scale: 1) == (2, 2))
    }
}

struct RecordingFormatTests {
    @Test func fileName() {
        var c = DateComponents(); c.year = 2026; c.month = 12; c.day = 14; c.hour = 10; c.minute = 12; c.second = 3
        let d = Calendar.current.date(from: c)!
        #expect(ScreenRecorder.fileName(for: d) == "录屏 2026-12-14 10.12.03.mp4")
    }

    @Test func elapsed() {
        #expect(ScreenRecorder.elapsedText(7) == "0:07")
        #expect(ScreenRecorder.elapsedText(65) == "1:05")
        #expect(ScreenRecorder.elapsedText(3903) == "1:05:03")
    }

    @Test func gifArguments() {
        let a = GIFExporter.arguments(input: URL(fileURLWithPath: "/a/in.mp4"), output: URL(fileURLWithPath: "/a/out.gif"))
        #expect(a.first == "-y")
        #expect(a.contains("/a/in.mp4") && a.last == "/a/out.gif")
        let vf = a[a.firstIndex(of: "-vf")! + 1]
        #expect(vf.contains("palettegen") && vf.contains("fps="))
    }
}

@MainActor
struct RecordingSettingsTests {
    @Test func defaults() {
        let s = AppSettings(defaults: UserDefaults(suiteName: "jt-rec-\(UUID().uuidString)")!)
        #expect(!s.recordSystemAudio && !s.recordMicrophone)
        #expect(HotkeyAction.record.title == "录屏")
        #expect(AppSettings.defaultHotkeys[.record]?.display == "⌃⌘R")
    }
}

@MainActor
struct RecordingToastWindowTests {
    /// Knot 是菜单栏 App，从不变成前台：NSPanel 默认 hidesOnDeactivate=true，提示一出来就被系统藏掉
    @Test func toastStaysVisibleWhileAppInactive() {
        let p = RecordingToast.makePanel(content: NSView(frame: CGRect(x: 0, y: 0, width: 200, height: 60)))
        #expect(p.hidesOnDeactivate == false)
        #expect(p.isReleasedWhenClosed == false)
        #expect(p.collectionBehavior.contains(.canJoinAllSpaces))
    }
}

struct RecordingToastPlacementTests {
    let builtIn = CGRect(x: 0, y: 0, width: 1512, height: 944)
    let external = CGRect(x: 1512, y: -200, width: 1920, height: 1055)

    /// 两块屏：提示出在鼠标所在那块屏的右下角（之前固定出在主屏，看另一块屏就看不到）
    @Test func toastOnScreenUnderMouse() {
        let size = CGSize(width: 300, height: 80)
        let o = RecordingToast.origin(size: size, visibleFrames: [builtIn, external], mouse: CGPoint(x: 2000, y: 300))
        #expect(o == CGPoint(x: external.maxX - 300 - 16, y: external.minY + 16))
        let o2 = RecordingToast.origin(size: size, visibleFrames: [builtIn, external], mouse: CGPoint(x: 100, y: 100))
        #expect(o2 == CGPoint(x: builtIn.maxX - 300 - 16, y: builtIn.minY + 16))
    }

    /// 鼠标不在任何屏上（理论边界）：退回第一块屏
    @Test func fallsBackToFirstScreen() {
        let o = RecordingToast.origin(size: CGSize(width: 300, height: 80), visibleFrames: [builtIn, external], mouse: CGPoint(x: -5000, y: 0))
        #expect(o == CGPoint(x: builtIn.maxX - 316, y: builtIn.minY + 16))
    }
}

@MainActor
struct DefaultSaveDirectoryTests {
    /// 截图和录屏默认存到「下载」
    @Test func defaultsToDownloads() {
        let s = AppSettings(defaults: UserDefaults(suiteName: "knot-save-\(UUID().uuidString)")!)
        #expect(s.saveDirectory == FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0])
    }
}

struct RecordingPreviewLayoutTests {
    /// 预览按视频比例缩放，不超过 320×200
    @Test func fitsVideoAspect() {
        #expect(RecordingToast.previewSize(natural: CGSize(width: 1920, height: 1080)) == CGSize(width: 320, height: 180))
        #expect(RecordingToast.previewSize(natural: CGSize(width: 800, height: 1600)) == CGSize(width: 100, height: 200))
        #expect(RecordingToast.previewSize(natural: CGSize(width: 200, height: 100)) == CGSize(width: 200, height: 100))  // 小的不放大
        #expect(RecordingToast.previewSize(natural: .zero) == CGSize(width: 320, height: 180))
    }

    @Test func infoLine() {
        #expect(RecordingToast.info(duration: 7.4, bytes: 5_697_647) == "0:07 · 5.7 MB")
        #expect(RecordingToast.info(duration: 65, bytes: 820_000) == "1:05 · 820 KB")
    }
}

@MainActor
struct RecordingBorderWindowTests {
    /// 停止录屏时关掉红框后再释放：系统默认 isReleasedWhenClosed=true 会多释放一次，关窗动画结束时整个 App 崩溃
    @Test func borderNotReleasedWhenClosed() async throws {
        var w: RecordingBorderWindow? = RecordingBorderWindow(around: CGRect(x: -4000, y: -4000, width: 100, height: 80))
        #expect(w?.isReleasedWhenClosed == false)
        w?.orderFrontRegardless()
        w?.close()
        w = nil
        try await Task.sleep(for: .milliseconds(300))   // 让关窗动画的事务跑完
    }
}

struct RecordingControlBarPlacementTests {
    let screen = CGRect(x: 0, y: 0, width: 1512, height: 944)   // visibleFrame
    let size = CGSize(width: 200, height: 36)

    /// 默认贴在录制区域正下方、水平居中，留 10pt
    @Test func belowSelection() {
        let sel = CGRect(x: 400, y: 300, width: 600, height: 400)
        #expect(RecordingControlBar.origin(size: size, selection: sel, visibleFrame: screen) == CGPoint(x: 600, y: 300 - 10 - 36))
    }

    /// 下面放不下就放上面
    @Test func aboveWhenNoRoomBelow() {
        let sel = CGRect(x: 400, y: 20, width: 600, height: 400)
        #expect(RecordingControlBar.origin(size: size, selection: sel, visibleFrame: screen) == CGPoint(x: 600, y: 420 + 10))
    }

    /// 上下都放不下（录全屏）：放在区域里面靠底部
    @Test func insideBottomForFullScreen() {
        #expect(RecordingControlBar.origin(size: size, selection: screen, visibleFrame: screen) == CGPoint(x: 656, y: 0 + 24))
    }

    /// 靠屏幕边的区域：横向夹在屏幕内
    @Test func clampedHorizontally() {
        let sel = CGRect(x: 0, y: 300, width: 100, height: 100)
        #expect(RecordingControlBar.origin(size: size, selection: sel, visibleFrame: screen).x == 8)
    }
}

@MainActor
struct RecordingDimTests {
    let builtIn = CGRect(x: 0, y: 0, width: 1512, height: 982)
    let external = CGRect(x: 1512, y: -300, width: 1920, height: 1080)

    /// 压暗层铺满录制区域所在的那块屏（不是只围着区域画框）
    @Test func coversScreenOfSelection() {
        #expect(RecordingBorderWindow.screenFrame(for: CGRect(x: 1800, y: 100, width: 400, height: 300), screens: [builtIn, external]) == external)
        #expect(RecordingBorderWindow.screenFrame(for: CGRect(x: 100, y: 100, width: 400, height: 300), screens: [builtIn, external]) == builtIn)
    }

    @Test func dimWindowCoversScreenAndIsClickThrough() {
        let sel = CGRect(x: 100, y: 100, width: 400, height: 300)
        let w = RecordingBorderWindow(around: sel)
        #expect(w.ignoresMouseEvents)
        #expect(w.frame.contains(sel))
        #expect(w.frame.width > sel.width + 100)   // 盖住整块屏，不只是区域
        w.close()
    }
}

struct RecordTargetFallbackTests {
    /// 选中的窗口在开录时找不到了：改录同一块区域，不弹窗
    @Test func windowNotFoundFallsBackToRegion() {
        let region = RecordTarget.region(displayID: 1, selection: CGRect(x: 0, y: 0, width: 1512, height: 689), screenFrame: CGRect(x: 0, y: 0, width: 1512, height: 982), scale: 2)
        let next = RecordTarget.fallback(after: CaptureError.windowNotFound, from: .window(42, scale: 2), region: region)
        guard case .region(_, let sel, _, _)? = next else { Issue.record("expected region"); return }
        #expect(sel.width == 1512)
    }

    /// 录区域本身失败、或者别的错误：不重试
    @Test func otherCasesDoNotRetry() {
        let region = RecordTarget.region(displayID: 1, selection: .zero, screenFrame: .zero, scale: 2)
        #expect(RecordTarget.fallback(after: CaptureError.windowNotFound, from: region, region: region) == nil)
        #expect(RecordTarget.fallback(after: CaptureError.noPermission, from: .window(42, scale: 2), region: region) == nil)
    }
}

/// 预览窗口的「删除」：移到废纸篓；剪贴板里还是这段录屏的话一并清掉，免得粘贴出一个已经不在的文件
@MainActor
struct RecordingToastDiscardTests {
    private func board() -> NSPasteboard { NSPasteboard(name: .init("knot-test-\(UUID().uuidString)")) }

    @Test func trashesFileAndClearsItsClipboard() {
        let url = URL(fileURLWithPath: "/tmp/录屏 test.mp4")
        let pb = board()
        pb.clearContents()
        pb.writeObjects([url as NSURL])
        var trashed: [URL] = []
        let ok = RecordingToast.discard(url, pasteboard: pb) { trashed.append($0) }
        #expect(ok)
        #expect(trashed == [url])
        #expect(pb.readObjects(forClasses: [NSURL.self]) as? [URL] ?? [] == [])
    }

    @Test func keepsClipboardThatHoldsSomethingElse() {
        let url = URL(fileURLWithPath: "/tmp/录屏 test.mp4")
        let pb = board()
        pb.clearContents()
        pb.setString("别的东西", forType: .string)
        _ = RecordingToast.discard(url, pasteboard: pb) { _ in }
        #expect(pb.string(forType: .string) == "别的东西")
    }

    @Test func reportsFailure() {
        struct Nope: Error {}
        let pb = board()
        pb.clearContents()
        pb.writeObjects([URL(fileURLWithPath: "/tmp/a.mp4") as NSURL])
        let ok = RecordingToast.discard(URL(fileURLWithPath: "/tmp/a.mp4"), pasteboard: pb) { _ in throw Nope() }
        #expect(!ok)
        // 没删掉：剪贴板留着
        #expect((pb.readObjects(forClasses: [NSURL.self]) as? [URL])?.count == 1)
    }
}
