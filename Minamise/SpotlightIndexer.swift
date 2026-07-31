import Foundation
import CoreSpotlight
import UniformTypeIdentifiers

/// Indexes saved Minamise output files into Spotlight so users can find
/// "minamised" files via system search.
enum SpotlightIndexer {

    /// Index a single output file.
    static func index(url: URL, displayName: String, mediaType: EncodingProfile.MediaType) {
        let identifier = url.lastPathComponent

        let attributes: CSSearchableItemAttributeSet
        switch mediaType {
        case .video:
            let set = CSSearchableItemAttributeSet(contentType: .mpeg4Movie)
            set.title = displayName
            set.contentDescription = "Minamised by Minamise"
            attributes = set
        case .image:
            let set = CSSearchableItemAttributeSet(contentType: .image)
            set.title = displayName
            set.contentDescription = "Minamised by Minamise"
            attributes = set
        case .audio:
            let set = CSSearchableItemAttributeSet(contentType: .audio)
            set.title = displayName
            set.contentDescription = "Minamised by Minamise"
            attributes = set
        }

        let item = CSSearchableItem(uniqueIdentifier: identifier, domainIdentifier: "minamise", attributeSet: attributes)
        CSSearchableIndex.default().indexSearchableItems([item]) { _ in }
    }

    /// Remove all Minamise items from Spotlight (for reset / cleanup).
    static func clearAll() {
        CSSearchableIndex.default().deleteSearchableItems(withDomainIdentifiers: ["minamise"]) { _ in }
    }
}
