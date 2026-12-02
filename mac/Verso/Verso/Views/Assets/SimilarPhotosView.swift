import SwiftUI

/// Find Similar Photos (#41): the grid utilities entry. The caller owns `isPresented` and attaches `similarPhotosSheet`.
struct SimilarPhotosMenuButton: View {
    @Binding var isPresented: Bool
    var body: some View { Button(tr("Find Similar Photos…", comment: "A menu item that opens the Find Similar Photos sheet.")) { isPresented = true } }

    /// Pages showing the user's own photos. A date-range scan always covers the whole library, whatever page opened it.
    static func isAvailable(_ source: GridSource) -> Bool {
        switch source {
        case .library, .favorites, .archive, .person, .largeFiles, .geolocation: true
        default: false
        }
    }
}

extension View {
    func similarPhotosSheet(isPresented: Binding<Bool>, model: AssetGridModel) -> some View {
        sheet(isPresented: isPresented) { SimilarPhotosSheet(grid: model) }
    }
}

struct SimilarPhotosSheet: View {
    private enum Period: Hashable { case days(Int), custom }
    private struct StackRef: Identifiable { let id: String }

    @Environment(LibrarySession.self) private var session
    @Environment(\.dismiss) private var dismiss
    let grid: AssetGridModel
    @State private var model: SimilarPhotosModel?
    @State private var useSelection = false
    @State private var period = Period.days(30)
    @State private var start = SimilarPhotosRange.lastDays(30).start
    @State private var end = SimilarPhotosRange.lastDays(30).end
    @State private var options = SimilarPhotos.Options()
    @State private var confirming = false
    @State private var browsing: StackRef?

