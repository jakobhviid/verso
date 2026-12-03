// The welcome's pages on the Mac, the iPhone and the iPad. The two decisions that change what one sees have pictures,
// drawn from the person's own photos: the looks (a small grid of the newest photos as each lays them out) and Verso
// Drive (the file window it adds to, its files the photos). The rest is a line of text each. Pictures appear as their
// photos come, without fading in.

import SwiftUI

// MARK: Your Library

struct WelcomeLookPage: View {
    let model: WelcomeModel

    var body: some View {
        VStack(spacing: 16) {
            HStack(alignment: .top, spacing: 16) {
                ForEach(WelcomeLook.allCases) { look in
                    WelcomeLookChoice(look: look, chosen: model.look == look, photos: model.newest,
                                      pipeline: model.services.pipeline) { model.choose(look) }
                }
            }
            if model.choiceNeeded && model.look == nil {
                Text(tr("Choose one to go on.", comment: "Under the two looks on the first page of Welcome to Verso, while one must still be chosen."))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } else if !model.choiceNeeded && model.look == nil {
                Text(tr("Your own mix is kept unless you choose one.", comment: "Under the two looks on the first page of Welcome to Verso, for an account whose grid settings were changed before."))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: 560)
    }
}

/// One look: its picture, its name, one line, and a check mark when it is the one chosen.
private struct WelcomeLookChoice: View {
    let look: WelcomeLook
    let chosen: Bool
    let photos: [AssetItem]
    let pipeline: ImagePipeline
    let choose: () -> Void

    var body: some View {
        Button(action: choose) {
            VStack(spacing: 12) {
                WelcomeLookPicture(look: look, photos: photos, pipeline: pipeline)
                VStack(spacing: 3) {
                    Text(look == .photos ? tr("Like Apple Photos", comment: "The name of one of the two looks offered in Welcome to Verso: the grid as Apple's Photos app shows it.") : tr("Like Immich", comment: "The name of one of the two looks offered in Welcome to Verso: the grid as Immich's apps show it."))
                        .font(.headline)
                    Text(look == .photos ? tr("Newest at the bottom, one grid", comment: "Under Like Apple Photos in Welcome to Verso: what that look is.") : tr("Newest at the top, by month", comment: "Under Like Immich in Welcome to Verso: what that look is."))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .multilineTextAlignment(.center)
                Image(systemName: chosen ? "checkmark.circle.fill" : "circle")
                    .font(.title2)
                    .foregroundStyle(chosen ? AnyShapeStyle(.tint) : AnyShapeStyle(.tertiary))
            }
            .padding(14)
            .frame(maxWidth: .infinity)
            .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(.quaternary.opacity(0.6)))
            .overlay {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(chosen ? AnyShapeStyle(.tint) : AnyShapeStyle(.clear), lineWidth: 2.5)
            }
            .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }
}

/// A look's small grid of the newest photos, four to a row, the newest row ringed in the accent colour. Photos': the
/// oldest first, one grid, the newest row at the bottom, the days at the top left. Immich's: the newest month's row at
/// the top under its heading, the month before it starting a row of its own under its heading.
struct WelcomeLookPicture: View {
    let look: WelcomeLook
    let photos: [AssetItem]
    let pipeline: ImagePipeline

    private static let columns = 4
    #if os(macOS)
    /// The Mac's grid's gap (`MacGridZoom.spacing`): 1.5 points, 3 pixels on a Retina screen.
    private static let spacing: CGFloat = 1.5
    #else
    private static let spacing: CGFloat = 2
    #endif
    private static let utc = TimeZone(identifier: "UTC")!

    private enum Row: Identifiable {
        case heading(String)
        case tiles([AssetItem?], newest: Bool)

        var id: String {
            switch self {
            case .heading(let title): "heading " + title
            case .tiles(let tiles, let newest): "tiles \(newest) " + tiles.map { $0?.id ?? "-" }.joined(separator: ",")
            }
        }
    }

