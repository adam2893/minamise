import Foundation

struct BatchPreset: Codable, Identifiable, Equatable {
    var id: UUID = UUID()
    var name: String
    var profileKind: String
    var qualityFraction: Double
    var destination: String
    var stripMetadata: Bool
}
