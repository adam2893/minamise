import Foundation
import CoreSpotlight
import UniformTypeIdentifiers

/// Indexes Minamise outputs so they can be found in Spotlight.
///
/// Tapping a result reopens the app through CSSearchableItemActionType;
/// ContentView resolves the identifier back to the staged file and offers the
/// share sheet. Identifiers are file names (not full paths) so they survive the
/// container path changing between launches.
enum SpotlightIndexer {

    private static let domainIdentifier = "minamise"

    /// Index a single output file.
    static func index(url: URL, displayName: String, mediaType: EncodingProfile.MediaType) {
        let contentType: UTType
        switch mediaType {
        case .video: contentType = .mpeg4Movie
        case .image: contentType = .image
        case .audio: contentType = .audio
        }

        let attributes = CSSearchableItemAttributeSet(contentType: contentType)
        attributes.title = displayName
        attributes.contentDescription = String(localized: "Minamised by Minamise")
        attributes.contentURL = url

        let item = CSSearchableItem(
            uniqueIdentifier: url.lastPathComponent,
            domainIdentifier: domainIdentifier,
            attributeSet: attributes
        )
        CSSearchableIndex.default().indexSearchableItems([item]) { _ in }
    }

    /// Resolve a Spotlight hit back to its file in Documents.
    static func fileURL(for identifier: String) -> URL? {
        let url = URL.documentsDirectory.appending(path: identifier)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    /// Drop one identifier when its file is deleted.
    static func remove(identifier: String) {
        CSSearchableIndex.default().deleteSearchableItems(withIdentifiers: [identifier]) { _ in }
    }

    /// Remove all Minamise items from Spotlight (reset / cleanup).
    static func clearAll() {
        CSSearchableIndex.default().deleteSearchableItems(withDomainIdentifiers: [domainIdentifier]) { _ in }
    }
}
