// Making a shared link, or changing one, in a sheet: what it is called, its own address, a password, until when it
// works, and what visitors may do. A new link's address follows, to copy or share; made from the share sheet's Create
// Link… (ShareLinkActivity), it opens in a share sheet at once, and the form is the share sheet's to close.

import SwiftUI

struct SharedLinkForm: View {
    let session: LibrarySession
    /// The link to change; nil for a new one.
    var link: SharedLink?
    /// The album a new link shares, or nil for chosen photos.
    var albumID: String?
    /// The photos a new link to chosen photos shares.
    var assetIDs: [String] = []
    /// Shown by the share sheet's Create Link…: told when it is done, with whether a link was made, in place of closing
    /// itself, as the share sheet closes it.
    var finish: ((Bool) -> Void)? = nil

    @Environment(\.dismiss) private var dismiss
    @State private var options = SharingOptions()
    @State private var expires = false
    @State private var expiry = Date().addingTimeInterval(7 * 86_400)
    @State private var keepsPassword = true
    @State private var busy = false
    @State private var error: String?
    /// The new link's address, once it is made.
    @State private var madeAddress: URL?
    /// The new link's address in a share sheet, from the share sheet's Create Link….
    @State private var sharedAddress: SharedLinkAddress?
    @State private var copied = false

