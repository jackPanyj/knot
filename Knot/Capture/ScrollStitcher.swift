import CoreGraphics

/// 长截图拼接：每来一帧（同一块区域滚动后的画面），找出比上一帧往下滚了多少行，把新露出来的部分接到后面。
/// 顶部 / 底部固定不动的栏（导航栏、底部输入框）在第一次对上时认出来，只拼中间会动的部分。
struct ScrollStitcher {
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

    init(first: CGImage) {
        self.first = first
        reference = first
        refRows = Self.rows(of: first)
        height = first.height
    }

    mutating func add(_ frame: CGImage) -> Step {
        guard frame.width == reference.width, frame.height == reference.height else { return .lost }
        let next = Self.rows(of: frame)
        let h = next.count
        if next == refRows { return .unchanged }
        let (top, bottom) = bands ?? Self.staticBands(refRows, next)
        let c0 = top, c1 = h - bottom, content = c1 - c0
        guard content > 16 else { return .unchanged }
        guard let dy = Self.offset(refRows, next, from: c0, to: c1) else { return .lost }
        if bands == nil {
            bands = (top, bottom)
            height = c1   // 第一帧只保留到底栏上面；底栏最后从最新一帧取
        }
        guard let slice = frame.cropping(to: CGRect(x: 0, y: c1 - dy, width: frame.width, height: dy)) else { return .lost }
        slices.append(slice)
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

    /// 一行的指纹；纯色行（空白）不参与比对，免得到处都「对得上」
    struct Row: Equatable {
        let hash: UInt64
        let uniform: Bool
    }

    static func rows(of image: CGImage) -> [Row] {
        let w = image.width, h = image.height
        var buf = [UInt8](repeating: 0, count: w * h * 4)
        let ok = buf.withUnsafeMutableBytes { raw -> Bool in
            guard let ctx = CGContext(data: raw.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard ok else { return [] }
        return buf.withUnsafeBytes { raw -> [Row] in
            let p = raw.bindMemory(to: UInt32.self)
            var out: [Row] = []
            out.reserveCapacity(h)
            for y in 0..<h {   // 位图内存从上往下
                var hash: UInt64 = 0xcbf29ce484222325
                let base = y * w
                let firstPx = p[base]
                var uniform = true
                // 每隔 3 个像素取一个：指纹够用，速度快三倍
                for x in stride(from: 0, to: w, by: 3) {
                    let v = p[base + x]
                    if v != firstPx { uniform = false }
                    hash = (hash ^ UInt64(v)) &* 0x100000001b3
                }
                out.append(Row(hash: hash, uniform: uniform))
            }
            return out
        }
    }

    /// 两帧上下两端完全一样的行数（固定的导航栏 / 底栏），各自最多算到 40%
    static func staticBands(_ a: [Row], _ b: [Row]) -> (Int, Int) {
        let h = a.count, cap = h * 2 / 5
        var top = 0
        while top < cap, a[top] == b[top] { top += 1 }
        var bottom = 0
        while bottom < cap, a[h - 1 - bottom] == b[h - 1 - bottom] { bottom += 1 }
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
                if ra == rb { matched += 1 } else {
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