    var body: some View {
        GeometryReader { proxy in
            let side = (proxy.size.width - Self.spacing * CGFloat(Self.columns - 1)) / CGFloat(Self.columns)
            VStack(alignment: .leading, spacing: Self.spacing) {
                ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                    switch row {
                    case .heading(let title):
                        Text(title)
                            .font(.system(size: 10, weight: .semibold))
                            .lineLimit(1)
                            .padding(.top, 4)
                            .padding(.bottom, 2)
                    case .tiles(let tiles, let newest):
                        HStack(spacing: Self.spacing) {
                            ForEach(Array(tiles.enumerated()), id: \.offset) { _, photo in
                                WelcomeThumbnail(photo: photo, pipeline: pipeline)
                                    .frame(width: side, height: side)
                            }
                        }
                        .overlay(alignment: .leading) {
                            if newest {
                                RoundedRectangle(cornerRadius: 3, style: .continuous)
                                    .strokeBorder(.tint, lineWidth: 2)
                                    .padding(-3)
                            }
                        }
                    }
                }
            }
            .overlay(alignment: .topLeading) {
                if look == .photos, let days {
                    Text(days)
                        .font(.system(size: 9, weight: .semibold))
                        .lineLimit(1)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(.regularMaterial, in: Capsule())
                        .padding(4)
                }
            }
        }
        // Room for three rows of tiles, or two under their headings, the same for both looks.
        .aspectRatio(1.3, contentMode: .fit)
        .accessibilityHidden(true)
    }

    /// The newest photos the picture shows, the newest first; empty tiles stand for the rest until they come.
    private var shown: [AssetItem] { Array(photos.prefix(11)) }

    private var rows: [Row] {
        look == .photos ? photosRows : immichRows
    }

    /// Eleven photos, the oldest first, in rows of four: the last row, the newest, a short one.
    private var photosRows: [Row] {
        var tiles: [AssetItem?] = shown.reversed()
        tiles.insert(contentsOf: Array(repeating: nil, count: max(0, 11 - tiles.count)), at: 0)
        return stride(from: 0, to: tiles.count, by: Self.columns).map { start in
            let slice = Array(tiles[start..<min(start + Self.columns, tiles.count)])
            return Row.tiles(slice, newest: start + Self.columns >= tiles.count)
        }
    }

    /// The newest month's photos under its heading, then the month before's under its own, a row each at most.
    private var immichRows: [Row] {
        guard !shown.isEmpty else {
            return [.heading(" "), .tiles(Array(repeating: nil, count: 3), newest: true),
                    .heading(" "), .tiles(Array(repeating: nil, count: Self.columns), newest: false)]
        }
        var months: [(title: String, photos: [AssetItem])] = []
        for photo in shown {
            let title = photo.date.map { $0.formatted(Date.FormatStyle(timeZone: Self.utc).month(.wide).year()) } ?? ""
            if months.last?.title == title {
                months[months.count - 1].photos.append(photo)
            } else {
                months.append((title, [photo]))
            }
        }
        var rows: [Row] = []
        for (index, month) in months.prefix(2).enumerated() {
            rows.append(.heading(month.title))
            rows.append(.tiles(Array(month.photos.prefix(Self.columns)), newest: index == 0))
        }
        if months.count == 1, months[0].photos.count > Self.columns {
            rows.append(.tiles(Array(months[0].photos.dropFirst(Self.columns).prefix(Self.columns)), newest: false))
        }
        return rows
    }

    /// The days of the photos shown, as the grid's top left says them.
    private var days: String? {
        let dates = shown.compactMap(\.date)
        guard let first = dates.min(), let last = dates.max() else { return nil }
        return GridDates.range(from: first, to: last)
    }
}

/// A photo's thumbnail, square, or an empty tile; it shows as it comes, without fading in.
struct WelcomeThumbnail: View {
    let photo: AssetItem?
    let pipeline: ImagePipeline
    @State private var image: CGImage?

    var body: some View {
        Rectangle()
            .fill(.quaternary)
            .overlay {
                if let image {
                    Image(decorative: image, scale: 1).resizable().scaledToFill()
                }
            }
            .clipped()
            .task(id: photo?.id) {
                guard let id = photo?.id else {
                    image = nil
                    return
                }
                image = pipeline.cachedThumbnail(id, size: .thumbnail)
                if image == nil { image = await pipeline.thumbnail(id, size: .thumbnail) }
            }
    }
}

// MARK: More in Your Library

struct WelcomeMorePage: View {
    @Bindable var model: WelcomeModel
    @AppStorage(SmartAlbums.enabledKey) private var smartAlbums = false

