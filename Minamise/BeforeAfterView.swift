import SwiftUI
import ImageIO

/// Swipe-to-compare before/after image viewer.
/// Shows the original on the left and the minamised result on the right,
/// with a draggable divider.
struct BeforeAfterView: View {
    let originalURL: URL
    let minamisedURL: URL

    @State private var sliderPosition: CGFloat = 0.5
    @State private var originalImage: UIImage?
    @State private var minamisedImage: UIImage?

    var body: some View {
        GeometryReader { geo in
            ZStack {
                // Minamised (full, underneath)
                if let img = minamisedImage {
                    imageView(img, in: geo)
                } else {
                    ProgressView("Loading…")
                        .frame(width: geo.size.width, height: geo.size.height)
                }

                // Original (clipped to left portion)
                if let img = originalImage {
                    imageView(img, in: geo)
                        .clipShape(
                            HorizontalClip(fraction: sliderPosition, width: geo.size.width)
                        )
                }

                // Divider handle
                HStack(spacing: 0) {
                    Rectangle()
                        .fill(.white.opacity(0.8))
                        .frame(width: 2)
                        .frame(maxHeight: .infinity)
                        .shadow(radius: 2)
                }
                .frame(width: 2)
                .position(x: geo.size.width * sliderPosition, y: geo.size.height / 2)

                // Labels
                HStack {
                    Text("Original")
                        .font(.caption)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(.ultraThinMaterial, in: Capsule())
                    Spacer()
                    Text("Minamised")
                        .font(.caption)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(.ultraThinMaterial, in: Capsule())
                }
                .padding(.bottom, 8)
                .frame(maxHeight: .infinity, alignment: .bottom)
                .padding(.horizontal)
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        let frac = value.location.x / max(geo.size.width, 1)
                        sliderPosition = max(0.05, min(0.95, frac))
                    }
            )
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Comparison position")
            .accessibilityValue("\(Int(sliderPosition * 100)) percent original")
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment:
                    sliderPosition = min(0.95, sliderPosition + 0.1)
                case .decrement:
                    sliderPosition = max(0.05, sliderPosition - 0.1)
                @unknown default:
                    break
                }
            }
        }
        .task { await loadImages() }
    }

    private func imageView(_ image: UIImage, in geo: GeometryProxy) -> some View {
        Image(uiImage: image)
            .resizable()
            .scaledToFit()
            .frame(width: geo.size.width, height: geo.size.height)
    }

    private func loadImages() async {
        let urls = (originalURL, minamisedURL)
        let (original, minamised) = await Task.detached(priority: .userInitiated) {
            (Self.thumbnail(for: urls.0), Self.thumbnail(for: urls.1))
        }.value
        originalImage = original
        minamisedImage = minamised
    }

    /// Downsampled preview: decoding full-resolution (often RAW) images on the
    /// main actor can spike memory and stall the UI.
    private nonisolated static func thumbnail(for url: URL) -> UIImage? {
        let sourceOptions = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithURL(url as CFURL, sourceOptions) else {
            return nil
        }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 2048,
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            return nil
        }
        return UIImage(cgImage: image)
    }
}

/// Clips to the left `fraction` of the width.
private struct HorizontalClip: Shape {
    let fraction: CGFloat
    let width: CGFloat

    func path(in rect: CGRect) -> Path {
        let clipWidth = width * fraction
        let clipRect = CGRect(x: 0, y: 0, width: clipWidth, height: rect.height)
        return Path(clipRect)
    }
}
