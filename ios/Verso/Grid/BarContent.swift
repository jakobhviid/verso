// What the bars' glass reads (ARCHITECTURE.md, "The map's top on the iPhone and the iPad"): iOS fits a bar's glass, and
// its light or dark look, to the scroll view the controllers name as their content (`setContentScrollView`). A page's
// grid and its cards are UIKit's collection views inside SwiftUI, and the controllers between the page and the tab bar
// (SwiftUI's navigation controller, the tab's own hosting controller) named none, so the tab bar read the page's
// background and stayed light over photos, as did the glass beside it. The page's collection names itself to each of
// them, up to the tab bar, and takes itself back as it leaves the window.

import UIKit

@MainActor final class BarContent {
    private struct Named { weak var controller: UIViewController? }
    private var named: [Named] = []

    /// The scroll view came into a window or left it.
    func moved(_ view: UIScrollView) {
        guard view.window != nil else {
            for case let controller? in named.map(\.controller) {
                for edge: NSDirectionalRectEdge in [.top, .bottom] where controller.contentScrollView(for: edge) === view {
                    controller.setContentScrollView(nil, for: edge)
                }
            }
            named = []
            return
        }
        var responder: UIResponder? = view
        var first: UIViewController?
        while let next = responder?.next {
            if let controller = next as? UIViewController { first = controller; break }
            responder = next
        }
        named = []
        var controller = first
        while let current = controller, !(current is UITabBarController) {
            current.setContentScrollView(view, for: .top)
            current.setContentScrollView(view, for: .bottom)
            named.append(Named(controller: current))
            controller = current.parent
        }
    }
}
