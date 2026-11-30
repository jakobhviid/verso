// What the bars read (ARCHITECTURE.md, "The map's top on the iPhone and the iPad"): iOS takes a bar's edge effect from
// the scroll view the controllers name as their content (`setContentScrollView`). A page's grid and its cards are
// UIKit's collection views inside SwiftUI, and the controllers between the page and the tab bar (SwiftUI's navigation
// controller, the tab's own hosting controller) name none. The page's collection names itself to each of them, up to
// the tab bar, and takes itself back as it leaves the window. It also turns the tab bar dark while photos are under it,
// blending over a quarter of a second as Photos' does: iOS does not turn it dark over the grid by itself, and SwiftUI's
// `toolbarColorScheme(_:for: .tabBar)` neither reaches an iPad's, at the top, nor blends.

import UIKit

@MainActor final class BarContent {
    private struct Named { weak var controller: UIViewController? }
    private var named: [Named] = []
    private weak var tabBarController: UITabBarController?
    /// Photos are under the tab bar, which is then dark.
    private var tabBarDark = false

    /// The grid or cards that set each tab bar's appearance last: the one that came into the window last. A push or a
    /// pop brings the new page's in before the old page's leaves, and only the owner puts the bar back as it leaves.
    private struct Owner { weak var content: BarContent? }
    private static var owners: [ObjectIdentifier: Owner] = [:]

    private var ownsTabBar: Bool {
        tabBarController.map { Self.owners[ObjectIdentifier($0)]?.content === self } ?? false
    }

    /// Photos came under the tab bar, or left it.
    func tabBar(dark: Bool) {
        tabBarDark = dark
        applyTabBar(blending: true)
    }

    /// The tab bar controller's own views beside the one holding the tabs' pages are its bars: the tab bar with its
    /// accessory on a phone, the floating tab bar at the top on an iPad (neither the controller's `tabBar`).
    private func applyTabBar(blending: Bool = false, dark: Bool? = nil) {
        guard let controller = tabBarController, ownsTabBar else { return }
        let style: UIUserInterfaceStyle = (dark ?? tabBarDark) ? .dark : .unspecified
        let page = controller.selectedViewController?.view
        for bar in controller.view.subviews where page.map({ !$0.isDescendant(of: bar) }) ?? true {
            guard bar.overrideUserInterfaceStyle != style else { continue }
            guard blending, bar.window != nil else {
                bar.overrideUserInterfaceStyle = style
                continue
            }
            UIView.animate(withDuration: 0.25, delay: 0, options: [.allowUserInteraction, .curveEaseInOut]) {
                bar.overrideUserInterfaceStyle = style
                bar.layoutIfNeeded()
            }
        }
    }

    /// The scroll view came into a window or left it.
    func moved(_ view: UIScrollView) {
        guard view.window != nil else {
            for case let controller? in named.map(\.controller) {
                for edge: NSDirectionalRectEdge in [.top, .bottom] where controller.contentScrollView(for: edge) === view {
                    controller.setContentScrollView(nil, for: edge)
                }
            }
            named = []
            if let controller = tabBarController, ownsTabBar {
                applyTabBar(dark: false)
                Self.owners[ObjectIdentifier(controller)] = nil
            }
            tabBarController = nil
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
        tabBarController = controller as? UITabBarController
        if let tabBarController {
            Self.owners[ObjectIdentifier(tabBarController)] = Owner(content: self)
        }
        applyTabBar()
    }
}
