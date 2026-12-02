import SwiftUI

struct SharedLinkEditor: View {
    @Environment(LibrarySession.self) private var session
    @Environment(\.dismiss) private var dismiss
    var link: SharedLink?
    var albumID: String?
    var assetIDs: [String] = []
    @State private var options = SharingOptions()
    @State private var expires = false
    @State private var expiry = Date().addingTimeInterval(86400 * 7)
    @State private var busy = false
    @State private var error: String?
    @State private var resultURL: URL?
    @State private var preservePassword = true

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(link == nil ? tr("Create Public Link", comment: "In the sheet that makes or edits a shared link: its title when it makes one.") : tr("Edit Public Link", comment: "In the sheet that makes or edits a shared link: its title when it edits one.")).font(.title2.bold())
            if let resultURL {
                Text(resultURL.absoluteString).textSelection(.enabled)
                HStack {
                    Button(tr("Copy Link", comment: "A button or menu item that copies a web address to the clipboard.")) { SharingClipboard.copy(resultURL) }
                    ShareLink(item: resultURL)
                    Spacer()
                    Button(tr("Done", comment: "A button that closes a sheet or ends editing, keeping what was done.")) { dismiss() }.keyboardShortcut(.defaultAction)
                }
            } else {
                Form {
                    TextField(tr("Description", comment: "In the sheet that makes or edits a shared link: the field for the link's description, shown to visitors."), text: $options.description)
                    TextField(tr("Custom URL slug", comment: "In the sheet that makes or edits a shared link: the field for the end of the link's web address, chosen by the person."), text: $options.slug)
                    if link?.hasPassword == true {
                        Toggle(tr("Keep existing password", comment: "In the sheet that makes or edits a shared link: a switch that keeps the link's password as it is."), isOn: $preservePassword.animation(.smooth(duration: 0.25)))
                    }
                    if link?.hasPassword != true || !preservePassword {
                        SecureField(tr("Password (empty for none)", comment: "In the sheet that makes or edits a shared link: the field for the link's password."), text: $options.password)
                    }
                    Toggle(tr("Expires", comment: "In the sheet that makes or edits a shared link: a switch that gives the link an end date."), isOn: $expires.animation(.smooth(duration: 0.25)))
                    if expires { DatePicker(tr("Expiration", comment: "In the sheet that makes or edits a shared link: the day the link stops working."), selection: $expiry, in: min(Date(), expiry)...) }
                    Toggle(tr("Show metadata", comment: "In the sheet that makes or edits a shared link: a switch that shows visitors the photos' details."), isOn: $options.showMetadata)
                        .onChange(of: options.showMetadata) { _, value in if !value { options.allowDownload = false } }
                    Toggle(tr("Allow download", comment: "In the sheet that makes or edits a shared link: a switch that lets visitors download the photos."), isOn: $options.allowDownload).disabled(!options.showMetadata)
                    Toggle(tr("Allow upload", comment: "In the sheet that makes or edits a shared link: a switch that lets visitors add photos."), isOn: $options.allowUpload.animation(.smooth(duration: 0.25)))
                    if options.allowUpload { Text(tr("Visitors can upload photos to your account.", comment: "In the sheet that makes or edits a shared link: under Allow upload.")).font(.caption).foregroundStyle(.secondary) }
                }.formStyle(.grouped)
                if let error { Text(error).foregroundStyle(.red).textSelection(.enabled) }
                HStack {
                    Button(tr("Cancel", comment: "A button that closes a dialog or sheet without doing anything.")) { dismiss() }.keyboardShortcut(.cancelAction)
                    Spacer()
                    if busy { ProgressView().controlSize(.small) }
                    Button(link == nil ? tr("Create Link", comment: "In the sheet that makes or edits a shared link: the button that makes the link.") : tr("Save", comment: "A button that saves the changes made in a sheet or form.")) { Task { await save() } }
                        .keyboardShortcut(.defaultAction).disabled(busy)
                }
            }
        }
        .padding(24).frame(width: 480)
        .onAppear {
            if let link {
                options.description = link.description ?? ""
                options.slug = link.slug ?? ""
                options.allowDownload = link.allowDownload
                options.allowUpload = link.allowUpload
                options.showMetadata = link.showMetadata
                if let date = link.expiresAt.flatMap(ImmichDate.parse) { expires = true; expiry = date }
            }
        }
    }

    private func save() async {
        error = nil
        busy = true
        defer { busy = false }
        options.expiresAt = expires ? ISO8601DateFormatter().string(from: expiry) : nil
        do {
            let result: SharedLink
            if let link {
                // The response only indicates password presence; never send its masked value back.
                result = try await session.client.editSharedLink(link.id, options: options, keepPassword: link.hasPassword && preservePassword)
            } else {
                result = try await session.client.createSharedLink(albumID: albumID, assetIDs: assetIDs, options: options)
            }
            resultURL = try ImmichClient.sharingURL(result, externalDomain: nil, serverURL: session.client.serverURL)
            resultURL = try await session.client.sharingPublicURL(result)
            await session.sharing.reload()
        } catch { self.error = error.localizedDescription; session.handle(error) }
    }
}
