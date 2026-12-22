import CoreGraphics

/// 长截图拼接：每来一帧（同一块区域滚动后的画面），找出比上一帧往下滚了多少行，把新露出来的部分接到后面。
/// 顶部 / 底部固定不动的栏（导航栏、底部输入框）在第一次对上时认出来，只拼中间会动的部分。
struct ScrollStitcher: @unchecked Sendable {   // CGImage 建好后不会再变
    enum Step: Equatable {
        /// 接上了，新增这么多像素行
        case appended(Int)
        /// 画面没动
        case unchanged
        /// 对不上（滚太快、往回滚、内容在变），这帧不用
        case lost
    }

    private let first: CGImage
    private var reference: CGImage
    private var refRows: [Row]
    private var bands: (top: Int, bottom: Int)?
    private var slices: [CGImage] = []
    private(set) var height: Int
    private let maxHeight: Int

    init(first: CGImage, maxHeight: Int = .max) {
        self.first = first
        reference = first
        refRows = Self.rows(of: first)
        height = first.height
        self.maxHeight = maxHeight
    }

    mutating func add(_ frame: CGImage) -> Step {
        guard height < maxHeight else { return .unchanged }   // 够长了，不再往上拼
        guard frame.width == reference.width, frame.height == reference.height else { return .lost }
        let next = Self.rows(of: frame)
        let h = next.count
        if Self.same(refRows, next) { return .unchanged }
        let (top, bottom) = bands ?? Self.staticBands(refRows, next)
        let c0 = top, c1 = h - bottom, content = c1 - c0
        guard content > 16 else { return .unchanged }
        guard let dy = Self.offset(refRows, next, from: c0, to: c1) else { return .lost }
        if bands == nil {
            bands = (top, bottom)
            height = c1   // 第一帧只保留到底栏上面；底栏最后从最新一帧取
        }
        guard let slice = frame.cropping(to: CGRect(x: 0, y: c1 - dy, width: frame.width, height: dy)) else { return .lost }
        slices.append(slice.detachedCopy())   // 裁出来的图和整帧共用内存：复制出来，整帧才能放掉
        height += dy
        reference = frame
        refRows = next
        return .appended(dy)
    }

