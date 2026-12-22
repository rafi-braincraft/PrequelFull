//
//  PhotoLibrarySaver.swift
//  PrequelCraft
//
//  Created by Rafi Mahmud on 22/12/26.
//

import Foundation
import Photos

/// Adds an exported photo or video to the library. Asks only for add-only access.
nonisolated enum PhotoLibrarySaver {
    enum SaveError: LocalizedError {
        case accessDenied
        var errorDescription: String? {
            "Lumicraft can't add to your library. Allow it in Settings › Privacy & Security › Photos."
        }
    }

    static func save(fileAt url: URL, isVideo: Bool) async throws {
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else { throw SaveError.accessDenied }
        try await PHPhotoLibrary.shared().performChanges {
            let options = PHAssetResourceCreationOptions()
            options.shouldMoveFile = false
            PHAssetCreationRequest.forAsset().addResource(with: isVideo ? .video : .photo, fileURL: url, options: options)
        }
    }
}
