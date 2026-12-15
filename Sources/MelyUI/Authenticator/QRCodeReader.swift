import AppKit
import Vision

/// Decodes QR code strings from image files or `NSImage` (including clipboard screenshots)
/// using macOS's built-in Vision framework — no external dependencies, fully offline.
public enum QRCodeReader {
    public static func payloads(from url: URL) -> [String] {
        guard let image = NSImage(contentsOf: url) else { return [] }
        return payloads(from: image)
    }

    public static func payloads(from image: NSImage) -> [String] {
        guard let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return [] }
        return payloads(from: cgImage)
    }

    public static func payloads(from cgImage: CGImage) -> [String] {
        let request = VNDetectBarcodesRequest()
        request.symbologies = [.qr]
        let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
        do {
            try handler.perform([request])
        } catch {
            return []
        }
        return (request.results ?? []).compactMap(\.payloadStringValue)
    }
}