    /// 拼好的整张图；给 width 时按比例缩小（实时预览用，省内存）
    func makeImage(width: Int? = nil) -> CGImage? {
        let w = first.width, h = first.height
        let bottom = bands?.bottom ?? 0
        let total = bands == nil ? h : height + bottom
        let k = width.map { CGFloat($0) / CGFloat(w) } ?? 1
        if bands == nil && width == nil { return first }
        let outW = max(1, Int((CGFloat(w) * k).rounded())), outH = max(1, Int((CGFloat(total) * k).rounded()))
        guard let ctx = CGContext(data: nil, width: outW, height: outH, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.interpolationQuality = .medium
        guard bands != nil else {
            ctx.draw(first, in: CGRect(x: 0, y: 0, width: outW, height: outH))
            return ctx.makeImage()
        }
        var y = 0   // 从上往下的位置（原图像素）
        func put(_ img: CGImage?) {
            guard let img else { return }
            ctx.draw(img, in: CGRect(x: 0, y: CGFloat(total - y - img.height) * k, width: CGFloat(img.width) * k, height: CGFloat(img.height) * k))
            y += img.height
        }
        let bands = self.bands!
        put(first.cropping(to: CGRect(x: 0, y: 0, width: w, height: h - bands.bottom)))
        slices.forEach(put)
        if bands.bottom > 0 { put(reference.cropping(to: CGRect(x: 0, y: h - bands.bottom, width: w, height: bands.bottom))) }
        return ctx.makeImage()
    }

    // MARK: 内部

    /// 一行的指纹：把一行分成 32 段，每段的平均亮度。真实截屏有细小的颜色噪声（色彩转换的抖动），
    /// 所以按容差比较，不要求像素完全相同；最右边 6% 不算（滚动时会出现浮动滚动条），最左边 2% 也不算
    struct Row: Equatable {
        static let buckets = 32
        let levels: [UInt8]
        let mean: Int
        /// 几乎是纯色（空白行）：不参与比对，免得到处都「对得上」
        let uniform: Bool

        func matches(_ o: Row) -> Bool {
            guard abs(mean - o.mean) <= 4 else { return false }
            for i in 0..<levels.count where abs(Int(levels[i]) - Int(o.levels[i])) > 10 { return false }
            return true
        }
    }

    static func rows(of image: CGImage) -> [Row] {
        // 直接读原始字节，不画到别的色彩空间（那样会再加一层抖动）
        if image.bitsPerPixel == 32, let data = image.dataProvider?.data, let base = CFDataGetBytePtr(data) {
            let w = image.width, h = image.height, stride = image.bytesPerRow
            guard CFDataGetLength(data) >= stride * h else { return [] }
            return (0..<h).map { y in row(UnsafeBufferPointer(start: base.advanced(by: y * stride), count: w * 4)) }
        }
        return drawnRows(of: image)
    }

    /// 一行 RGBA / BGRA 字节 → 指纹（四个字节相加：颜色顺序无所谓，截屏的 alpha 恒为 255）
    private static func row(_ p: UnsafeBufferPointer<UInt8>) -> Row {
        let w = p.count / 4
        let x0 = w / 50, x1 = max(x0 + Row.buckets, w - max(8, w * 6 / 100))
        let span = Double(x1 - x0) / Double(Row.buckets)
        let step = span >= 8 ? 2 : 1
        var levels = [UInt8](repeating: 0, count: Row.buckets)
        var total = 0, count = 0
        for b in 0..<Row.buckets {
            let a = x0 + Int(Double(b) * span), e = min(x1, x0 + Int(Double(b + 1) * span))
            var sum = 0, n = 0
            var x = a
            while x < max(e, a + 1) {
                let i = x * 4
                sum += Int(p[i]) + Int(p[i + 1]) + Int(p[i + 2]) + Int(p[i + 3])
                n += 1
                x += step
            }
            let v = sum / max(n * 4, 1)
            levels[b] = UInt8(clamping: v)
            total += sum; count += n
        }
        let lo = levels.min() ?? 0, hi = levels.max() ?? 0
        return Row(levels: levels, mean: total / max(count * 4, 1), uniform: Int(hi) - Int(lo) <= 6)
    }

    private static func drawnRows(of image: CGImage) -> [Row] {
        let w = image.width, h = image.height
        var buf = [UInt8](repeating: 0, count: w * h * 4)
        let ok = buf.withUnsafeMutableBytes { raw -> Bool in
            guard let ctx = CGContext(data: raw.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard ok else { return [] }
        return buf.withUnsafeBufferPointer { p in
            (0..<h).map { y in row(UnsafeBufferPointer(rebasing: p[(y * w * 4)..<((y + 1) * w * 4)])) }
        }
    }

    /// 两帧几乎一样（只有噪声）
    static func same(_ a: [Row], _ b: [Row]) -> Bool {
        var misses = 0
        for i in a.indices where !a[i].matches(b[i]) {
            misses += 1
            if misses > max(1, a.count / 100) { return false }
        }
        return true
    }

    /// 两帧上下两端几乎一样的行数（固定的导航栏 / 底栏），各自最多算到 40%
    static func staticBands(_ a: [Row], _ b: [Row]) -> (Int, Int) {
        let h = a.count, cap = h * 2 / 5
        var top = 0
        while top < cap, a[top].matches(b[top]) { top += 1 }
        var bottom = 0
        while bottom < cap, a[h - 1 - bottom].matches(b[h - 1 - bottom]) { bottom += 1 }
        return (top, bottom)
    }

    /// 新一帧的内容区比参考帧往下滚了几行（只认往下滚）；对不上返回 nil
    static func offset(_ a: [Row], _ b: [Row], from c0: Int, to c1: Int) -> Int? {
        let content = c1 - c0
        let minOverlap = max(8, content / 12)
        guard content - minOverlap >= 1 else { return nil }
        var best: (dy: Int, score: Double)?
        for dy in 1...(content - minOverlap) {
            let n = content - dy
            var informative = 0, matched = 0, misses = 0
            let allowed = max(1, n / 10)
            for k in 0..<n {
                let ra = a[c0 + k + dy], rb = b[c0 + k]
                if ra.uniform && rb.uniform { continue }
                informative += 1
                if ra.matches(rb) { matched += 1 } else {
                    misses += 1
                    if misses > allowed { break }
                }
            }
            guard misses <= allowed, informative >= 4 else { continue }
            let score = Double(matched) / Double(informative)
            if score >= 0.9, best == nil || score > best!.score { best = (dy, score) }
            if score == 1 { break }   // 重叠最多（dy 最小）的完全匹配
        }
        return best?.dy
    }
}