    var body: some View {
        VStack(spacing: 10) {
            VStack(spacing: 0) {
                if let folders = model.preferences?.folders?.enabled {
                    row(title: tr("Folders", comment: "A switch on the More in Your Library page of Welcome to Verso: the Folders page, photos by the server's folders."), symbol: "folder",
                        line: tr("Your photos by the folders your server keeps them in. Changed in Immich too, for all its apps.", comment: "The line under Folders in Welcome to Verso."),
                        isOn: Binding(get: { folders }, set: { model.setFeature(\.folders, on: $0) }))
                    Divider()
                }
                if let tags = model.preferences?.tags?.enabled {
                    row(title: tr("Tags", comment: "A switch on the More in Your Library page of Welcome to Verso: the Tags page and tag marks on photos."), symbol: "tag",
                        line: tr("Your tags as a page of their own, and a tag on each photo that has one. Changed in Immich too, for all its apps.", comment: "The line under Tags in Welcome to Verso."),
                        isOn: Binding(get: { tags }, set: { model.setFeature(\.tags, on: $0) }))
                    Divider()
                }
                row(title: tr("Smart Albums", comment: "Verso's name for saved searches shown among the albums; here a switch in Settings that turns them on."), symbol: "sparkles.rectangle.stack",
                    line: tr("Searches kept as albums, which fill themselves. They are kept in your iCloud, so Immich's own apps don't show them.", comment: "The line under Smart Albums in Welcome to Verso."),
                    isOn: $smartAlbums)
            }
            .padding(.horizontal, 16)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(.quaternary.opacity(0.6)))
            if let error = model.preferencesError {
                Text(tr("Couldn't change it in Immich: {error}", ["error": error], comment: "In Welcome to Verso, when a switch could not change the account's setting in Immich. {error} is the reason, often the server's own words."))
                    .font(.footnote)
                    .foregroundStyle(.red)
            }
        }
        .frame(maxWidth: 560)
    }

    private func row(title: String, symbol: String, line: String, isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: symbol)
                    .font(.title3)
                    .foregroundStyle(.tint)
                    .frame(width: 28)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.headline)
                    Text(line)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        #if os(macOS)
        .toggleStyle(.switch)
        #endif
        .padding(.vertical, 12)
    }
}

// MARK: Verso Drive

struct WelcomeDrivePage: View {
    let model: WelcomeModel
    private var drive: VersoDrive { VersoDrive.shared }
    @State private var turningOn = false

    /// The drive's name where it shows: Finder's location takes `mount.name`; the Files app names it after the app
    /// (SPEC.md, "In the Files app").
    private var name: String {
        #if os(iOS)
        Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? "Verso" // Untranslated: the app's name
        #else
        drive.name
        #endif
    }

    var body: some View {
        VStack(spacing: 18) {
            WelcomeDrivePicture(photos: Array(model.newest.prefix(6)), pipeline: model.services.pipeline, name: name)
                .frame(maxWidth: 520)
            if drive.isOn {
                VStack(spacing: 4) {
                    Label(tr("Verso Drive is on", comment: "On the Verso Drive page of Welcome to Verso, once Verso Drive is switched on."), systemImage: "checkmark.circle.fill")
                        .font(.headline)
                        .foregroundStyle(.tint)
                    #if os(iOS)
                    Text(tr("In the Files app, open Browse, choose {name} and turn it on.", ["name": name], comment: "On the Verso Drive page of Welcome to Verso on the iPhone and the iPad, once it is on. {name} is the drive's name in the Files app. Use the names your language's iOS gives the Files app and Browse."))
                    #else
                    Text(tr("The first time, click Enable at the top of its Finder window.", comment: "On the Verso Drive page of Welcome to Verso on the Mac, once it is on. Enable is the button Finder shows; use your language's macOS name for it."))
                    #endif
                }
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            } else {
                Button {
                    turningOn = true
                    Task {
                        await drive.setOn(true)
                        turningOn = false
                    }
                } label: {
                    Text(tr("Turn On Verso Drive", comment: "The button on the Verso Drive page of Welcome to Verso that switches Verso Drive on."))
                        .padding(.horizontal, 8)
                }
                #if os(iOS)
                .buttonStyle(.glass)
                #else
                .buttonStyle(.bordered)
                #endif
                .controlSize(.large)
                .disabled(turningOn)
            }
            if let error = drive.error {
                Text(error)
                    .font(.footnote)
                    .foregroundStyle(.red)
            }
        }
    }
}

/// The file window Verso Drive adds to, drawn rather than pictured, so it follows the appearance and its words are
/// translated: on the Mac a Finder window with Verso in its sidebar, on the iPhone and the iPad the Files app's
/// folder; a month of the timeline open, the person's newest photos its files, named as the drive names them.
struct WelcomeDrivePicture: View {
    let photos: [AssetItem]
    let pipeline: ImagePipeline
    let name: String

    private static let utc = TimeZone(identifier: "UTC")!

