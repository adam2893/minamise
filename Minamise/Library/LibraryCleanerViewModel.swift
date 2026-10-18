import Foundation
import Observation
import Photos

@MainActor
@Observable
final class LibraryCleanerViewModel {
    private let scanner: any LibraryScanning
    private let authorizer: any LibraryAuthorizing

    var settings = LibraryScanSettings()
    var authStatus: PHAuthorizationStatus
    var candidates: [LibraryCandidate] = []
    var selectedIDs: Set<String> = []
    var isScanning = false
    var scannedCount = 0
    var lastScanDate: Date?
    var errorMessage: String?

    init(
        scanner: any LibraryScanning = SystemLibraryScanner(),
        authorizer: any LibraryAuthorizing = SystemLibraryAuthorizer()
    ) {
        self.scanner = scanner
        self.authorizer = authorizer
        self.authStatus = authorizer.status

        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-UI_TEST_LIBRARY_PHOTOS_ONLY") {
            settings.minVideoSizeMB = 1000
            settings.minPhotoSizeMB = 1
        }
        #endif
    }

    var canScan: Bool {
        PhotoLibraryAuth.canScan(authStatus) && !isScanning
    }

    var isLimited: Bool { authStatus == .limited }
    var isDenied: Bool { authStatus == .denied || authStatus == .restricted }

    var selectedCandidates: [LibraryCandidate] {
        candidates.filter { selectedIDs.contains($0.id) }
    }

    var selectedBytes: Int64 {
        selectedCandidates.reduce(0) { $0 + $1.fileSize }
    }

    var selectedSavings: ClosedRange<Int64> {
        LibraryHeuristics.totalEstimatedSavings(selectedCandidates)
    }

    var totalBytes: Int64 {
        candidates.reduce(0) { $0 + $1.fileSize }
    }

    var estimatedSavings: ClosedRange<Int64> {
        LibraryHeuristics.totalEstimatedSavings(candidates)
    }

    var allSelected: Bool {
        !candidates.isEmpty && selectedIDs.count == candidates.count
    }

    func refreshAuthStatus() {
        authStatus = authorizer.status
    }

    func requestAccess() async {
        authStatus = await authorizer.request()
        if PhotoLibraryAuth.canScan(authStatus) {
            await scan()
        }
    }

    func scan() async {
        guard !isScanning else { return }
        refreshAuthStatus()
        guard PhotoLibraryAuth.canScan(authStatus) else {
            errorMessage = String(localized: "Photos access is required to scan your library.")
            return
        }

        isScanning = true
        errorMessage = nil
        defer { isScanning = false }

        do {
            let result = try await scanner.scan(settings: settings)
            candidates = result.candidates
            scannedCount = result.scannedCount
            selectedIDs.removeAll()
            lastScanDate = .now
        } catch is CancellationError {
            // Keep the previous results when a scan is cancelled.
        } catch LibraryScanError.notAuthorized {
            authStatus = authorizer.status
            errorMessage = String(localized: "Photos access is required to scan your library.")
        } catch {
            errorMessage = String(localized: "Couldn't scan the library: \(error.localizedDescription)")
        }
    }

    func toggle(_ candidate: LibraryCandidate) {
        if selectedIDs.contains(candidate.id) {
            selectedIDs.remove(candidate.id)
        } else {
            selectedIDs.insert(candidate.id)
        }
    }

    func selectAll() {
        selectedIDs = Set(candidates.map(\.id))
    }

    func deselectAll() {
        selectedIDs.removeAll()
    }
}
