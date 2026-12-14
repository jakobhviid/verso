/// Where a photo lives in the library: All Photos, or the Archive (Show in All Photos, Show in Archive,
/// `AssetGridModel.homeToShow`). The Mac's alone: the iPhone has its own, alike (ios/Verso/Grid/PhotoActionsMenu.swift),
/// which the grid model, compiled there too, answers with.
enum PhotoHome { case library, archive }