    var body: some View {
        NavigationStack {
            Form {
                if let madeAddress {
                    made(madeAddress)
                } else {
                    fields
                }
            }
            .navigationTitle(link == nil
                             ? tr("New Link", comment: "The title of the sheet that makes a new shared link.")
                             : tr("Edit Link",
                                  comment: "A button or menu item that opens a shared link's settings: its password, expiry and what visitors may do."))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbar }
            .alert(errorTitle, isPresented: errorShown) {
                Button(tr("OK", comment: "A button that closes a message after it has been read.")) { error = nil }
            } message: {
                Text(error ?? "")
            }
            .sensoryFeedback(.success, trigger: copied)
            // Sent or copied, the share sheet's Create Link… is done; closed, the address shows here still.
            .shareSheet(address: $sharedAddress) { completed in if completed { close(made: true) } }
        }
        // The share sheet's form closes only through Cancel or Done, which tell the share sheet.
        .interactiveDismissDisabled(busy || finish != nil)
        .onAppear(perform: fillFromLink)
    }

    /// Closes the form, or tells the share sheet it is done, which closes it.
    private func close(made: Bool) {
        if let finish { finish(made) } else { dismiss() }
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        if madeAddress != nil {
            ToolbarItem(placement: .confirmationAction) {
                Button(tr("Done",
                          comment: "A button that closes a sheet or ends editing, keeping what was done.")) { close(made: true) }
            }
        } else {
            ToolbarItem(placement: .cancellationAction) {
                Button(tr("Cancel",
                          comment: "A button that closes a sheet, dialog or question without doing anything."), role: .cancel) { close(made: false) }
                    .disabled(busy)
            }
            ToolbarItem(placement: .confirmationAction) {
                if busy {
                    ProgressView()
                } else {
                    Button(link == nil
                           ? tr("Create",
                                comment: "The button of the sheet making a shared link that makes it with the settings above.")
                           : tr("Save",
                                comment: "A button that keeps the changes made on the sheet or page it is on.")) { Task { await save() } }
                }
            }
        }
    }

    @ViewBuilder private var fields: some View {
        Section {
            TextField(tr("Description",
                         comment: "The field for a shared link's description, which names it in Verso and Immich."),
                      text: $options.description)
            TextField(tr("Custom Address",
                         comment: "The field for the last part of a shared link's address, in place of its random one."),
                      text: $options.slug)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
        } footer: {
            Text(tr("A custom address replaces the link's random one, so it is easier to type.",
                    comment: "The footer under a shared link's description and custom address, in its settings."))
        }
        Section {
            if link?.hasPassword == true {
                Toggle(tr("Keep the Password",
                          comment: "A switch in a shared link's settings that keeps the password it has; off, a new one is typed."),
                       isOn: $keepsPassword)
            }
            if link?.hasPassword != true || !keepsPassword {
                SecureField(tr("Password",
                               comment: "The field for a shared link's password, and the header of its group in the link's settings."), text: $options.password)
            }
        } header: {
            Text(tr("Password",
                    comment: "The field for a shared link's password, and the header of its group in the link's settings."))
        } footer: {
            Text(tr("Without a password, anyone with the link can open it.",
                    comment: "The footer under a shared link's password, in its settings."))
        }
        Section {
            Toggle(tr("Expires",
                      comment: "A switch in a shared link's settings: the link stops working at a set time."), isOn: $expires)
            if expires {
                DatePicker(tr("Works Until",
                              comment: "The date and time a shared link stops working, chosen in its settings."),
                           selection: $expiry, in: min(Date(), expiry)...)
            }
        }
        Section {
            Toggle(tr("Show Metadata",
                      comment: "A switch in a shared link's settings: visitors see each photo's details, as its date, place and camera."),
                   isOn: $options.showMetadata)
                .onChange(of: options.showMetadata) { _, shown in if !shown { options.allowDownload = false } }
            Toggle(tr("Allow Download",
                      comment: "A switch in a shared link's settings: visitors may download the photos."),
                   isOn: $options.allowDownload)
                .disabled(!options.showMetadata)
            Toggle(tr("Allow Upload",
                      comment: "A switch in a shared link's settings: visitors may upload photos to the account."),
                   isOn: $options.allowUpload)
        } header: {
            Text(tr("Visitors",
                    comment: "The header of the group in a shared link's settings with what the people who open it may do."))
        } footer: {
            if options.allowUpload {
                Text(tr("Visitors can upload photos to your account.",
                        comment: "The footer under what a shared link's visitors may do, when they may upload."))
            } else {
                Text(tr("Metadata is each photo's details, such as its date, place and camera.",
                        comment: "The footer under what a shared link's visitors may do, saying what Show Metadata shows."))
            }
        }
    }

    private func made(_ address: URL) -> some View {
        SharedLinkAddressSection(address: address,
                                 title: tr("Link Created",
                                           comment: "A heading above a new shared link's address, once it is made."),
                                 footer: madeFooter, copied: $copied)
    }

    private var errorTitle: String {
        link == nil
            ? tr("Couldn't Make the Link", comment: "The title of an alert when a new shared link could not be made.")
            : tr("Couldn't Save the Link",
                 comment: "The title of an alert when a shared link's changed settings could not be saved.")
    }

    /// Who can open the new link.
    private var madeFooter: String {
        options.password.isEmpty
            ? tr("Anyone with the link can open it.",
                 comment: "Under a new shared link's address: who may open it, when it has no password.")
            : tr("Anyone with the link and its password can open it.",
                 comment: "Under a new shared link's address: who may open it, when it has a password.")
    }

    private var errorShown: Binding<Bool> {
        Binding(get: { error != nil }, set: { shown in if !shown { error = nil } })
    }

    private func fillFromLink() {
        guard let link else { return }
        options.description = link.description ?? ""
        options.slug = link.slug ?? ""
        options.allowDownload = link.allowDownload
        options.allowUpload = link.allowUpload
        options.showMetadata = link.showMetadata
        if let date = link.expiresAt.flatMap(ImmichDate.parse) {
            expires = true
            expiry = date
        }
    }

    private func save() async {
        error = nil
        busy = true
        defer { busy = false }
        options.expiresAt = expires ? expiry.ISO8601Format() : nil
        do {
            if let link {
                // The server says only whether a link has a password; its masked value is never sent back.
                let edited = try await session.client.editSharedLink(link.id, options: options,
                                                                     keepPassword: link.hasPassword && keepsPassword)
                session.services.linkPreviews.forget(edited.id)
                await session.sharing.reload()
                close(made: true)
            } else {
                let created = try await session.client.createSharedLink(albumID: albumID, assetIDs: assetIDs, options: options)
                await session.sharing.reload()
                let address = try await SharedLinkAddresses.shared.address(created, client: session.client)
                madeAddress = address
                if finish != nil { sharedAddress = SharedLinkAddress(url: address) }
            }
        } catch {
            session.handle(error)
            self.error = error.localizedDescription
        }
    }
}

/// A link's address with Copy Link and Share Link, once it is made or photos were added to it.
struct SharedLinkAddressSection: View {
    let address: URL
    let title: String
    let footer: String
    @Binding var copied: Bool

    var body: some View {
        Section {
            Text(address.absoluteString)
                .textSelection(.enabled)
                .font(.callout.monospaced())
            Button(tr("Copy Link",
                      comment: "A button or menu item that copies a shared link's address."), systemImage: "doc.on.doc") {
                SharedLinkAddresses.copy(address)
                copied.toggle()
            }
            ShareLink(item: address) {
                Label(tr("Share Link",
                         comment: "A button or menu item that opens the system's share sheet for a shared link's address."), systemImage: "square.and.arrow.up")
            }
        } header: {
            Text(title)
        } footer: {
            Text(footer)
        }
    }
}
