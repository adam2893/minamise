import SwiftUI
import ImageIO
import AVFoundation

/// Small, cached thumbnail for a staged source file. Never decodes at full size.
struct MediaThumbnail: View {
    let url: URL
    let mediaType: EncodingProfile.MediaType?
    var size: CGFloat = 44

    @State private var image: UIImage?

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(.quaternary)

            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                Image(systemName: placeholderSymbol)
                    .font(.system(size: size * 0.38))
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .accessibilityHidden(true)
        .task(id: url) {
            image = await ThumbnailProvider.image(for: url, mediaType: mediaType)
        }
    }

    private var placeholderSymbol: String {
        switch mediaType {
        case .video: "film"
        case .audio: "waveform"
        case .image: "photo"
        case nil: "doc"
        }
    }
}

/// Generates and caches downsampled thumbnails off the main actor.
enum ThumbnailProvider {
    private static let cache: NSCache<NSURL, UIImage> = {
        let cache = NSCache<NSURL, UIImage>()
        cache.countLimit = 120
        cache.totalCostLimit = 24 * 1024 * 1024
        return cache
    }()

    static func image(for url: URL, mediaType: EncodingProfile.MediaType?) async -> UIImage? {
        if let cached = cache.object(forKey: url as NSURL) {
            return cached
        }

        let image = await Task.detached(priority: .utility) { () -> UIImage? in
            switch mediaType {
            case .video:
                return await videoThumbnail(url)
            case .audio:
                return nil
            case .image, .none:
                return imageThumbnail(url)
            }
        }.value

        if let image {
            let cost = Int(image.size.width * image.size.height * 4)
            cache.setObject(image, forKey: url as NSURL, cost: cost)
        }
        return image
    }

    private static func imageThumbnail(_ url: URL) -> UIImage? {
        let sourceOptions = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithURL(url as CFURL, sourceOptions) else {
            return nil
        }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 160,
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            return nil
        }
        return UIImage(cgImage: image)
    }

    private static func videoThumbnail(_ url: URL) async -> UIImage? {
        let asset = AVURLAsset(url: url)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 160, height: 160)
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = CMTime(seconds: 0.5, preferredTimescale: 600)
        do {
            let (image, _) = try await generator.image(at: CMTime(seconds: 0.1, preferredTimescale: 600))
            return UIImage(cgImage: image)
        } catch {
            return nil
        }
    }
}
