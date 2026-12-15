import Foundation
import ImageIO
import UniformTypeIdentifiers

public enum ImageCodec {
    public static let maximumBytes = 32 * 1024 * 1024
    public static func metadata(_ data: Data) throws -> ImageMetadata {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
            let type = CGImageSourceGetType(source),
            let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
            let width = properties[kCGImagePropertyPixelWidth] as? Int,
            let height = properties[kCGImagePropertyPixelHeight] as? Int,
            width > 0, height > 0, width <= 30_000, height <= 30_000,
            Int64(width) * Int64(height) <= 80_000_000
        else {
            throw HarvesterError.message("Unsupported image or image exceeds the safety limit.")
        }
        let ext = UTType(type as String)?.preferredFilenameExtension?.uppercased() ?? "UNKNOWN"
        let format = ["JPG": "JPEG", "TIF": "TIFF", "HEIF": "HEIC"][ext] ?? ext
        return ImageMetadata(width: width, height: height, format: format)
    }

    public static func thumbnail(_ data: Data, maxPixel: Int = 600) throws -> CGImage {
        _ = try metadata(data)
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
            let image = CGImageSourceCreateThumbnailAtIndex(
                source, 0,
                [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceCreateThumbnailWithTransform: true,
                    kCGImageSourceThumbnailMaxPixelSize: maxPixel,
                    kCGImageSourceShouldCacheImmediately: true,
                ] as CFDictionary)
        else { throw HarvesterError.message("This image could not be decoded.") }
        return image
    }
}
