// The window's toolbar as AppKit kept it (ToolbarRepair): the arrangement 0.80.0's smart album page left, taken from a
// Mac it stopped at Search (issue 18), is let go; the toolbar's own, and one with items taken out, are kept. Each case
// is written to a defaults suite of its own, removed afterwards.
import Foundation

@main
struct ToolbarRepairChecks {
    static let own = ["NSToolbarFlexibleSpaceItem", "com.apple.SwiftUI.navigationSplitView.toggleSidebar",
                      "com.apple.SwiftUI.splitViewSeparator-0", "libraryZoomOut", "libraryZoomIn", "libraryMode",
                      "NSToolbarFlexibleSpaceItem", "NSToolbarSpaceItem", "aspectRatio", "dateScroller", "viewOptions",
                      "utilities", "NSToolbarSpaceItem", "info", "share", "favorite", "rotate", "download",
                      "NSToolbarSpaceItem", "search"]
    static let left = ["NSToolbarFlexibleSpaceItem", "com.apple.SwiftUI.navigationSplitView.toggleSidebar",
                       "com.apple.SwiftUI.splitViewSeparator-0", "libraryZoomOut", "libraryZoomIn", "libraryMode",
                       "NSToolbarFlexibleSpaceItem", "NSToolbarSpaceItem", "search", "aspectRatio", "dateScroller",
                       "viewOptions", "utilities", "NSToolbarSpaceItem", "info", "share", "favorite", "rotate", "download",
                       "NSToolbarSpaceItem"]

    static func kept(after items: [String]) -> Bool {
        let name = "dev.hviid.Verso.ToolbarRepairChecks"
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        defaults.set(["TB Item Identifiers": items, "TB Display Mode": 2], forKey: ToolbarRepair.key)
        ToolbarRepair.run(defaults)
        return defaults.dictionary(forKey: ToolbarRepair.key) != nil
    }

    static func main() {
        precondition(kept(after: own), "the toolbar's own arrangement is kept")
        precondition(!kept(after: left), "the arrangement 0.80.0 left, the search field moved, is let go")
        precondition(!kept(after: own + ["search"]), "a search field twice is let go")
        precondition(kept(after: own.filter { $0 != "share" && $0 != "rotate" }), "items taken out are kept")
        precondition(kept(after: own + ["NSToolbarSpaceItem"]), "a space after the search field is kept")
        precondition(kept(after: ["libraryZoomOut", "libraryZoomIn"]), "a toolbar without the field is kept")
        print("Toolbar repair checks passed: what 0.80.0 left is let go, the toolbar's own and a customized one kept")
    }
}
