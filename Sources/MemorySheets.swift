import SwiftUI
import Photos

// MARK: - Shared pieces (mockup building blocks)

/// The mockup's primary button: 56 pt, radius 18, bold, tangerine.
struct MemoryPrimaryButton: View {
    let title: String
    var systemImage: String? = nil
    var detail: String? = nil
    var enabled = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 2) {
                HStack(spacing: 8) {
                    if let systemImage { Image(systemName: systemImage) }
                    Text(title)
                }
                .font(.headline)
                if let detail { Text(detail).font(.caption.weight(.medium)) }
            }
            .frame(maxWidth: .infinity, minHeight: 56)
            .foregroundStyle(Brand.onPrimary)
            .background(Brand.primary, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .opacity(enabled ? 1 : 0.4)
        }
        .disabled(!enabled)
    }
}

/// A soft button (surface fill, ink text).
struct MemorySoftButton: View {
    let title: String
    var systemImage: String? = nil
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if let systemImage { Image(systemName: systemImage).foregroundStyle(Brand.primary) }
                Text(title)
            }
            .font(.headline)
            .frame(maxWidth: .infinity, minHeight: 56)
            .foregroundStyle(Brand.ink)
            .background(Brand.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
    }
}

/// The done mark: a large check in a green circle.
struct MemoryDoneMark: View {
    var soft = false

    var body: some View {
        Image(systemName: "checkmark")
            .font(.memory(40, .bold))
            .foregroundStyle(soft ? Brand.primary : Brand.safe)
            .frame(width: 92, height: 92)
            .background(soft ? Brand.surface : Brand.safeTile, in: Circle())
            .accessibilityHidden(true)
    }
}

/// An info card: icon tile, title, body.
struct MemoryInfoCard: View {
    let symbol: String
    let title: String
    let text: String
    var green = false
    /// With a detail, `text` is the short line and this sits behind its (i).
    var info: String? = nil

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol)
                .foregroundStyle(green ? Brand.safe : Brand.primary)
                .frame(width: 38, height: 38)
                .background(green ? Brand.safeTile : Brand.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.callout.weight(.bold)).foregroundStyle(Brand.ink)
                if let info {
                    ShortLine(text: text, info: info)
                } else {
                    Text(text).font(.footnote).foregroundStyle(Brand.muted).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .accessibilityElement(children: info == nil ? .combine : .contain)
    }
}

/// A short message near the bottom (mockup toast), gone after 2.6 s.
struct MemoryToast: ViewModifier {
    @Binding var text: String?
    /// With sample data (UI tests) it stays longer: a slow simulator can take over 2 s just to settle
    /// after the tap, and the toast was gone before the test looked (testAddChildAsksNameThenHowToFindPhotos).
    static var seconds: Double { LaunchFlags.has("--demo") ? 8 : 2.6 }

    func body(content: Content) -> some View {
        content.overlay(alignment: .bottom) {
            if let text {
                Text(text)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(Brand.onNavy)
                    .padding(.horizontal, 16).padding(.vertical, 12)
                    .background(Brand.navy.opacity(0.94), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .padding(.horizontal, 24)
                    .padding(.bottom, 104)
                    .transition(.opacity)
                    .task {
                        try? await Task.sleep(for: .seconds(MemoryToast.seconds))
                        withAnimation { self.text = nil }
                    }
                    .accessibilityAddTraits(.isStaticText)
            }
        }
    }
}

extension View {
    func memoryToast(_ text: Binding<String?>) -> some View { modifier(MemoryToast(text: text)) }
}

/// An option row with an icon tile, title, subtitle and a radio circle.
struct MemoryOption: View {
    let symbol: String
    let title: String
    let subtitle: String
    var tag: String? = nil
    var tagGreen = true
    let selected: Bool
    var dimmed = false

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .foregroundStyle(Brand.primary)
                .frame(width: 34, height: 34)
                .background(Brand.surface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .opacity(dimmed ? 0.5 : 1)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(title).font(.callout.weight(.semibold)).foregroundStyle(Brand.ink).opacity(dimmed ? 0.5 : 1)
                    if let tag {
                        Text(tag).font(.caption2.weight(.semibold))
                            .padding(.horizontal, 7).padding(.vertical, 2)
                            .foregroundStyle(tagGreen ? Brand.safe : Brand.muted)
                            .background(tagGreen ? Brand.safeTile : Brand.track, in: Capsule())
                    }
                }
                Text(subtitle).font(.footnote).foregroundStyle(Brand.muted).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            if !dimmed {
                ZStack {
                    Circle().strokeBorder(selected ? Brand.primary : Brand.track, lineWidth: 2)
                    if selected {
                        Circle().fill(Brand.primary)
                        Image(systemName: "checkmark").font(.caption.weight(.bold)).foregroundStyle(Brand.onPrimary)
                    }
                }
                .frame(width: 24, height: 24)
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 13)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }
}

