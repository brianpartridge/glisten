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
