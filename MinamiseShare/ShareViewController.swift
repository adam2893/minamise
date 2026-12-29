import UIKit
import UniformTypeIdentifiers

/// Share Extension: accepts one or more videos / images / files from Photos or Files,
/// copies them into the App Group inbox, then opens the main Minamise app.
///
/// Does **not** download from social URLs — only real media already on device.
final class ShareViewController: UIViewController {

    private let statusLabel = UILabel()
    private let spinner = UIActivityIndicatorView(style: .large)

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        setupUI()
        Task { await processSharedItems() }
    }

    // MARK: - UI

    private func setupUI() {
        spinner.translatesAutoresizingMaskIntoConstraints = false
        spinner.startAnimating()
        view.addSubview(spinner)

        statusLabel.translatesAutoresizingMaskIntoConstraints = false
        statusLabel.text = String(localized: "Preparing for Minamise…")
        statusLabel.textAlignment = .center
        statusLabel.numberOfLines = 0
        statusLabel.font = .preferredFont(forTextStyle: .body)
        statusLabel.textColor = .secondaryLabel
        view.addSubview(statusLabel)

        NSLayoutConstraint.activate([
            spinner.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            spinner.centerYAnchor.constraint(equalTo: view.centerYAnchor, constant: -24),
            statusLabel.topAnchor.constraint(equalTo: spinner.bottomAnchor, constant: 16),
            statusLabel.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 24),
            statusLabel.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -24),
        ])
    }

    // MARK: - Import

    private func processSharedItems() async {
        // Check App Group availability first — gives a clear error instead of
        // a generic "couldn't prepare file" when the entitlement isn't provisioned.
        guard SharedImport.containerURL != nil else {
            await failAndClose(
                "Minamise’s App Group isn’t configured yet.\n\n"
                + "Set your Development Team in project.yml and register "
                + "group.com.adamnewbold.minamise in the Apple Developer portal, "
                + "then rebuild.\n\n"
                + "For now, open Minamise and use Choose Files instead."
            )
            return
        }

        guard let items = extensionContext?.inputItems as? [NSExtensionItem] else {
            await failAndClose(String(localized: "Nothing to share."))
            return
        }

        var pendingItems: [SharedImport.PendingItem] = []
        var foundMedia = false

        for item in items {
            guard let providers = item.attachments else { continue }
            for provider in providers {
                guard let result = await loadMedia(from: provider) else { continue }
                foundMedia = true

                do {
                    let fileName = try await SharedImport.copyIntoInbox(
                        from: result.url,
                        preferredName: result.displayName
                    )
                    try? FileManager.default.removeItem(at: result.url)
                    pendingItems.append(
                        SharedImport.PendingItem(
                            fileName: fileName,
                            displayName: result.displayName,
                            createdAt: Date()
                        )
                    )
                } catch {
                    // Keep the other files; one unreadable provider shouldn't discard the batch.
                    try? FileManager.default.removeItem(at: result.url)
                }
            }
        }

        guard !pendingItems.isEmpty else {
            await failAndClose(
                foundMedia
                    ? String(localized: "Couldn’t prepare the file")
                    : String(localized: "Share a video or image file (from Photos or Files).")
            )
            return
        }

        do {
            try SharedImport.writePending(items: pendingItems)
            statusLabel.text = String(localized: "Opening Minamise…")
            openMainAppAndFinish()
        } catch {
            await failAndClose(
                String(localized: "Couldn’t prepare the file") + ": \(error.localizedDescription)"
            )
        }
    }

    private struct LoadedMedia {
        var url: URL
        var displayName: String?
    }

    /// Prefer file representation so large videos are not loaded into RAM.
    private func loadMedia(from provider: NSItemProvider) async -> LoadedMedia? {
        let typeOrder: [UTType] = [
            .movie, .video, .mpeg4Movie, .quickTimeMovie,
            // Prefer still/RAW image types before generic data so ProRAW (.dng) keeps a real extension.
            .rawImage, .image, .jpeg, .png, .heic, .tiff, .gif, .bmp,
            .audio, .mp3, .mpeg4Audio,
            .data, .fileURL,
        ]

        for type in typeOrder {
            guard provider.hasItemConformingToTypeIdentifier(type.identifier) else { continue }

            if type == .fileURL {
                if let url = await loadURL(from: provider) {
                    return LoadedMedia(url: url, displayName: url.lastPathComponent)
                }
                continue
            }

            if let media = await loadFile(from: provider, typeIdentifier: type.identifier) {
                return media
            }
        }
        return nil
    }

    private func loadFile(from provider: NSItemProvider, typeIdentifier: String) async -> LoadedMedia? {
        await withCheckedContinuation { continuation in
            provider.loadFileRepresentation(forTypeIdentifier: typeIdentifier) { url, _ in
                guard let url else {
                    continuation.resume(returning: nil)
                    return
                }
                // Copy out of the temporary location immediately — the system
                // may delete `url` when this callback returns.
                let temp = FileManager.default.temporaryDirectory
                    .appendingPathComponent("share-\(UUID().uuidString).\(url.pathExtension)")
                do {
                    if FileManager.default.fileExists(atPath: temp.path) {
                        try FileManager.default.removeItem(at: temp)
                    }
                    try FileManager.default.copyItem(at: url, to: temp)
                    continuation.resume(returning: LoadedMedia(url: temp, displayName: url.lastPathComponent))
                } catch {
                    continuation.resume(returning: nil)
                }
            }
        }
    }

    private func loadURL(from provider: NSItemProvider) async -> URL? {
        await withCheckedContinuation { continuation in
            provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                if let url = item as? URL {
                    continuation.resume(returning: url)
                } else if let data = item as? Data,
                          let url = URL(dataRepresentation: data, relativeTo: nil) {
                    continuation.resume(returning: url)
                } else {
                    continuation.resume(returning: nil)
                }
            }
        }
    }

    // MARK: - Finish

    private func openMainAppAndFinish() {
        let url = SharedImport.importURL
        // Share extensions cannot call UIApplication.shared.open directly.
        // Walk the responder chain (standard pattern).
        var responder: UIResponder? = self
        while let current = responder {
            if let application = current as? UIApplication {
                application.open(url, options: [:]) { [weak self] _ in
                    self?.extensionContext?.completeRequest(returningItems: nil, completionHandler: nil)
                }
                return
            }
            // openURL: on responders (older pattern still used by share extensions).
            let openSel = sel_registerName("openURL:")
            if current.responds(to: openSel) {
                _ = current.perform(openSel, with: url)
                extensionContext?.completeRequest(returningItems: nil, completionHandler: nil)
                return
            }
            responder = current.next
        }

        // Fallback: finish extension; user can open Minamise manually — pending import waits.
        statusLabel.text = String(localized: "Ready. Open Minamise to continue.")
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.2))
            self?.extensionContext?.completeRequest(returningItems: nil, completionHandler: nil)
        }
    }

    private func failAndClose(_ message: String) async {
        statusLabel.text = message
        spinner.stopAnimating()
        try? await Task.sleep(for: .seconds(3))
        extensionContext?.cancelRequest(
            withError: NSError(domain: "MinamiseShare", code: 1, userInfo: [
                NSLocalizedDescriptionKey: message,
            ])
        )
    }
}
