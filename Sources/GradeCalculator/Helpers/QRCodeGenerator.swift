import CoreImage
import CoreImage.CIFilterBuiltins
import SwiftUI

enum QRCodeGenerator {
    private static let context = CIContext()

    static func makeImage(from payload: String, scale: CGFloat = 8) -> Image? {
        guard !payload.isEmpty, let data = payload.data(using: .utf8) else { return nil }
        let filter = CIFilter.qrCodeGenerator()
        filter.message = data
        filter.correctionLevel = "M"

        guard let outputImage = filter.outputImage else { return nil }
        let scaled = outputImage.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        guard let cgImage = context.createCGImage(scaled, from: scaled.extent) else { return nil }

        #if canImport(AppKit)
        let nsImage = NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
        return Image(nsImage: nsImage)
        #elseif canImport(UIKit)
        let uiImage = UIImage(cgImage: cgImage)
        return Image(uiImage: uiImage)
        #else
        return nil
        #endif
    }
}

struct QRCodeCardView: View {
    let payload: String
    var size: CGFloat = 180

    var body: some View {
        Group {
            if let image = QRCodeGenerator.makeImage(from: payload) {
                image
                    .interpolation(.none)
                    .resizable()
                    .scaledToFit()
                    .frame(width: size, height: size)
                    .padding(DesignTokens.spaceSM)
                    .background(Color.white)
                    .clipShape(RoundedRectangle(cornerRadius: DesignTokens.radiusM))
                    .overlay {
                        RoundedRectangle(cornerRadius: DesignTokens.radiusM)
                            .strokeBorder(Color.secondary.opacity(0.25), lineWidth: 1)
                    }
            }
        }
    }
}
