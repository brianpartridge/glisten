//
//  StoredEnum.swift
//  Glisten
//

import Foundation

/// An enum whose raw value is stored in a synced column. Issue #118.
///
/// A newer app version can add a case, and iCloud sync brings its text to this version. So a
/// read never fails on a text that this version does not know: `init(rawValue:)` gives
/// `.unknown(text)` and keeps the text. A write stores `rawValue`, which is that same text, so
/// no write replaces the value of the newer version.
///
/// Rules:
/// - Only `init(rawValue:)` makes `unknown`. Do not write `.unknown(...)` in app code.
/// - Two values are equal when their stored texts are equal, so `.unknown("Fade") == .fade`.
///   A `switch` still matches the case, so `init(rawValue:)` never makes `unknown` for a
///   known text.
/// - `allCases` holds only the known cases.
/// - Show a fallback for `unknown`, but write the value as it is.
///
/// `Codable` comes from the standard library, and the `QueryBindable` binding comes from
/// StructuredQueries. Both use `rawValue` and `init(rawValue:)`, so both keep the text.
public protocol StoredEnum: RawRepresentable<String>, CaseIterable, Hashable, Sendable
where AllCases == [Self] {
    /// A stored text that this app version does not know.
    static func unknown(_ text: String) -> Self
}

extension StoredEnum {
    /// Never fails. A text that this version does not know gives `.unknown(text)`.
    public init(rawValue: String) {
        self = Self(knownRawValue: rawValue) ?? .unknown(rawValue)
    }

    /// The known case with this text, or nil when this version does not know the text.
    public init?(knownRawValue: String) {
        guard let known = Self.allCases.first(where: { $0.rawValue == knownRawValue }) else {
            return nil
        }
        self = known
    }

    /// Compares the stored texts. One rule in every context, also in generic code.
    public static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.rawValue == rhs.rawValue
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(rawValue)
    }

    /// False for a text that this version does not know.
    public var isKnown: Bool {
        Self(knownRawValue: rawValue) != nil
    }
}