    private var selection: [String] { grid.selection.sorted() }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(tr("Find Similar Photos", comment: "In the Find Similar Photos sheet, which finds photos taken close together that look alike and stacks them: its title, and the button that starts looking.")).font(.title2)
                Spacer()
                Button(tr("Done", comment: "A button that closes a sheet or ends editing, keeping what was done.")) { dismiss() }.keyboardShortcut(.cancelAction)
            }
            if let model {
                settings(model)
                Divider()
                status(model)
                results(model)
                footer(model)
            } else { ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity) }
        }
        .padding(20)
        .frame(minWidth: 640, idealWidth: 900, maxWidth: .infinity, minHeight: 520, idealHeight: 700, maxHeight: .infinity)
        .onAppear(perform: makeModel)
        // Closing the sheet stops analysis and any stacking not yet sent.
        .onDisappear { model?.cancel() }
        .sheet(item: $browsing) { ref in
            AssetsStackBrowser(stackID: ref.id, model: grid, didMutate: { model?.invalidateStack(ref.id) })
        }
    }

    private func makeModel() {
        guard model == nil else { return }
        useSelection = selection.count >= 2
        let services = session.services
        let client = session.client
        model = SimilarPhotosModel(
            client: client, userID: session.user?.id, analyzer: SimilarPhotosVisionAnalyzer(client: client),
            isCurrent: { [weak services] in services != nil && MacIntegrationRouter.shared.app?.services === services },
            didChangeLibrary: { [weak session] in session?.invalidateGrids() },
            handleError: { [weak session] in session?.handle($0) })
    }

    private var range: SimilarPhotosRange {
        switch period {
        case .days(let days): .lastDays(days)
        case .custom: SimilarPhotosRange(start: start, end: end)
        }
    }

    // MARK: Settings

    @ViewBuilder private func settings(_ model: SimilarPhotosModel) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if selection.count >= 2 {
                Picker(tr("Look In", comment: "In the Find Similar Photos sheet, which finds photos taken close together that look alike and stacks them: the label of the choice of which photos to look through."), selection: $useSelection) {
                    Text(tr("Selected Photos ({count})", ["count": selection.count.formatted()], comment: "In the Find Similar Photos sheet, which finds photos taken close together that look alike and stacks them: look through the selected photos. {count} is how many.")).tag(true)
                    Text(tr("Date Range", comment: "In the Find Similar Photos sheet, which finds photos taken close together that look alike and stacks them: look through the photos taken in a period.")).tag(false)
                }
                .pickerStyle(.segmented).fixedSize()
            }
            if !useSelection || selection.count < 2 {
                HStack {
                    Picker(tr("Period", comment: "In the Find Similar Photos sheet, which finds photos taken close together that look alike and stacks them: the label of the choice of period."), selection: $period) {
                        Text(tr("Last 30 Days", comment: "In the Find Similar Photos sheet, which finds photos taken close together that look alike and stacks them: a period.")).tag(Period.days(30))
                        Text(tr("Last 3 Months", comment: "In the Find Similar Photos sheet, which finds photos taken close together that look alike and stacks them: a period.")).tag(Period.days(91))
                        Text(tr("Last 12 Months", comment: "In the Find Similar Photos sheet, which finds photos taken close together that look alike and stacks them: a period.")).tag(Period.days(365))
                        Text(tr("Custom Range", comment: "On the Map page, in its settings: show photos from the days chosen.")).tag(Period.custom)
                    }
                    .fixedSize()
                    if period == .custom {
                        DatePicker(tr("From", comment: "In the Find Similar Photos sheet: the first day of the period."), selection: $start, in: ...end, displayedComponents: .date).fixedSize()
                        DatePicker(tr("To", comment: "In the Find Similar Photos sheet: the last day of the period."), selection: $end, in: start..., displayedComponents: .date).fixedSize()
                    }
                }
            }
            // Side by side when the sheet is wide enough, stacked otherwise.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 16) { matchingPickers }
                VStack(alignment: .leading, spacing: 8) { matchingPickers }
            }
            HStack(alignment: .firstTextBaseline) {
                Text(useSelection && selection.count >= 2
                     ? tr("Only the selected photos are checked. Photos that aren't selected, including ones not loaded in this view, aren't.", comment: "In the Find Similar Photos sheet, which finds photos taken close together that look alike and stacks them: under the choice, when it looks through the selected photos.")
                     : tr("Every photo of yours taken in this period is checked, including ones not loaded in this view. Videos, archived photos and photos already in a stack aren't.", comment: "In the Find Similar Photos sheet, which finds photos taken close together that look alike and stacks them: under the choice, when it looks through a period."))
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                Spacer()
                Button(tr("Find Similar Photos", comment: "In the Find Similar Photos sheet, which finds photos taken close together that look alike and stacks them: its title, and the button that starts looking.")) {
                    model.scan(useSelection && selection.count >= 2 ? .selection(selection) : .range(range), options: options)
                }
                .keyboardShortcut(.defaultAction)
                .disabled(model.isBusy)
            }
        }
        .disabled(model.isBusy)
    }

    @ViewBuilder private var matchingPickers: some View {
        Picker(tr("Sensitivity", comment: "In the Find Similar Photos sheet, which finds photos taken close together that look alike and stacks them: the label of how alike photos must be to be grouped."), selection: $options.sensitivity) {
            Text(tr("Strict", comment: "In the Find Similar Photos sheet, which finds photos taken close together that look alike and stacks them: group only near-identical shots.")).tag(SimilarPhotos.Sensitivity.strict)
            Text(tr("Normal", comment: "In the Find Similar Photos sheet, which finds photos taken close together that look alike and stacks them: the usual sensitivity.")).tag(SimilarPhotos.Sensitivity.normal)
            Text(tr("Loose", comment: "In the Find Similar Photos sheet, which finds photos taken close together that look alike and stacks them: also group shots with more movement.")).tag(SimilarPhotos.Sensitivity.loose)
        }
        .fixedSize()
        .help(tr("Strict groups only near-identical shots; Loose also groups shots with more movement.", comment: "In the Find Similar Photos sheet, which finds photos taken close together that look alike and stacks them: the tooltip of Sensitivity."))
        Picker(tr("Time Between Shots", comment: "In the Find Similar Photos sheet, which finds photos taken close together that look alike and stacks them: the label of the longest time between two photos of a group."), selection: $options.maxGap) {
            ForEach(SimilarPhotos.gapChoices, id: \.self) { gap in
                Text(verbatim: "≤ " + Duration.seconds(gap).formatted(.units(allowed: [.seconds], width: .wide))).tag(gap)
            }
        }
        .fixedSize()
    }

    // MARK: Status

    @ViewBuilder private func status(_ model: SimilarPhotosModel) -> some View {
        switch model.phase {
        case .idle:
            Text(tr("Photos taken within a few seconds of each other are compared on this Mac. Nothing changes until you stack the groups you choose.", comment: "In the Find Similar Photos sheet, which finds photos taken close together that look alike and stacks them: before it starts."))
                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        case .collecting(let found):
            progress(Text(tr("Looking for photos… {count} found", ["count": found.formatted()], comment: "In the Find Similar Photos sheet, which finds photos taken close together that look alike and stacks them: while it lists the photos. {count} is how many so far.")), value: nil, model: model)
        case .analyzing(let done, let total):
            progress(Text(tr("Analyzing {done} of {count} photos…", ["done": done.formatted(), "count": total.formatted()], comment: "In the Find Similar Photos sheet, which finds photos taken close together that look alike and stacks them: while it compares the photos.")), value: total > 0 ? Double(done) / Double(total) : nil, model: model)
        case .applying(let done, let total):
            progress(Text(tr("Stacking {done} of {count} groups…", ["done": done.formatted(), "count": total.formatted()], comment: "In the Find Similar Photos sheet, which finds photos taken close together that look alike and stacks them: while it makes the stacks.")), value: total > 0 ? Double(done) / Double(total) : nil, model: model)
        case .ready:
            coverage(model)
        case .tooMany:
            Label(tr("There are more than {count} photos to check. Choose a shorter period or fewer photos so every one can be compared.", ["count": SimilarPhotos.candidateLimit.formatted()], comment: "In the Find Similar Photos sheet, which finds photos taken close together that look alike and stacks them: when there are too many photos to compare."),
                  systemImage: "exclamationmark.triangle")
                .foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
        case .failed(let message):
            Label(message, systemImage: "exclamationmark.triangle").foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func progress(_ text: Text, value: Double?, model: SimilarPhotosModel) -> some View {
        HStack {
            if let value { ProgressView(value: value).frame(maxWidth: 240) } else { ProgressView().controlSize(.small) }
            text.monospacedDigit()
            Spacer()
            Button(tr("Stop", comment: "In the Find Similar Photos sheet, which finds photos taken close together that look alike and stacks them: a button that stops looking.")) { model.cancel() }
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private func coverage(_ model: SimilarPhotosModel) -> some View {
        let coverage = model.coverage
        let excluded = coverage.excluded.values.reduce(0, +)
        VStack(alignment: .leading, spacing: 4) {
            if model.needsRescan {
                Text(tr("A stack changed. Find similar photos again to refresh the suggestions.", comment: "In the Find Similar Photos sheet, which finds photos taken close together that look alike and stacks them: when a stack changed meanwhile.")).foregroundStyle(.secondary)
            } else {
                Text(tr(one: "Checked {photos} photos and found {count} group.", other: "Checked {photos} photos and found {count} groups.", count: model.groups.count, ["photos": coverage.eligible.formatted()], comment: "In the Find Similar Photos sheet, which finds photos taken close together that look alike and stacks them: once it has looked. {photos} is how many photos, {count} how many groups."))
            }
            if excluded > 0 {
                Text(tr(one: "Skipped {count} item: videos, other people's photos, and items in a stack, Recently Deleted or the Locked Folder.", other: "Skipped {count} items: videos, other people's photos, and items in a stack, Recently Deleted or the Locked Folder.", count: excluded, comment: "In the Find Similar Photos sheet, which finds photos taken close together that look alike and stacks them: what it left out."))
                    .foregroundStyle(.secondary)
            }
            if coverage.unreadable > 0 {
                Label(tr(one: "{count} selected item couldn't be loaded and wasn't checked.", other: "{count} selected items couldn't be loaded and weren't checked.", count: coverage.unreadable, comment: "In the Find Similar Photos sheet, which finds photos taken close together that look alike and stacks them: photos it could not read."), systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.orange)
            }
            if coverage.analysisFailures > 0 {
                Label(tr(one: "{count} photo couldn't be analyzed and isn't in any group.", other: "{count} photos couldn't be analyzed and aren't in any group.", count: coverage.analysisFailures, comment: "In the Find Similar Photos sheet, which finds photos taken close together that look alike and stacks them: photos it could not compare."), systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.orange)
            }
        }
        .font(.callout).fixedSize(horizontal: false, vertical: true)
    }

    // MARK: Groups

    @ViewBuilder private func results(_ model: SimilarPhotosModel) -> some View {
        if model.groups.isEmpty {
            if model.phase == .ready && !model.needsRescan {
                ContentUnavailableView(tr("No Similar Photos", comment: "In the Find Similar Photos sheet, which finds photos taken close together that look alike and stacks them: when it found no groups."), systemImage: "square.stack.3d.up.slash",
                                       description: Text(tr("No photos taken close together look alike enough. Try a longer period or a looser sensitivity.", comment: "In the Find Similar Photos sheet, which finds photos taken close together that look alike and stacks them: under No Similar Photos.")))
            } else { Spacer(minLength: 0) }
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    ForEach(model.groups) { group in groupRow(group, model: model) }
                }
            }
        }
    }

    private func groupRow(_ group: SimilarPhotosModel.Group, model: SimilarPhotosModel) -> some View {
        let editable = group.status == .pending && model.phase == .ready
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Toggle(isOn: Binding(get: { group.included }, set: { model.setIncluded($0, groupID: group.id) })) {
                    Text(title(group)).font(.headline)
                }
                .toggleStyle(.checkbox)
                .disabled(!editable)
                .help(tr("Include this group when stacking", comment: "In the Find Similar Photos sheet, which finds photos taken close together that look alike and stacks them: the tooltip of a group's checkbox."))
                Text(tr(one: "{count} photo", other: "{count} photos", count: group.activeMembers.count, comment: "In the Find Similar Photos sheet, which finds photos taken close together that look alike and stacks them: how many photos a group has.")).foregroundStyle(.secondary)
                Spacer()
                if editable && !group.removed.isEmpty {
                    Button(tr("Restore Removed Photos", comment: "In the Find Similar Photos sheet, which finds photos taken close together that look alike and stacks them: a button that puts the photos taken out of a group back.")) { model.restoreMembers(of: group.id) }
                }
                statusLabel(group)
            }
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach(group.activeMembers) { member in tile(member, group: group, editable: editable, model: model) }
                }
                .padding(.bottom, 4)
            }
            if group.activeMembers.count < SimilarPhotos.minMembers {
                Text(tr("A stack needs at least two photos.", comment: "In the Find Similar Photos sheet, which finds photos taken close together that look alike and stacks them: under a group with fewer than two photos left.")).font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(12)
        .background(.quaternary.opacity(0.35), in: .rect(cornerRadius: 10))
        .opacity(group.included || !editable ? 1 : 0.55)
    }

    private func title(_ group: SimilarPhotosModel.Group) -> String {
        guard let first = group.members.first.flatMap({ model?.assets[$0.id] }), let date = ImmichDate.parse(first.localDateTime) else { return "" }
        return ImmichDate.long(date)
    }

    private func tile(_ member: SimilarPhotos.Candidate, group: SimilarPhotosModel.Group, editable: Bool, model: SimilarPhotosModel) -> some View {
        let isCover = group.cover == member.id
        let asset = model.assets[member.id]
        return Button { model.setCover(member.id, in: group.id) } label: {
            ThumbnailCell(asset: asset.map(AssetItem.init), isSelected: isCover, size: .thumbnail)
                .frame(width: 128, height: 128)
                .clipShape(.rect(cornerRadius: 6))
                .overlay(alignment: .topLeading) {
                    if isCover {
                        Label(member.id == group.suggestedCover ? tr("Suggested Cover", comment: "In the Find Similar Photos sheet, which finds photos taken close together that look alike and stacks them: the badge on the photo it suggests as the stack's cover.") : tr("Cover", comment: "In the Find Similar Photos sheet, which finds photos taken close together that look alike and stacks them: the badge on the photo chosen as the stack's cover; also its accessibility value."), systemImage: "star.fill")
                            .font(.caption2.weight(.semibold)).foregroundStyle(.white)
                            .padding(.horizontal, 6).padding(.vertical, 3)
                            .background(.black.opacity(0.65), in: .capsule).padding(5)
                    }
                }
        }
        .buttonStyle(.plain)
        .disabled(!editable)
        .help(asset?.originalFileName ?? "")
        .accessibilityLabel(Text(asset?.originalFileName ?? ""))
        .accessibilityValue(isCover ? Text(tr("Cover", comment: "In the Find Similar Photos sheet, which finds photos taken close together that look alike and stacks them: the badge on the photo chosen as the stack's cover; also its accessibility value.")) : Text(verbatim: ""))
        .accessibilityHint(editable ? Text(tr("Makes this photo the cover", comment: "In the Find Similar Photos sheet, which finds photos taken close together that look alike and stacks them: the accessibility hint of a photo of a group.")) : Text(verbatim: ""))
        .overlay(alignment: .topTrailing) {
            if editable {
                Button { model.remove(member.id, from: group.id) } label: {
                    Image(systemName: "xmark.circle.fill").font(.title3)
                        .symbolRenderingMode(.palette).foregroundStyle(.white, .black.opacity(0.6))
                }
                .buttonStyle(.plain).padding(4)
                .help(tr("Remove from Group", comment: "In the Find Similar Photos sheet, which finds photos taken close together that look alike and stacks them: a button that takes the photo out of the group; also its tooltip."))
                .accessibilityLabel(tr("Remove from Group", comment: "In the Find Similar Photos sheet, which finds photos taken close together that look alike and stacks them: a button that takes the photo out of the group; also its tooltip."))
            }
        }
        .contextMenu {
            if editable {
                Button(tr("Make Cover", comment: "In the Find Similar Photos sheet, which finds photos taken close together that look alike and stacks them: a menu item that makes the photo the stack's cover.")) { model.setCover(member.id, in: group.id) }.disabled(isCover)
                Button(tr("Remove from Group", comment: "In the Find Similar Photos sheet, which finds photos taken close together that look alike and stacks them: a button that takes the photo out of the group; also its tooltip.")) { model.remove(member.id, from: group.id) }
            }
        }
    }

    @ViewBuilder private func statusLabel(_ group: SimilarPhotosModel.Group) -> some View {
        switch group.status {
        case .pending: EmptyView()
        case .stacked(let stackID):
            Label(tr("Stacked", comment: "In the Find Similar Photos sheet, which finds photos taken close together that look alike and stacks them: a group that is now a stack."), systemImage: "checkmark.circle.fill").foregroundStyle(.green)
            Button(tr("Open Stack…", comment: "In the Find Similar Photos sheet, which finds photos taken close together that look alike and stacks them: a button that opens the new stack's sheet.")) { browsing = StackRef(id: stackID) }
        case .coverNotSet(let stackID):
            Label(tr("Stacked; the cover couldn't be set", comment: "In the Find Similar Photos sheet, which finds photos taken close together that look alike and stacks them: a group that is now a stack, without the cover chosen."), systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
            Button(tr("Open Stack…", comment: "In the Find Similar Photos sheet, which finds photos taken close together that look alike and stacks them: a button that opens the new stack's sheet.")) { browsing = StackRef(id: stackID) }
        case .changed:
            Label(tr("Skipped: photos changed since the scan", comment: "In the Find Similar Photos sheet, which finds photos taken close together that look alike and stacks them: a group left out because its photos changed."), systemImage: "arrow.triangle.2.circlepath").foregroundStyle(.orange)
        case .failed(let message):
            Label(message, systemImage: "xmark.octagon").foregroundStyle(.red).lineLimit(2).help(message)
        }
    }

    // MARK: Footer

    private func footer(_ model: SimilarPhotosModel) -> some View {
        let count = model.stackableGroups.count
        return HStack {
            Text(tr("Suggestions can be wrong. Click a photo to make it the cover. Nothing is deleted.", comment: "In the Find Similar Photos sheet, which finds photos taken close together that look alike and stacks them: above the groups."))
                .font(.caption).foregroundStyle(.secondary)
            Spacer()
            Button(tr(one: "Stack {count} Group…", other: "Stack {count} Groups…", count: count, comment: "In the Find Similar Photos sheet, which finds photos taken close together that look alike and stacks them: the button that stacks the groups checked, after asking.")) { confirming = true }
                .disabled(count == 0 || model.phase != .ready)
        }
        .confirmationDialog(tr(one: "Stack {count} group?", other: "Stack {count} groups?", count: count, comment: "In the Find Similar Photos sheet, which finds photos taken close together that look alike and stacks them: the question before stacking the groups checked."), isPresented: $confirming, titleVisibility: .visible) {
            Button(tr("Stack Groups", comment: "In the Find Similar Photos sheet, which finds photos taken close together that look alike and stacks them: the button that stacks the groups, in the question before.")) { Task { await model.apply() } }
        } message: {
            Text(tr("Each group becomes a stack in Immich with its cover on top. You can change the cover or unstack later. No photo is deleted.", comment: "In the Find Similar Photos sheet, which finds photos taken close together that look alike and stacks them: under the question before stacking."))
        }
    }
}