/// The step dots in the Set up a child header.
struct MemoryStepDots: View {
    let current: Int
    let count: Int

    var body: some View {
        HStack(spacing: 6) {
            ForEach(0..<count, id: \.self) { index in
                Capsule().fill(index == current ? Brand.primary : Brand.track)
                    .frame(width: index == current ? 20 : 7, height: 7)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Step \(current + 1) of \(count)")
    }
}

// MARK: - Set up a child (mockup screen 2)

/// Name and birth date, then how to find the photos: an album (recommended) or picked by hand.
/// "Find them for me" is shown as coming later (no face matching in 2.0).
struct MemoryChildSetup: View {
    enum Step { case who, how, album, pick, making, done }
    enum Method { case album, pick }

    let snapshot: ScanSnapshot?
    let demo: Bool
    @Environment(\.dismiss) private var dismiss
    @State private var step = Step.who
    @State private var name = ""
    @State private var birth = Calendar.current.date(byAdding: .year, value: -2, to: .now) ?? .now
    @State private var method = Method.album
    @State private var albumID: String?
    @State private var picked: [String] = []
    @State private var added = 0
    @State private var toast: String?

    private var shownName: String { name.trimmingCharacters(in: .whitespaces) }
    private var possessive: String { shownName.isEmpty ? "your child's" : "\(shownName)'s" }

    private var albums: [(album: AlbumInfo, count: Int)] {
        let all = snapshot?.albums ?? []
        let assets = snapshot?.assets ?? []
        return all.map { album in (album, assets.filter { $0.albumIDs?.contains(album.id) == true }.count) }
            .filter { $0.count > 0 }
    }

    private var chosenAlbum: (album: AlbumInfo, count: Int)? {
        albums.first { $0.album.id == albumID } ?? albums.first
    }

    private var dot: Int {
        switch step {
        case .who: 0
        case .how, .album, .pick: 1
        case .making, .done: 2
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) { content }
                    .padding(20)
            }
            .safeAreaInset(edge: .bottom) { footer.padding(.horizontal, 20).padding(.top, 10).background(Brand.backdrop) }
            .background(Brand.backdrop.ignoresSafeArea())
            .toolbar {
                ToolbarItem(placement: .principal) { MemoryStepDots(current: dot, count: 3) }
                ToolbarItem(placement: .cancellationAction) {
                    Button { dismiss() } label: { Image(systemName: "xmark") }
                        .accessibilityLabel("Close")
                        .accessibilityIdentifier("child-setup-close")
                }
            }
            .navigationBarTitleDisplayMode(.inline)
        }
        .memoryToast($toast)
        .accessibilityIdentifier("child-add")
    }

