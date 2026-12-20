// AppGroup.swift (WP7). App Group id from Info.plist key PatrolAppGroupID = $(APP_GROUP_ID).
import Foundation

enum AppGroup {
    static let id: String = {
        let raw = Bundle.main.object(forInfoDictionaryKey: "PatrolAppGroupID") as? String ?? ""
        // An unexpanded build variable means the group was never configured.
        return raw.contains("$(") ? "" : raw
    }()

    /// nil when the group container is unavailable (e.g. sideloaded with a rewritten group id).
    /// Every caller must treat nil as "no data" and show "--".
    static func snapshotURL() -> URL? {
        guard !id.isEmpty,
              let container = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: id)
        else { return nil }
        return container.appending(path: "widget-snapshot.json")
    }

    /// Reads the last snapshot. nil = no group, no file, unreadable (locked before first unlock) or corrupt.
    static func readSnapshot() -> WidgetSnapshot? {
        guard let url = snapshotURL(), let data = try? Data(contentsOf: url) else { return nil }
        return WidgetSnapshot.decode(data)
    }

    /// Atomic write with `.completeUntilFirstUserAuthentication` (readable while locked / in CarPlay).
    /// Returns false when the group is unavailable or the write failed; callers just skip the widget then.
    @discardableResult
    static func writeSnapshot(_ s: WidgetSnapshot) -> Bool {
        guard let url = snapshotURL(), let data = try? s.encoded() else { return false }
        do {
            try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            return true
        } catch {
            return false
        }
    }
}