    var body: some View {
        VStack(spacing: 0) {
            #if os(macOS)
            HStack(spacing: 6) {
                ForEach([Color.red, .yellow, .green], id: \.self) { colour in
                    Circle().fill(colour.opacity(0.8)).frame(width: 10, height: 10)
                }
                Spacer()
                Text(path).font(.caption.weight(.semibold)).lineLimit(1)
                Spacer()
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            Divider()
            HStack(spacing: 0) {
                sidebar
                Divider()
                files.padding(12).frame(maxHeight: .infinity, alignment: .top)
            }
            #else
            HStack {
                Image(systemName: "chevron.left").foregroundStyle(.tint)
                Spacer()
                Text(path).font(.subheadline.weight(.semibold)).lineLimit(1)
                Spacer()
                Image(systemName: "ellipsis").foregroundStyle(.tint)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            files.padding(14)
            #endif
        }
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.background))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(.quaternary))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .shadow(color: .black.opacity(0.12), radius: 10, y: 4)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(tr("{name} in the file manager, with your photos as files", ["name": name], comment: "The accessibility label of the drawing on the Verso Drive page of Welcome to Verso. {name} is the drive's name.")))
    }

    /// The month open: the newest photo's, in the drive's folder names.
    private var path: String {
        let date = photos.first?.date ?? .now
        let year = date.formatted(Date.FormatStyle(timeZone: Self.utc).year())
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = Self.utc
        let month = calendar.component(.month, from: date)
        // The drive's month folders keep their English names in every language (SPEC.md, "Names").
        let english = DateFormatter()
        english.locale = Locale(identifier: "en_US_POSIX")
        let monthName = english.monthSymbols[month - 1]
        return "\(name) › Photos › \(year) › \(String(format: "%02d", month)) \(monthName)"
    }

    #if os(macOS)
    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(tr("Favorites", context: "finder", comment: "The heading of Finder's sidebar section of favorite places in the drawing of a Finder window on the Verso Drive page of Welcome to Verso. Use the name your language's macOS gives it.")).font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
            Label(tr("Desktop", comment: "The Desktop folder in the drawing of a Finder window on the Verso Drive page of Welcome to Verso. Use the name your language's macOS gives it."), systemImage: "menubar.dock.rectangle")
            Label(tr("Documents", comment: "The Documents folder in the drawing of a Finder window on the Verso Drive page of Welcome to Verso. Use the name your language's macOS gives it."), systemImage: "doc")
            Label(tr("Downloads", comment: "The Downloads folder in the drawing of a Finder window on the Verso Drive page of Welcome to Verso. Use the name your language's macOS gives it."), systemImage: "arrow.down.circle")
            Text(tr("Locations", comment: "The heading of Finder's sidebar section of drives and locations in the drawing of a Finder window on the Verso Drive page of Welcome to Verso. Use the name your language's macOS gives it.")).font(.caption2.weight(.semibold)).foregroundStyle(.secondary).padding(.top, 6)
            Label(name, systemImage: "externaldrive.fill")
                .padding(.horizontal, 6)
                .padding(.vertical, 3)
                .background(RoundedRectangle(cornerRadius: 5).fill(.tint.opacity(0.25)))
                .padding(.horizontal, -6)
            Spacer(minLength: 0)
        }
        .font(.caption)
        .labelStyle(WelcomeSidebarLabelStyle())
        .padding(12)
        .frame(width: 140, alignment: .leading)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(.quaternary.opacity(0.4))
    }
    #endif

    private var files: some View {
        let slots: [AssetItem?] = photos.isEmpty ? Array(repeating: nil, count: 6) : photos.map { $0 }
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 10) {
            ForEach(Array(slots.enumerated()), id: \.offset) { _, photo in
                VStack(spacing: 4) {
                    WelcomeThumbnail(photo: photo, pipeline: pipeline)
                        .aspectRatio(4 / 3, contentMode: .fit)
                        .clipShape(RoundedRectangle(cornerRadius: 3))
                    Text(fileName(photo))
                        .font(.system(size: 9))
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    /// The name the drive gives a photo (SPEC.md, "Names"): its capture time, with dots for colons.
    private func fileName(_ photo: AssetItem?) -> String {
        guard let photo, let date = photo.date else { return " " }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = Self.utc
        formatter.dateFormat = "yyyy-MM-dd HH.mm.ss"
        return formatter.string(from: date) + (photo.isVideo ? ".mov" : ".jpg")
    }
}

#if os(macOS)
/// Finder's sidebar rows: a small symbol in the accent colour before the name.
private struct WelcomeSidebarLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 6) {
            configuration.icon.foregroundStyle(.tint).frame(width: 14)
            configuration.title.lineLimit(1)
        }
    }
}
#endif
