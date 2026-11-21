import SwiftUI
import UIKit
import CoreImage.CIFilterBuiltins

/// Renders a QR code locally via CoreImage -- no network round trip to an
/// image-hosting service, and works even if the API's own `qrcode` field
/// turns out to be something other than a ready-to-display image URL.
struct QRCodeView: View {
    let content: String

    var body: some View {
        if let image = Self.render(content) {
            Image(uiImage: image)
                .interpolation(.none)
                .resizable()
                .aspectRatio(contentMode: .fit)
        } else {
            Rectangle().fill(Theme.surface)
        }
    }

    private static func render(_ string: String) -> UIImage? {
        let context = CIContext()
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(string.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage else { return nil }
        let scaled = output.transformed(by: CGAffineTransform(scaleX: 12, y: 12))
        guard let cgImage = context.createCGImage(scaled, from: scaled.extent) else { return nil }
        return UIImage(cgImage: cgImage)
    }
}
