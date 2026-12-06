//
//  DeepLink.swift
//  Glisten
//

import Foundation

public enum DeepLink: Equatable, Sendable {
    case profileDetail(identifier: String)

    public var urlString: String {
        switch self {
        case .profileDetail(let identifier):
            return "glisten:/profile/\(identifier)"
        }
    }

    public static func parse(_ url: URL) -> DeepLink? {
        guard url.scheme?.caseInsensitiveCompare("glisten") == .orderedSame else {
            return nil
        }

        let components = url.pathComponents
        guard components.count == 3,
              components[1] == "profile" else {
            return nil
        }

        let identifier = components[2]
        guard !identifier.isEmpty, identifier != "/" else {
            return nil
        }

        return .profileDetail(identifier: identifier)
    }
}

extension DeepLink {
    /// The id of the profile that the link names, or nil when no profile matches. An identifier
    /// that is a UUID matches the profile with that id. Otherwise it matches the first profile
    /// with that name, with no case.
    public func profileID(in profiles: [Profile]) -> Profile.ID? {
        switch self {
        case .profileDetail(let identifier):
            if let profileID = UUID(uuidString: identifier),
               profiles.contains(where: { $0.id == profileID }) {
                return profileID
            }
            return profiles.first {
                $0.name.caseInsensitiveCompare(identifier) == .orderedSame
            }?.id
        }
    }
}
