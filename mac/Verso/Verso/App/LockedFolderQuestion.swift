/// The question before photos go into the Locked Folder, asked by a grid and by the viewer alike, on the Mac and on the
/// iPhone (compiled there too): the folder hides them until its PIN code opens it, and nothing undoes the move.
enum LockedFolderQuestion {
    static func title(_ count: Int) -> String {
        count == 1
            ? tr("Move Item to the Locked Folder?",
                 comment: "The title of the question before the chosen photo is moved into Immich's Locked Folder.")
            : tr(one: "Move {count} Item to the Locked Folder?", other: "Move {count} Items to the Locked Folder?", count: count,
                 comment: "The title of the question before the chosen photos and videos are moved into Immich's Locked Folder.")
    }

    static var message: String {
        tr("Items in the Locked Folder show only there, once it is opened with your PIN code.",
           comment: "The message of the question before photos are moved into Immich's Locked Folder.")
    }

    static var confirm: String {
        tr("Move to Locked Folder",
           comment: "The button in the question that moves the chosen photos into Immich's Locked Folder.")
    }

    /// The menu item that asks it, on every page but the Locked Folder.
    static var menuItem: String {
        tr("Move to Locked Folder…",
           comment: "A menu item that moves the chosen photos into Immich's Locked Folder, which only a PIN code opens, after asking.")
    }

    /// The menu item in the Locked Folder, which moves photos back at once.
    static var moveOut: String {
        tr("Move Out of the Locked Folder",
           comment: "A menu item on photos in the Locked Folder that moves them back to the library.")
    }
}
