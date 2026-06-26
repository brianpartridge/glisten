import UIKit
import GlistenCore

extension Profile {
    var avatarImage: UIImage? {
        guard let data = avatarImageData else { return nil }
        return UIImage(data: data)
    }
}

extension UIImage {
    /// Returns JPEG data sized for storing as a profile avatar — downsampled
    /// so the persisted blob stays small enough for iCloud sync.
    func avatarJPEGData(maxDimension: CGFloat = 512, compressionQuality: CGFloat = 0.8) -> Data? {
        let longest = max(size.width, size.height)
        guard longest > maxDimension else {
            return jpegData(compressionQuality: compressionQuality)
        }
        let scale = maxDimension / longest
        let newSize = CGSize(width: size.width * scale, height: size.height * scale)
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        let renderer = UIGraphicsImageRenderer(size: newSize, format: format)
        let resized = renderer.image { _ in
            draw(in: CGRect(origin: .zero, size: newSize))
        }
        return resized.jpegData(compressionQuality: compressionQuality)
    }
}
