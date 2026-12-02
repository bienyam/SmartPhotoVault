import SwiftUI

/// What Memories keeps, and how to erase it (spec M15, 8.2). 2.0 has no face matching, so there is no
/// face data to erase; "Find them for me" shows as coming later.
struct MemoryPrivacyView: View {
    @EnvironmentObject private var pro: ProStore
    @State private var children: [MemoryChild] = []
    @State private var editing: MemoryChild?
    @State private var confirmErase = false
    @State private var erased = false

    var body: some View {
        List {
            Section {
                if children.isEmpty {
                    Text("No children set up yet.").foregroundStyle(Brand.muted)
                }
                ForEach(children, id: \.id) { child in
                    Button { editing = child } label: {
                        HStack {
                            Text(child.name).foregroundStyle(Brand.ink)
                            Spacer()
                            Text(child.source == .album ? "From an album" : "Picked by hand").foregroundStyle(Brand.muted)
                        }
                    }
                }
            } header: {
                Text("Your children")
            } footer: {
                Text("Change a name or birth date, or remove a page. No photo is ever deleted from here.")
            }

            Section("What Memories keeps") {
                Text(MemoryPrivacyText.keeps)
                Text(MemoryPrivacyText.noFaces)
                Text(MemoryPrivacyText.folders)
            }

            Section {
                HStack {
                    Label("Find them for me", systemImage: "sparkle").foregroundStyle(Brand.ink.opacity(0.5))
                    Spacer()
                    Text("Coming later").font(.caption.weight(.semibold))
                        .padding(.horizontal, 7).padding(.vertical, 2)
                        .foregroundStyle(Brand.muted)
                        .background(Brand.track, in: Capsule())
                }
            } footer: {
                Text("Would match faces on this \(Device.name) only. It needs a legal review first, so it is not in this version.")
            }

            Section {
                Button { confirmErase = true } label: {
                    Label("Erase all Memories data", systemImage: "trash").foregroundStyle(Brand.primary)
                }
                .accessibilityIdentifier("memory-erase")
            } footer: {
                Text(erased ? "Memories data was erased from this \(Device.name)." : MemoryPrivacyText.erase)
            }
        }
        .navigationTitle("Children & privacy")
        .navigationBarTitleDisplayMode(.inline)
        .task { load() }
        .sheet(item: $editing, onDismiss: load) { child in MemoryChildEdit(child: child) }
        .sheet(isPresented: $confirmErase) { MemoryEraseSheet(done: { erased = true; load() }) }
        .accessibilityIdentifier("memory-settings")
    }

    private func load() {
        let path = (try? MemoryStore.defaultDirectory())?.appendingPathComponent(MemoryStore.fileName).path
        guard let path, FileManager.default.fileExists(atPath: path) else {
            children = []
            return
        }
        children = (try? MemoryStore.openDefault().children()) ?? []
    }
}

extension MemoryChild: Identifiable {}

/// "Erase all Memories data", confirmed on a TidyAway sheet rather than a system alert (spec M15).
struct MemoryEraseSheet: View {
    let done: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 16) {
                Text("Erase all Memories data?").font(.system(size: 28, weight: .bold)).foregroundStyle(Brand.ink)
                Text("This removes your children's names and birth dates, kept events, milestones and protected best from this \(Device.name).")
                    .font(.callout).foregroundStyle(Brand.muted)
                MemoryInfoCard(symbol: "photo.on.rectangle", title: "Your photos stay",
                               text: "Nothing is deleted from Photos, and every copy you saved stays on your drive.", green: true)
                MemoryInfoCard(symbol: "checkmark.shield", title: "Protection ends",
                               text: "Photos you protected become ordinary photos again. Favorites are still never suggested for deleting.")
                Spacer()
                MemoryPrimaryButton(title: "Erase Memories data") {
                    try? MemoryStore.eraseDefault()
                    Protection.replace(with: [])
                    try? InventoryStore.openDefault().log("Memories data erased.")
                    done()
                    dismiss()
                }
                .accessibilityIdentifier("memory-erase-confirm")
                Button("Keep it") { dismiss() }
                    .font(.callout.weight(.semibold)).foregroundStyle(Brand.primary).frame(maxWidth: .infinity, minHeight: 46)
            }
            .padding(20)
            .background(Brand.backdrop.ignoresSafeArea())
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { dismiss() } label: { Image(systemName: "xmark") }.accessibilityLabel("Close")
                }
            }
        }
    }
}

/// The privacy wording for Memories, shared by the Privacy page and Children & privacy, so they never differ.
enum MemoryPrivacyText {
    static let keeps = "Memories keeps the names and birth dates you type, the events, milestones and best photos you keep, and which photos belong to each, in a file on this \(Device.name). It is part of your \(Device.name)'s backup, so a new \(Device.name) keeps your work. It is never sent to the developer."
    static let noFaces = "TidyAway does not recognize who is in a photo. A child's photos come from an album you choose or photos you pick. Suggestions for events, milestones and the best of each year are worked out on this \(Device.name), and no picture is kept for them."
    static let folders = "When you save memories, the folders on your own storage are named after your children, the years and the events you kept."
    static let erase = "Erase all Memories data in Memories › Children & privacy deletes that file. Your photos and saved copies are not touched."
}
