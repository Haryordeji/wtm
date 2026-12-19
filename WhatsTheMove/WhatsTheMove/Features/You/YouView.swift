//
//  YouView.swift
//  WhatsTheMove
//
//  Your want-to-go and been lists, your taste, and settings.
//

import SwiftUI

struct YouView: View {
    @Environment(Session.self) private var session

    enum ListKind: String, CaseIterable, Identifiable {
        case saved = "Want to go"
        case been = "Been"
        var id: String { rawValue }
    }

    @State private var lists: MyLists?
    @State private var error: APIError?
    @State private var kind: ListKind = .saved
    @State private var showingSettings = false
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        NavigationStack {
            List {
                if let me = session.me {
                    Section {
                        // At accessibility sizes the avatar goes above the name, so
                        // the handle isn't broken mid-word.
                        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: Space.m)) : AnyLayout(HStackLayout(spacing: Space.l))
                        layout {
                            Avatar(name: me.firstName, size: 56)
                            VStack(alignment: .leading, spacing: Space.xs) {
                                Text("\(me.firstName) \(me.lastName)").font(.title3.weight(.semibold))
                                Text("@\(me.handle)").foregroundStyle(Color.wtmSecondary)
                            }
                        }
                        .padding(.vertical, Space.xs)
                        .accessibilityElement(children: .combine)
                        NavigationLink {
                            EditVibesView()
                        } label: {
                            VStack(alignment: .leading, spacing: Space.xs) {
                                Text("Your kind of night").font(.subheadline).foregroundStyle(Color.wtmSecondary)
                                Text(me.vibes.isEmpty ? "Not set" : me.vibes.map { session.meta?.vibeLabel($0) ?? $0 }.joined(separator: ", "))
                            }
                        }
                    }
                }

                Section {
                    if let lists {
                        listRows(lists)
                    } else if let error {
                        Label(error.message, systemImage: "exclamationmark.triangle").foregroundStyle(Color.wtmSecondary)
                        Button("Try again") { Task { await load() } }
                    } else {
                        ProgressView().frame(maxWidth: .infinity)
                    }
                } header: {
                    Picker("List", selection: $kind) {
                        ForEach(ListKind.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .textCase(nil)
                    .padding(.bottom, Space.s)
                    .listRowInsets(EdgeInsets())
                }
            }
            .navigationTitle("You")
            .navigationDestination(for: Venue.self) { venue in
                VenueDetailView(venueId: venue.id, surface: .lists, preview: venue)
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    NavigationLink {
                        SettingsView()
                    } label: {
                        Label("Settings", systemImage: "gearshape")
                    }
                }
            }
            .task(id: session.changeCounter) { await load() }
            .refreshable { await load() }
            .navigationDestination(isPresented: $showingSettings) { SettingsView() }
            #if DEBUG
            .onAppear { showingSettings = DebugLaunch.sheet == "settings" }
            #endif
        }
    }

    @ViewBuilder
    private func listRows(_ lists: MyLists) -> some View {
        switch kind {
        case .saved:
            if lists.saved.isEmpty {
                emptyRow("Nothing saved yet", "Tap the bookmark on any place to keep it here for another night.")
            }
            ForEach(lists.saved) { entry in
                NavigationLink(value: entry.venue) {
                    VenueListRow(venue: entry.venue, detail: entry.hours.text)
                }
            }
            .onDelete { offsets in unsave(offsets.map { lists.saved[$0] }) }
        case .been:
            if lists.been.isEmpty {
                emptyRow("No places yet", "After a night out, rate the place. Your picks get better each time.")
            }
            ForEach(lists.been) { entry in
                NavigationLink(value: entry.venue) {
                    VenueListRow(venue: entry.venue, detail: entry.rating.title, symbol: entry.rating.symbol)
                }
            }
        }
    }

    private func emptyRow(_ title: String, _ message: String) -> some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Text(title).font(.headline)
            Text(message).font(.subheadline).foregroundStyle(Color.wtmSecondary)
        }
        .padding(.vertical, Space.s)
    }

    private func load() async {
        do {
            lists = try await APIClient.shared.get("users/me/lists")
            error = nil
        } catch is CancellationError {
        } catch {
            self.error = APIError.from(error)
        }
        await session.refreshMe()
    }

    private func unsave(_ entries: [SavedEntry]) {
        lists?.saved.removeAll { entry in entries.contains { $0.id == entry.id } }
        Task {
            for entry in entries {
                try? await APIClient.shared.send("DELETE", "venues/\(entry.venue.id)/save", body: ["surface": "lists"])
            }
            await load()
        }
    }
}

struct VenueListRow: View {
    let venue: Venue
    var detail: String?
    var symbol: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(venue.name).font(.venueName(.headline))
            HStack(spacing: Space.xs) {
                if let symbol { Image(systemName: symbol).imageScale(.small).foregroundStyle(.tint) }
                Text([venue.kindAndPlace, detail].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
            }
            .font(.subheadline)
            .foregroundStyle(Color.wtmSecondary)
        }
        .padding(.vertical, 2)
    }
}

#Preview {
    YouView()
        .environment(Session())
        .environment(LocationService())
}
