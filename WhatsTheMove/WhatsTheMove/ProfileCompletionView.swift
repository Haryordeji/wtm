//
//  ProfileCompletionView.swift
//  WhatsTheMove
//
//  Phase 3 onboarding: collects the demographics, 10 preference answers, and
//  (optionally) up to 5 favorite bars that the recommendation engine needs
//  before it can score venues for the user.
//
//  Presented as a full-screen cover from either MainTabView (first launch
//  after registration) or ProfileView (manual re-entry). The flow is a
//  self-contained 4-step state machine — no NavigationStack so that Back /
//  Next stays purely local.
//

import SwiftUI

struct ProfileCompletionView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AuthenticationManager.self) private var authManager

    // MARK: - Flow state

    enum Step: Int, CaseIterable {
        case demographics
        case preferencesA   // q1 – q5
        case preferencesB   // q6 – q10
        case favorites
    }

    @State private var step: Step = .demographics

    // Step 1 — demographics (closed-set dropdowns)
    @State private var industryId: String? = nil
    @State private var neighborhoodId: String? = nil

    // Steps 2 & 3 — answers keyed by question id (q1..q10)
    @State private var answers: [String: String] = [:]

    // Step 4 — up to 5 favorite bars, order = rank
    @State private var favoriteBars: [APIVenue] = []
    @State private var searchQuery: String = ""
    @State private var searchResults: [APIVenue] = []
    @State private var searchTask: Task<Void, Never>? = nil

    @State private var isSubmitting: Bool = false
    @State private var errorMessage: String? = nil

    private var questionsA: [PreferenceQuestion] { Array(PreferenceCatalog.questions.prefix(5)) }
    private var questionsB: [PreferenceQuestion] { Array(PreferenceCatalog.questions.suffix(5)) }

    // MARK: - Body

    var body: some View {
        ZStack {
            Color.tmBackground.ignoresSafeArea()

            VStack(spacing: 0) {
                header
                progressBar
                    .padding(.horizontal)
                    .padding(.top, 8)
                    .padding(.bottom, 12)

                content

                if let msg = errorMessage {
                    Text(msg)
                        .font(.footnote)
                        .foregroundColor(.white)
                        .multilineTextAlignment(.center)
                        .padding(10)
                        .frame(maxWidth: .infinity)
                        .background(Color.red.opacity(0.85))
                        .cornerRadius(8)
                        .padding(.horizontal)
                }

                footer
            }
        }
    }

    // MARK: - Header

    private var header: some View {
        HStack {
            Text(stepTitle)
                .font(.title2)
                .fontWeight(.bold)
            Spacer()
        }
        .padding(.horizontal)
        .padding(.top, 20)
    }

    private var stepTitle: String {
        switch step {
        case .demographics: return "A bit more about you"
        case .preferencesA: return "Your bar preferences"
        case .preferencesB: return "Your bar preferences"
        case .favorites:    return "Your favorite bars"
        }
    }

    private var progressBar: some View {
        HStack(spacing: 6) {
            ForEach(Step.allCases, id: \.rawValue) { s in
                Capsule()
                    .fill(s.rawValue <= step.rawValue ? Color.tmOrange : Color.tmOrange.opacity(0.2))
                    .frame(height: 6)
            }
        }
    }

    // MARK: - Step content

    @ViewBuilder
    private var content: some View {
        switch step {
        case .demographics: demographicsStep
        case .preferencesA: preferenceStep(questions: questionsA, subtitle: "Part 1 of 2 — pick one per question")
        case .preferencesB: preferenceStep(questions: questionsB, subtitle: "Part 2 of 2 — pick one per question")
        case .favorites:    favoritesStep
        }
    }

    // Step 1 — demographics

    private var demographicsStep: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text("Helps us match you with the right crowd. Both are optional — skip anything you'd rather not share.")
                    .font(.subheadline)
                    .foregroundColor(.gray)

                dropdownField(
                    title: "Industry",
                    options: DemographicsCatalog.industries,
                    selection: $industryId,
                    placeholder: "Select your industry"
                )
                dropdownField(
                    title: "Neighborhood",
                    options: DemographicsCatalog.nycNeighborhoods,
                    selection: $neighborhoodId,
                    placeholder: "Select your neighborhood"
                )
            }
            .padding(.horizontal, 24)
            .padding(.top, 8)
            .padding(.bottom, 24)
        }
    }

    private func dropdownField(
        title: String,
        options: [DemographicOption],
        selection: Binding<String?>,
        placeholder: String
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.subheadline)
                .fontWeight(.medium)

            Menu {
                Button("None") { selection.wrappedValue = nil }
                ForEach(options) { option in
                    Button(option.label) { selection.wrappedValue = option.id }
                }
            } label: {
                HStack {
                    Text(selectedLabel(for: selection.wrappedValue, in: options) ?? placeholder)
                        .foregroundColor(selection.wrappedValue == nil ? .gray : .primary)
                    Spacer()
                    Image(systemName: "chevron.down")
                        .font(.caption)
                        .foregroundColor(.gray)
                }
                .padding()
                .background(Color.white)
                .cornerRadius(10)
                .overlay(
                    RoundedRectangle(cornerRadius: 10)
                        .stroke(Color.gray.opacity(0.2), lineWidth: 1)
                )
            }
        }
    }

    private func selectedLabel(for id: String?, in options: [DemographicOption]) -> String? {
        guard let id else { return nil }
        return options.first(where: { $0.id == id })?.label
    }

    // Steps 2 & 3 — preferences

    private func preferenceStep(questions: [PreferenceQuestion], subtitle: String) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                Text(subtitle)
                    .font(.subheadline)
                    .foregroundColor(.gray)

                ForEach(questions) { q in
                    VStack(alignment: .leading, spacing: 12) {
                        Text(q.prompt)
                            .font(.headline)

                        FlowChips(
                            options: q.options,
                            selectedId: answers[q.id]
                        ) { option in
                            answers[q.id] = option.id
                        }
                    }
                }
            }
            .padding(.horizontal, 24)
            .padding(.top, 8)
            .padding(.bottom, 24)
        }
    }

    // Step 4 — favorites

    private var favoritesStep: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Pick up to 5 and drag to rank. Skip if you're still exploring.")
                .font(.subheadline)
                .foregroundColor(.gray)
                .padding(.horizontal, 24)
                .padding(.top, 8)

            // Search field
            HStack {
                Image(systemName: "magnifyingglass")
                    .foregroundColor(.gray)
                TextField("Search for a bar", text: $searchQuery)
                    .textInputAutocapitalization(.words)
                    .autocorrectionDisabled()
                    .onChange(of: searchQuery) { _, newValue in
                        scheduleSearch(newValue)
                    }
                if !searchQuery.isEmpty {
                    Button {
                        searchQuery = ""
                        searchResults = []
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundColor(.gray)
                    }
                }
            }
            .padding()
            .background(Color.white)
            .cornerRadius(10)
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .stroke(Color.gray.opacity(0.2), lineWidth: 1)
            )
            .padding(.horizontal, 24)

            // Selected favorites — drag-to-reorder
            if !favoriteBars.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Your picks (\(favoriteBars.count)/5)")
                        .font(.caption)
                        .fontWeight(.semibold)
                        .foregroundColor(.gray)
                        .padding(.horizontal, 24)

                    List {
                        ForEach(Array(favoriteBars.enumerated()), id: \.element.id) { index, venue in
                            HStack(spacing: 12) {
                                Text("\(index + 1)")
                                    .font(.headline)
                                    .foregroundColor(.tmOrange)
                                    .frame(width: 24)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(venue.name).font(.subheadline).fontWeight(.medium)
                                    if let nb = venue.neighborhood {
                                        Text(nb).font(.caption).foregroundColor(.gray)
                                    }
                                }
                                Spacer()
                                Button {
                                    favoriteBars.removeAll { $0.id == venue.id }
                                } label: {
                                    Image(systemName: "minus.circle.fill")
                                        .foregroundColor(.red.opacity(0.7))
                                }
                                .buttonStyle(.borderless)
                            }
                            .listRowBackground(Color.white)
                        }
                        .onMove { indices, newOffset in
                            favoriteBars.move(fromOffsets: indices, toOffset: newOffset)
                        }
                    }
                    .listStyle(.plain)
                    .scrollContentBackground(.hidden)
                    .environment(\.editMode, .constant(.active))
                    .frame(maxHeight: 240)
                }
            }

            // Search results
            if !searchResults.isEmpty {
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(searchResults) { venue in
                            Button {
                                addFavorite(venue)
                            } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(venue.name)
                                            .font(.subheadline)
                                            .fontWeight(.medium)
                                            .foregroundColor(.primary)
                                        Text(venue.neighborhood ?? venue.address)
                                            .font(.caption)
                                            .foregroundColor(.gray)
                                            .lineLimit(1)
                                    }
                                    Spacer()
                                    if favoriteBars.contains(where: { $0.id == venue.id }) {
                                        Image(systemName: "checkmark.circle.fill")
                                            .foregroundColor(.tmOrange)
                                    } else if favoriteBars.count >= 5 {
                                        Image(systemName: "lock.fill")
                                            .foregroundColor(.gray.opacity(0.5))
                                    } else {
                                        Image(systemName: "plus.circle")
                                            .foregroundColor(.tmOrange)
                                    }
                                }
                                .padding()
                            }
                            .disabled(favoriteBars.count >= 5 && !favoriteBars.contains(where: { $0.id == venue.id }))
                            Divider().padding(.leading)
                        }
                    }
                    .background(Color.white)
                    .cornerRadius(12)
                    .padding(.horizontal, 24)
                }
            } else {
                Spacer()
            }
        }
        .padding(.bottom, 8)
    }

    // MARK: - Footer

    private var footer: some View {
        HStack(spacing: 12) {
            if step != .demographics {
                Button {
                    goBack()
                } label: {
                    Text("Back")
                        .font(.headline)
                        .foregroundColor(.tmOrange)
                        .frame(maxWidth: .infinity)
                        .padding()
                        .background(Color.tmOrange.opacity(0.1))
                        .cornerRadius(12)
                }
                .disabled(isSubmitting)
            }

            Button {
                goNext()
            } label: {
                Group {
                    if isSubmitting {
                        ProgressView()
                            .progressViewStyle(CircularProgressViewStyle(tint: .white))
                    } else {
                        Text(primaryLabel)
                            .font(.headline)
                            .foregroundColor(.white)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding()
                .background(canAdvance ? Color.tmOrange : Color.gray.opacity(0.4))
                .cornerRadius(12)
            }
            .disabled(!canAdvance || isSubmitting)
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 16)
    }

    private var primaryLabel: String {
        switch step {
        case .demographics: return canSkipDemographics ? "Skip" : "Next"
        case .preferencesA: return "Next"
        case .preferencesB: return "Next"
        case .favorites:    return favoriteBars.isEmpty ? "Skip & Finish" : "Done"
        }
    }

    private var canSkipDemographics: Bool {
        industryId == nil && neighborhoodId == nil
    }

    private var canAdvance: Bool {
        switch step {
        case .demographics:
            return true
        case .preferencesA:
            return questionsA.allSatisfy { answers[$0.id] != nil }
        case .preferencesB:
            return questionsB.allSatisfy { answers[$0.id] != nil }
        case .favorites:
            return true
        }
    }

    // MARK: - Navigation

    private func goBack() {
        errorMessage = nil
        guard let previous = Step(rawValue: step.rawValue - 1) else { return }
        withAnimation { step = previous }
    }

    private func goNext() {
        errorMessage = nil
        if let next = Step(rawValue: step.rawValue + 1) {
            withAnimation { step = next }
        } else {
            submit()
        }
    }

    // MARK: - Search (debounced)

    private func scheduleSearch(_ query: String) {
        searchTask?.cancel()

        let trimmed = query.trimmingCharacters(in: .whitespaces)
        if trimmed.count < 2 {
            searchResults = []
            return
        }

        searchTask = Task {
            try? await Task.sleep(nanoseconds: 300_000_000)
            if Task.isCancelled { return }
            do {
                let results = try await APIClient.shared.searchVenues(query: trimmed)
                if Task.isCancelled { return }
                await MainActor.run { self.searchResults = results }
            } catch {
                // Silent — search failure shouldn't block the flow.
                print("Venue search failed: \(error)")
            }
        }
    }

    private func addFavorite(_ venue: APIVenue) {
        guard favoriteBars.count < 5 else { return }
        guard !favoriteBars.contains(where: { $0.id == venue.id }) else { return }
        favoriteBars.append(venue)
    }

    // MARK: - Submit

    private func submit() {
        isSubmitting = true
        errorMessage = nil

        Task {
            do {
                // 1. Demographics — only send fields the user actually picked.
                if industryId != nil || neighborhoodId != nil {
                    _ = try await APIClient.shared.updateProfile(
                        industry: industryId,
                        neighborhood: neighborhoodId
                    )
                }

                // 2. Preferences — all 10 are required here because the validator
                //    rejects partial payloads.
                _ = try await APIClient.shared.updatePreferences(responses: answers)

                // 3. Favorites — replace-all. Skipping means an empty array, which
                //    clears any prior picks cleanly.
                let inputs = favoriteBars.enumerated().map { idx, venue in
                    FavoriteBarInput(venueId: venue.id, rank: idx + 1)
                }
                _ = try await APIClient.shared.updateFavoriteBars(inputs)

                await authManager.fetchCurrentUser()
                await MainActor.run {
                    authManager.markPreferencesCompleted()
                    isSubmitting = false
                    dismiss()
                }
            } catch {
                await MainActor.run {
                    errorMessage = error.localizedDescription
                    isSubmitting = false
                }
            }
        }
    }
}

// MARK: - FlowChips
// Wraps preference options into rows that flow to the next line when they run
// out of horizontal space. SwiftUI doesn't ship a flow layout pre-iOS 16, but
// since this target is iOS 17+ we can use `Layout` directly.

private struct FlowChips: View {
    let options: [PreferenceOption]
    let selectedId: String?
    let onSelect: (PreferenceOption) -> Void

    var body: some View {
        FlowLayout(spacing: 8) {
            ForEach(options) { option in
                Button {
                    onSelect(option)
                } label: {
                    Text(option.label)
                        .font(.subheadline)
                        .fontWeight(.medium)
                        .foregroundColor(selectedId == option.id ? .white : .tmOrange)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .background(
                            Capsule().fill(
                                selectedId == option.id ? Color.tmOrange : Color.tmOrange.opacity(0.1)
                            )
                        )
                }
                .buttonStyle(.plain)
            }
        }
    }
}

private struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var rowWidth: CGFloat = 0
        var rowHeight: CGFloat = 0
        var totalHeight: CGFloat = 0
        var totalWidth: CGFloat = 0

        for sub in subviews {
            let size = sub.sizeThatFits(.unspecified)
            if rowWidth + size.width > maxWidth && rowWidth > 0 {
                totalHeight += rowHeight + spacing
                totalWidth = max(totalWidth, rowWidth - spacing)
                rowWidth = 0
                rowHeight = 0
            }
            rowWidth += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
        totalHeight += rowHeight
        totalWidth = max(totalWidth, rowWidth - spacing)
        return CGSize(width: totalWidth, height: totalHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var rowHeight: CGFloat = 0

        for sub in subviews {
            let size = sub.sizeThatFits(.unspecified)
            if x + size.width > bounds.maxX && x > bounds.minX {
                x = bounds.minX
                y += rowHeight + spacing
                rowHeight = 0
            }
            sub.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}

#Preview {
    ProfileCompletionView()
        .environment(AuthenticationManager.shared)
}
