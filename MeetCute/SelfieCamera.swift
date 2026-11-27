import ARKit
import CoreImage
import ImageIO
import SceneKit
import SwiftUI

/// Live selfie capture. Uses the TrueDepth camera (the Face ID sensor) through
/// ARKit face tracking: the shutter only works while the depth sensor is
/// tracking a real three-dimensional face, so a photo of a photo is refused.
/// This proves "a real face, right now", not who the person is.
final class SelfieCamera: NSObject, ObservableObject, ARSessionDelegate {
    static let targetWidth: CGFloat = 480
    static let maxBytes = 40_000

    let session = ARSession()
    @Published private(set) var faceVerified = false

    static var isSupported: Bool {
        ARFaceTrackingConfiguration.isSupported
    }

    func start() {
        guard SelfieCamera.isSupported else { return }
        session.delegate = self
        session.run(ARFaceTrackingConfiguration(), options: [.resetTracking, .removeExistingAnchors])
    }

    func stop() {
        session.pause()
        faceVerified = false
    }

    func session(_ session: ARSession, didUpdate frame: ARFrame) {
        let tracked = frame.anchors.contains { ($0 as? ARFaceAnchor)?.isTracked == true }
        if tracked != faceVerified {
            faceVerified = tracked
        }
    }

    /// A small JPEG of the current camera frame, or nil if no real face is being tracked.
    /// Nothing is written to disk or to the photo library.
    func capture() -> Data? {
        guard faceVerified, let frame = session.currentFrame else { return nil }
        // The sensor image is landscape; turn it upright for a phone held in portrait.
        let upright = CIImage(cvPixelBuffer: frame.capturedImage).oriented(.right)
        let scale = SelfieCamera.targetWidth / upright.extent.width
        let scaled = upright.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        return SelfieCamera.jpeg(from: scaled, maxBytes: SelfieCamera.maxBytes)
    }

    /// Lowers the quality until the image fits in `maxBytes`, so it can cross Bluetooth quickly.
    static func jpeg(from image: CIImage, maxBytes: Int) -> Data? {
        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        let context = CIContext()
        let qualityKey = CIImageRepresentationOption(rawValue: kCGImageDestinationLossyCompressionQuality as String)
        var smallest: Data?
        for quality in [0.6, 0.45, 0.3, 0.2, 0.1] {
            guard let data = context.jpegRepresentation(of: image, colorSpace: colorSpace, options: [qualityKey: quality])
            else { continue }
            smallest = data
            if data.count <= maxBytes {
                return data
            }
        }
        if let smallest, smallest.count <= Connection.maxSelfieBytes {
            return smallest
        }
        return nil
    }
}

struct SelfieCameraPreview: UIViewRepresentable {
    let session: ARSession

    func makeUIView(context: Context) -> ARSCNView {
        let view = ARSCNView()
        view.session = session
        view.automaticallyUpdatesLighting = true
        return view
    }

    func updateUIView(_ uiView: ARSCNView, context: Context) {}
}
