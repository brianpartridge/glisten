import UIKit
import GlistenCore

extension Profile {
    var avatarImage: UIImage? {
        guard let data = avatarImageData else { return nil }
        return UIImage(data: data)
    }
}
