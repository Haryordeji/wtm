//
//  FavoritesPicker.swift
//  WhatsTheMove
//
//  "Places you love": the fastest way to make picks personal. Used as the last
//  onboarding step and later from Tonight when a list isn't personal yet.
//  Each place picked is saved as a "loved" rating.
//

import SwiftUI

struct FavoritesPicker: View {
    enum Purpose { case onboarding, later }

    @Environment(Session.self) private var session
    @Environment(LocationService.self) private var location

    let purpose: Purpose
    /// Called after saving (or cancelling) when shown later, not in onboarding.
    var onDone: () -> Void = {}

    @State private var query = ""
    @State private var suggestions: [Venue] = []
    @State private var results: [Venue] = []
    @State private var chosen: [Venue] = []
    @State private var isWorking = false
    @State private var loadingSuggestions = true
    @State private var errorMessage: String?
    @FocusState private var searchFocused: Bool

    private var shown: [Venue] { query.count >= 2 ? results : suggestions }

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: Space.s) {
                    Text("Places you love")
                        .font(.system(.largeTitle, design: .serif).weight(.bold))
                    Text("Pick a few, three or more if you can, and your picks get a lot better. Anywhere you'd happily go back to.")
                        .foregroundStyle(Color.wtmSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.bottom, Space.s)
                .listRowSeparator(.hidden)

                // In the page, under the title, rather than above it in the nav bar.
                HStack(spacing: Space.s) {
                    Image(systemName: "magnifyingglass").foregroundStyle(Color.wtmSecondary).accessibilityHidden(true)
                    TextField("Search bars, pubs and clubs", text: $query)
                        .focused($searchFocused)
                        .submitLabel(.search)
                        .autocorrectionDisabled()
                    if !query.isEmpty {
                        Button { query = "" } label: {
                            Image(systemName: "xmark.circle.fill").foregroundStyle(Color.wtmSecondary)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Clear search")
                    }
                }
                .padding(.horizontal, Space.m)
                .frame(minHeight: 44)
                .background(Color(.tertiarySystemFill), in: .rect(cornerRadius: Radius.control, style: .continuous))
                .listRowSeparator(.hidden)
            }

            if !chosen.isEmpty {
                Section("Your places") {
                    ForEach(chosen) { venue in row(venue) }
                }
            }

            Section(query.count >= 2 ? "Results" : (location.access == .allowed ? "Popular near you" : "Popular in the East Village")) {
                if loadingSuggestions && shown.isEmpty {
                    ProgressView().frame(maxWidth: .infinity)
                } else if shown.isEmpty {
                    Text(query.count >= 2 ? "No places match \"\(query)\"." : "No suggestions right now. Search instead.")
                        .foregroundStyle(Color.wtmSecondary)
                }
                ForEach(shown.filter { venue in !chosen.contains { $0.id == venue.id } }) { venue in row(venue) }
            }

            if let errorMessage {
                Section { Text(errorMessage).foregroundStyle(Color.wtmError) }
            }
        }
        .listStyle(.plain)
        .scrollDismissesKeyboard(.immediately)
        .task { await loadSuggestions() }
        .task(id: query) { await search() }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if purpose == .later {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", action: onDone)
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: Space.s) {
                ProgressButton(title: chosen.isEmpty ? "Pick a few places" : "Continue with \(chosen.count)", isWorking: isWorking, action: finish)
                    .disabled(chosen.isEmpty)
                // Skipping is allowed, but it's not the button we push.
                if purpose == .onboarding {
                    Button("Skip for now") { skip() }
                        .font(.headline)
                        .frame(minHeight: 44)
                        .disabled(isWorking)
                }
            }
            .padding(.horizontal, Space.xl)
            .padding(.vertical, Space.s)
            .background(.bar)
        }
    }

    private func row(_ venue: Venue) -> some View {
        let isChosen = chosen.contains { $0.id == venue.id }
        return Button {
            if isChosen { chosen.removeAll { $0.id == venue.id } } else { chosen.append(venue) }
        } label: {
            HStack(spacing: Space.m) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(venue.name).font(.venueName(.headline)).foregroundStyle(Color.primary)
                    Text(venue.kindAndPlace).font(.subheadline).foregroundStyle(Color.wtmSecondary)
                }
                Spacer()
                Image(systemName: isChosen ? "heart.fill" : "heart")
                    .font(.title3)
                    .foregroundStyle(isChosen ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
            }
            .frame(minHeight: 44)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
        .accessibilityHint(isChosen ? "Removes it from places you love" : "Adds it to places you love")
        .sensoryFeedback(.selection, trigger: isChosen)
    }

    private func loadSuggestions() async {
        defer { loadingSuggestions = false }
        var query: [String: String?] = ["mode": "explore", "limit": "30"]
        let here = await location.currentLocation()
        if here == nil { query["area"] = "east-village" }
        if let response: PicksResponse = try? await APIClient.shared.get("recommendations", query: query, near: here?.coordinate) {
            suggestions = response.items.map(\.venue)
        }
    }

    private func search() async {
        guard query.count >= 2 else { results = []; return }
        try? await Task.sleep(for: .milliseconds(250)) // debounce; cancelled by the next keystroke
        guard !Task.isCancelled else { return }
        let here = location.lastFix?.coordinate
        if let response: VenueSearchResponse = try? await APIClient.shared.get("venues/search", query: ["q": query], near: here) {
            results = response.venues.map(\.venue)
        }
    }

    private func finish() {
        isWorking = true
        errorMessage = nil
        let surface = purpose == .onboarding ? "onboarding" : "tonight"
        Task {
            defer { isWorking = false }
            do {
                try await withThrowingTaskGroup(of: Void.self) { group in
                    for venue in chosen {
                        group.addTask {
                            try await APIClient.shared.send("PUT", "venues/\(venue.id)/rating", body: ["value": "loved", "surface": surface])
                        }
                    }
                    try await group.waitForAll()
                }
                if purpose == .onboarding {
                    try await session.finishOnboarding()
                } else {
                    session.noteListChange()
                    onDone()
                }
            } catch {
                errorMessage = APIError.from(error).message
            }
        }
    }

    private func skip() {
        isWorking = true
        Task {
            defer { isWorking = false }
            do { try await session.finishOnboarding() } catch { errorMessage = APIError.from(error).message }
        }
    }
}
