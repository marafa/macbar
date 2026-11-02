import Foundation

public enum Formatting {
    public static func cpu(_ percent: Double) -> String {
        percent >= 10 ? "\(Int(percent.rounded()))%" : String(format: "%.1f%%", percent)
    }

    public static func memory(_ bytes: Int64) -> String {
        let mb = Double(bytes) / 1_048_576
        return mb >= 1024 ? String(format: "%.1f GB", mb / 1024) : "\(Int(mb.rounded())) MB"
    }

    /// Dock badge labels are counts ("3"), capped counts ("99+") or short text.
    public static func badgeText(_ label: String?) -> String? {
        guard let label = label?.trimmingCharacters(in: .whitespacesAndNewlines), !label.isEmpty else { return nil }
        if let n = Int(label), n > 999 { return "999+" }
        return label.count > 4 ? String(label.prefix(3)) + "…" : label
    }

    /// Numeric value of a badge, for detecting increases.
    public static func badgeCount(_ label: String?) -> Int? {
        guard let label else { return nil }
        return Int(label.trimmingCharacters(in: CharacterSet.decimalDigits.inverted))
    }
}

public enum IconOverrides {
    public static func fileName(forBundleID bundleID: String) -> String { bundleID + ".png" }

    /// Override name for a folder favorite, e.g. ~/Desktop -> FolderDesktop.png.
    public static func fileName(forFolder path: String, home: String) -> String {
        let standardized = (path as NSString).standardizingPath
        let special: [String: String] = [
            "/Applications": "FolderApplications.png",
            home + "/Applications": "FolderApplications.png",
            home + "/Desktop": "FolderDesktop.png",
            home + "/Documents": "FolderDocuments.png",
            home + "/Movies": "FolderMovies.png",
            home + "/Music": "FolderMusic.png",
            home + "/Pictures": "FolderPictures.png",
            home + "/Public": "FolderPublic.png",
        ]
        return special[standardized] ?? "Folder.png"
    }

    public static func trash(full: Bool) -> String { full ? "TrashFull.png" : "TrashEmpty.png" }
}
