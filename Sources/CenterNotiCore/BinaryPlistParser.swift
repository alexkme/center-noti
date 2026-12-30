import Foundation

public struct ParsedNotificationPayload: Equatable, Sendable {
    public let bundleID: String
    public let title: String
    public let subtitle: String
    public let body: String

    public init(bundleID: String, title: String, subtitle: String, body: String) {
        self.bundleID = bundleID
        self.title = title
        self.subtitle = subtitle
        self.body = body
    }
}

public enum BinaryPlistParser {
    /// Parses macOS `usernoted` `record.data` binary plist blob.
    /// Typical layout:
    /// {
    ///   "app": "com.tinyspeck.slackmacgap",
    ///   "req": {
    ///     "titl": "Title",
    ///     "subt": "Subtitle",
    ///     "body": "Message body"
    ///   }
    /// }
    public static func parse(data: Data, fallbackBundleID: String = "") -> ParsedNotificationPayload? {
        guard !data.isEmpty else { return nil }
        guard let rawObject = try? PropertyListSerialization.propertyList(
            from: data,
            options: [],
            format: nil
        ) else {
            return nil
        }

        guard let root = rawObject as? [String: Any] else {
            return nil
        }

        let appBundle = (root["app"] as? String)
            ?? (root["bundle"] as? String)
            ?? fallbackBundleID

        let req = (root["req"] as? [String: Any])
            ?? (root["content"] as? [String: Any])
            ?? root

        let title = extractString(from: req, keys: ["titl", "title", "UNNotificationTitle"])
            ?? extractString(from: root, keys: ["titl", "title"])
            ?? ""

        let subtitle = extractString(from: req, keys: ["subt", "subtitle", "UNNotificationSubtitle"])
            ?? extractString(from: root, keys: ["subt", "subtitle"])
            ?? ""

        let body = extractString(from: req, keys: ["body", "message", "UNNotificationBody", "info"])
            ?? extractString(from: root, keys: ["body", "message"])
            ?? ""

        let cleanedBundle = appBundle.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanedSubtitle = subtitle.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanedBody = body.trimmingCharacters(in: .whitespacesAndNewlines)

        if cleanedTitle.isEmpty && cleanedSubtitle.isEmpty && cleanedBody.isEmpty {
            return nil
        }

        return ParsedNotificationPayload(
            bundleID: cleanedBundle,
            title: cleanedTitle,
            subtitle: cleanedSubtitle,
            body: cleanedBody
        )
    }

    private static func extractString(from dict: [String: Any], keys: [String]) -> String? {
        for key in keys {
            if let value = dict[key] as? String, !value.isEmpty {
                return value
            }
            if let nested = dict[key] as? [String: Any],
               let text = nested["text"] as? String ?? nested["body"] as? String,
               !text.isEmpty {
                return text
            }
        }
        return nil
    }
}
