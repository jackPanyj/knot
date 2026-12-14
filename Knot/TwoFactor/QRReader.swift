import Vision
import CoreImage

/// 从图片里找二维码，解出两步验证账号
enum QRReader {
    static func strings(in image: CGImage) -> [String] {
        let req = VNDetectBarcodesRequest()
        req.symbologies = [.qr]
        try? VNImageRequestHandler(cgImage: image).perform([req])
        return (req.results ?? []).compactMap(\.payloadStringValue)
    }

    static func accounts(in image: CGImage) -> [OTPAccount] {
        strings(in: image).flatMap(OTPImport.parse)
    }
}
