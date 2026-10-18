import Photos

enum PhotoLibraryAuth {
    static var status: PHAuthorizationStatus {
        PHPhotoLibrary.authorizationStatus(for: .readWrite)
    }

    static func canScan(_ status: PHAuthorizationStatus) -> Bool {
        status == .authorized || status == .limited
    }

    static func request() async -> PHAuthorizationStatus {
        await withCheckedContinuation { continuation in
            PHPhotoLibrary.requestAuthorization(for: .readWrite) { status in
                continuation.resume(returning: status)
            }
        }
    }
}

protocol LibraryAuthorizing {
    var status: PHAuthorizationStatus { get }
    func request() async -> PHAuthorizationStatus
}

struct SystemLibraryAuthorizer: LibraryAuthorizing {
    var status: PHAuthorizationStatus { PhotoLibraryAuth.status }
    func request() async -> PHAuthorizationStatus { await PhotoLibraryAuth.request() }
}

protocol LibraryScanning {
    func scan(settings: LibraryScanSettings) async throws -> LibraryScanResult
}

struct SystemLibraryScanner: LibraryScanning {
    func scan(settings: LibraryScanSettings) async throws -> LibraryScanResult {
        try await PhotoLibraryScanner.scan(settings: settings)
    }
}
