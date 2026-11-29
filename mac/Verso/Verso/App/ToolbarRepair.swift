import Foundation

/// The window's toolbar as AppKit keeps it (`NSToolbar Configuration library`, every page's items in one toolbar): a
/// smart album's page in 0.80.0 laid a second search field into it, and the arrangement it left, the search field moved
/// from its place at the end, stops the app at Search from then on (issue 18). Such an arrangement is let go as Verso
/// starts, and the toolbar takes its own again.
enum ToolbarRepair {
    static let key = "NSToolbar Configuration library"

    static func run(_ defaults: UserDefaults = .standard) {
        guard let configuration = defaults.dictionary(forKey: key),
              let items = configuration["TB Item Identifiers"] as? [String] else { return }
        if !isWhole(items) { defaults.removeObject(forKey: key) }
    }

    /// Whether the search field is there once, after every item but spaces, as each page puts it.
    static func isWhole(_ items: [String]) -> Bool {
        let spaces: Set<String> = ["NSToolbarSpaceItem", "NSToolbarFlexibleSpaceItem"]
        let searches = items.indices.filter { items[$0] == "search" }
        guard searches.count <= 1 else { return false }
        guard let search = searches.first else { return true }
        return items[(search + 1)...].allSatisfy(spaces.contains)
    }
}