    @ViewBuilder private var content: some View {
        switch step {
        case .who:
            title("Who is this page for?")
            lead("Add a child once and TidyAway gathers their photos into one page, with their age on every moment.")
            VStack(spacing: 0) {
                HStack {
                    Text("Name").fontWeight(.semibold)
                    TextField("First name", text: $name)
                        .multilineTextAlignment(.trailing)
                        .textContentType(.givenName)
                        .onChange(of: name) { _, value in if value.count > 20 { name = String(value.prefix(20)) } }
                        .accessibilityIdentifier("child-name")
                }
                .frame(minHeight: 54)
                Divider().overlay(Brand.hairline)
                DatePicker("Birth date", selection: $birth, in: ...Date.now, displayedComponents: .date)
                    .fontWeight(.semibold)
                    .frame(minHeight: 54)
            }
            .padding(.horizontal, 16)
            .background(Brand.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            if let age = ChildAge.long(born: birth, at: .now) {
                Text("\(shownName.isEmpty ? "Your child" : shownName) is \(age) old today.")
                    .font(.footnote).foregroundStyle(Brand.muted)
            }
            MemoryInfoCard(symbol: "lock", title: "Stays on this \(Device.name)",
                           text: "The name and birth date are kept on your phone only. They are never sent anywhere.", green: true)
        case .how:
            title("How should TidyAway find \(possessive) photos?")
            lead("You can change this later.")
            VStack(spacing: 0) {
                Button { method = .album } label: {
                    MemoryOption(symbol: "photo", title: "Use an album",
                                 subtitle: "Pick an album you already keep for \(shownName.isEmpty ? "your child" : shownName) in Photos.",
                                 tag: "Recommended", selected: method == .album)
                }
                .buttonStyle(.plain)
                Divider().overlay(Brand.hairline)
                Button { method = .pick } label: {
                    MemoryOption(symbol: "pencil", title: "I'll pick them",
                                 subtitle: "Choose photos yourself. You can add more any time.", selected: method == .pick)
                }
                .buttonStyle(.plain)
                Divider().overlay(Brand.hairline)
                Button { toast = "Coming in a later version, after a legal review." } label: {
                    MemoryOption(symbol: "sparkle", title: "Find them for me",
                                 subtitle: "Would match faces on this \(Device.name) only. It needs a legal review first, so it is not in this version.",
                                 tag: "Coming later", tagGreen: false, selected: false, dimmed: true)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("child-find-later")
            }
            .background(Brand.card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        case .album:
            title("Choose \(possessive) album")
            lead("Photos you add to this album later join \(shownName.isEmpty ? "the" : "\(shownName)'s") page too.")
            if albums.isEmpty {
                Text("No albums with photos yet. Make one in Photos, or go back and pick photos by hand.")
                    .font(.footnote).foregroundStyle(Brand.muted)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(albums.enumerated()), id: \.element.album.id) { index, entry in
                        if index > 0 { Divider().overlay(Brand.hairline) }
                        Button { albumID = entry.album.id } label: {
                            MemoryOption(symbol: "photo.on.rectangle", title: entry.album.title,
                                         subtitle: "\(entry.count.formatted()) \(entry.count == 1 ? "photo" : "photos")",
                                         selected: chosenAlbum?.album.id == entry.album.id)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .background(Brand.card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            }
            Text("Showing your albums in Photos. TidyAway only reads them; nothing in Photos changes.")
                .font(.footnote).foregroundStyle(Brand.muted)
        case .pick:
            title("Pick \(possessive) photos")
            lead("Tap every photo you want on \(shownName.isEmpty ? "the" : "\(shownName)'s") page.")
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 3), count: 3), spacing: 3) {
                ForEach(pickable, id: \.self) { id in
                    let on = picked.contains(id)
                    Button { toggle(id) } label: {
                        MemoryPhoto(photoID: id)
                            .aspectRatio(1, contentMode: .fill)
                            .clipShape(RoundedRectangle(cornerRadius: on ? 10 : 0))
                            .scaleEffect(on ? 0.9 : 1)
                            .overlay(alignment: .topTrailing) {
                                ZStack {
                                    Circle().fill(on ? Brand.primary : Brand.photoGlass.opacity(0.2))
                                    Circle().strokeBorder(Brand.onPhotoGlass, lineWidth: 2)
                                    if on { Image(systemName: "checkmark").font(.caption2.weight(.bold)).foregroundStyle(Brand.onPhotoGlass) }
                                }
                                .frame(width: 24, height: 24)
                                .padding(6)
                            }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(on ? "Photo, added" : "Photo")
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        case .making:
            VStack(spacing: 14) {
                ProgressView().controlSize(.large).padding(.top, 40)
                Text("Making \(shownName)'s page").font(.title2.weight(.bold)).foregroundStyle(Brand.ink)
                Text("On this \(Device.name) only. This takes a moment.").font(.subheadline).foregroundStyle(Brand.muted)
            }
            .frame(maxWidth: .infinity)
            .multilineTextAlignment(.center)
        case .done:
            VStack(spacing: 14) {
                MemoryDoneMark().padding(.top, 30)
                Text("\(added.formatted()) \(added == 1 ? "photo" : "photos") of \(shownName)")
                    .font(.title2.weight(.bold)).foregroundStyle(Brand.ink)
                if method == .album, let chosen = chosenAlbum {
                    Text("From the “\(chosen.album.title)” album.").font(.subheadline).foregroundStyle(Brand.muted)
                }
                Text("You can add or remove photos any time from \(shownName)'s page.")
                    .font(.footnote).foregroundStyle(Brand.muted)
            }
            .frame(maxWidth: .infinity)
            .multilineTextAlignment(.center)
        }
    }

    @ViewBuilder private var footer: some View {
        VStack(spacing: 4) {
            switch step {
            case .who:
                MemoryPrimaryButton(title: "Continue", enabled: !shownName.isEmpty) { step = .how }
                    .accessibilityIdentifier("child-continue")
            case .how:
                MemoryPrimaryButton(title: "Continue") { step = method == .album ? .album : .pick }
                    .accessibilityIdentifier("child-continue")
                back { step = .who }
            case .album:
                if let chosen = chosenAlbum {
                    MemoryPrimaryButton(title: "Use “\(chosen.album.title)” · \(chosen.count.formatted()) \(chosen.count == 1 ? "photo" : "photos")") {
                        save()
                    }
                    .accessibilityIdentifier("child-use-album")
                }
                back { step = .how }
            case .pick:
                MemoryPrimaryButton(title: picked.isEmpty ? "Tap photos to add them"
                                        : "Add \(picked.count) \(picked.count == 1 ? "photo" : "photos")",
                                    enabled: !picked.isEmpty) { save() }
                    .accessibilityIdentifier("child-add-photos")
                back { step = .how }
            case .making:
                EmptyView()
            case .done:
                MemoryPrimaryButton(title: "Open \(shownName)'s page") { dismiss() }
                    .accessibilityIdentifier("child-open-page")
            }
        }
        .padding(.bottom, 10)
    }

    private func title(_ text: String) -> some View {
        Text(text).font(.memory(28, .bold)).foregroundStyle(Brand.ink).accessibilityAddTraits(.isHeader)
    }

    private func lead(_ text: String) -> some View {
        Text(text).font(.callout).foregroundStyle(Brand.muted).fixedSize(horizontal: false, vertical: true)
    }

    private func back(_ action: @escaping () -> Void) -> some View {
        Button("Back", action: action)
            .font(.callout.weight(.semibold))
            .foregroundStyle(Brand.primary)
            .frame(maxWidth: .infinity, minHeight: 46)
    }

    /// Newest first, photos only.
    private var pickable: [String] {
        (snapshot?.assets ?? [])
            .filter { $0.issue == nil && $0.mediaType == PHAssetMediaType.image.rawValue }
            .sorted { ($0.createdAt ?? .distantPast, $0.id) > ($1.createdAt ?? .distantPast, $1.id) }
            .prefix(600)
            .map(\.id)
    }

    private func toggle(_ id: String) {
        if let index = picked.firstIndex(of: id) { picked.remove(at: index) } else { picked.append(id) }
    }

    private func save() {
        let child = MemoryChild(id: UUID().uuidString, name: shownName, birthDate: Calendar.current.startOfDay(for: birth),
                                source: method == .album ? .album : .picked,
                                albumID: method == .album ? chosenAlbum?.album.id : nil)
        let photos = picked
        let assets = snapshot?.assets ?? []
        let count = method == .album ? (chosenAlbum?.count ?? 0) : photos.count
        step = .making
        Task {
            if !demo {
                await Task.detached(priority: .userInitiated) {
                    guard let store = try? MemoryStore.openDefault() else { return }
                    try? store.save(child)
                    if !photos.isEmpty {
                        let records = assets.filter { photos.contains($0.id) }
                        _ = try? store.items(forPhotos: records.map { (photoID: $0.id, taken: $0.createdAt, media: $0.mediaType) })
                        try? store.set(photoIDs: photos, childID: child.id, to: .confirmed)
                    }
                }.value
            }
            added = count
            step = .done
        }
    }
}

// MARK: - Suggestion review (mockup screen 4, used for events here)

/// One suggestion at a time with a plain reason and three answers: Confirm, Rename, Not this one.
struct MemorySuggestionReview: View {
    enum Phase { case asking, renaming, kept, skipped }

    let suggestions: [MemoryEventSuggestion]
    let demo: Bool
    @Environment(\.dismiss) private var dismiss
    @State private var index = 0
    @State private var phase = Phase.asking
    @State private var newName = ""
    @State private var keptName = ""

    private var current: MemoryEventSuggestion? { suggestions.indices.contains(index) ? suggestions[index] : nil }

    var body: some View {
        NavigationStack {
            ScrollView {
                if let current {
                    VStack(alignment: .leading, spacing: 14) {
                        switch phase {
                        case .asking, .renaming:
                            MemoryPhoto(photoID: current.photoIDs.first)
                                .frame(height: 330)
                                .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
                            if phase == .asking { asking(current) } else { renaming(current) }
                        case .kept:
                            done(title: "Kept as an event", lines: [keptName, MemoryEvents.dates(current.starts, current.ends, calendar: .current)])
                        case .skipped:
                            done(title: "Okay, not this one", lines: ["TidyAway won't suggest it again. The photos stay right where they are."], soft: true)
                        }
                    }
                    .padding(20)
                }
            }
            .safeAreaInset(edge: .bottom) { footer.padding(.horizontal, 20).padding(.top, 10).background(Brand.backdrop) }
            .background(Brand.backdrop.ignoresSafeArea())
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Label("Suggestion \(min(index + 1, suggestions.count)) of \(suggestions.count)", systemImage: "sparkle")
                        .labelStyle(.titleAndIcon)
                        .font(.caption.weight(.bold)).foregroundStyle(Brand.primary)
                }
                ToolbarItem(placement: .cancellationAction) {
                    Button { dismiss() } label: { Image(systemName: "xmark") }.accessibilityLabel("Close")
                }
            }
            .navigationBarTitleDisplayMode(.inline)
        }
        .accessibilityIdentifier("memory-suggestions")
    }

    @ViewBuilder private func asking(_ suggestion: MemoryEventSuggestion) -> some View {
        Text("Looks like \(suggestion.title)").font(.memory(28, .bold)).foregroundStyle(Brand.ink)
        Text("\(MemoryEvents.dates(suggestion.starts, suggestion.ends, calendar: .current)) · \(suggestion.photoIDs.count) items")
            .font(.callout).foregroundStyle(Brand.muted)
        Text("Keep as an event?").font(.headline).foregroundStyle(Brand.ink)
        Label("Why this one: \(suggestion.reason.prefix(1).lowercased() + suggestion.reason.dropFirst()).", systemImage: "info.circle")
            .font(.footnote).foregroundStyle(Brand.muted)
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Brand.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    @ViewBuilder private func renaming(_ suggestion: MemoryEventSuggestion) -> some View {
        Text("What would you call it?").font(.memory(28, .bold)).foregroundStyle(Brand.ink)
        TextField(suggestion.title, text: $newName)
            .font(.title3.weight(.semibold))
            .padding(14)
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Brand.primary, lineWidth: 1.5))
            .onChange(of: newName) { _, value in if value.count > 40 { newName = String(value.prefix(40)) } }
            .accessibilityIdentifier("suggestion-name")
    }

    @ViewBuilder private func done(title: String, lines: [String], soft: Bool = false) -> some View {
        VStack(spacing: 12) {
            MemoryDoneMark(soft: soft).padding(.top, 30)
            Text(title).font(.title2.weight(.bold)).foregroundStyle(Brand.ink)
            ForEach(lines, id: \.self) { Text($0).font(.callout).foregroundStyle(Brand.muted) }
        }
        .frame(maxWidth: .infinity)
        .multilineTextAlignment(.center)
    }

    @ViewBuilder private var footer: some View {
        VStack(spacing: 8) {
            switch phase {
            case .asking:
                MemoryPrimaryButton(title: "Confirm", systemImage: "checkmark") { keep(name: nil) }
                    .accessibilityIdentifier("suggestion-confirm")
                HStack(spacing: 8) {
                    MemorySoftButton(title: "Rename", systemImage: "pencil") {
                        newName = current?.title ?? ""
                        phase = .renaming
                    }
                    MemorySoftButton(title: "Not this one") { skip() }
                        .accessibilityIdentifier("suggestion-skip")
                }
            case .renaming:
                MemoryPrimaryButton(title: "Keep with this name") {
                    let trimmed = newName.trimmingCharacters(in: .whitespaces)
                    keep(name: trimmed.isEmpty ? nil : trimmed)
                }
                Button("Back") { phase = .asking }
                    .font(.callout.weight(.semibold)).foregroundStyle(Brand.primary).frame(maxWidth: .infinity, minHeight: 46)
            case .kept, .skipped:
                MemoryPrimaryButton(title: index + 1 < suggestions.count ? "Next suggestion" : "Done") { next() }
                    .accessibilityIdentifier("suggestion-next")
            }
        }
        .padding(.bottom, 10)
    }

    private func keep(name: String?) {
        guard let current else { return }
        keptName = name ?? current.title
        if !demo {
            Task.detached(priority: .userInitiated) {
                guard let store = try? MemoryStore.openDefault() else { return }
                let items = (try? store.items(forPhotos: current.photoIDs.map { (photoID: $0, taken: nil as Date?, media: PHAssetMediaType.image.rawValue) })) ?? [:]
                try? store.keep(current, title: name, itemIDs: current.photoIDs.compactMap { items[$0]?.id })
            }
        }
        phase = .kept
    }

    private func skip() {
        guard let current else { return }
        if !demo {
            Task.detached(priority: .userInitiated) { try? MemoryStore.openDefault().markSeen(current.id, outcome: "skipped") }
        }
        phase = .skipped
    }

    private func next() {
        if index + 1 < suggestions.count {
            index += 1
            phase = .asking
        } else {
            dismiss()
        }
    }
}
