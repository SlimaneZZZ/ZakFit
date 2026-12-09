import CoreGraphics
import Foundation
import ImageIO
import UIKit

// Prépare la photo pour l'analyse, en mémoire seulement (RG28) : orientation appliquée et plus grand côté réduit
// à 1 024 px. Rien n'est écrit sur disque.
enum MealPhotoImage {
    static let maximumPixelSize = 1024

    static func prepared(from data: Data, maximumPixelSize: Int = maximumPixelSize) -> CGImage? {
        let sourceOptions = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithData(data as CFData, sourceOptions),
              CGImageSourceGetCount(source) > 0 else { return nil }
        let options = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maximumPixelSize,
            kCGImageSourceShouldCacheImmediately: true,
        ] as CFDictionary
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options)
    }

    // Même réduction, hors du thread principal : décoder une grande photo prend du temps (I1, relecture du 09/12).
    static func preparedOffMainThread(from data: Data) async -> CGImage? {
        await Task.detached(priority: .userInitiated) {
            prepared(from: data)
        }.value
    }

    // Photo de l'appareil photo encodée en JPEG en mémoire, hors du thread principal.
    static func jpegDataOffMainThread(from image: UIImage) async -> Data? {
        await Task.detached(priority: .userInitiated) {
            image.jpegData(compressionQuality: 0.9)
        }.value
    }
}
