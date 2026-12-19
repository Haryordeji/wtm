//
//  AreaPicker.swift
//  WhatsTheMove
//
//  Choose where to look: near me, or any neighborhood. This is how WTM works
//  without location, when traveling, or when planning ahead for elsewhere.
//

import SwiftUI

struct AreaPicker: View {
    @Environment(Session.self) private var session
    @Environment(LocationService.self) private var location
    @Environment(\.dismiss) private var dismiss

    /// Slug of the chosen area; "" means near me.
    @Binding var selection: String
    var allowsNearMe = true
    @State private var query = ""

    private var boroughs: [(name: String, areas: [Area])] {
        let areas = (session.meta?.areas ?? []).filter {
            query.isEmpty || $0.name.localizedCaseInsensitiveContains(query) || $0.borough.localizedCaseInsensitiveContains(query)
        }
        let order = ["Manhattan", "Brooklyn", "Queens", "Bronx", "Staten Island"]
        return Dictionary(grouping: areas, by: \.borough)
            .map { (name: $0.key, areas: $0.value.sorted { $0.name < $1.name }) }
            .sorted { (order.firstIndex(of: $0.name) ?? 9) < (order.firstIndex(of: $1.name) ?? 9) }
    }

    var body: some View {
        NavigationStack {
            List {
                if allowsNearMe && query.isEmpty {
                    Section {
                        Button {
                            choose("")
                            if location.access == .notDetermined {
                                Task { await location.requestAccess() }
                            }
                        } label: {
                            HStack {
                                Label("Near me", systemImage: "location.fill")
                                Spacer()
                                if selection.isEmpty { Image(systemName: "checkmark").foregroundStyle(.tint) }
                            }
                        }
                        .disabled(location.access == .denied || location.access == .restricted)
                    } footer: {
                        if location.access == .denied || location.access == .restricted {
                            Text("Location is off for WTM. Turn it on in Settings to see places near you.")
                        }
                    }
                }
                ForEach(boroughs, id: \.name) { borough in
                    Section(borough.name) {
                        ForEach(borough.areas) { area in
                            Button {
                                choose(area.slug)
                            } label: {
                                HStack {
                                    Text(area.name).foregroundStyle(Color.primary)
                                    Spacer()
                                    if selection == area.slug { Image(systemName: "checkmark").foregroundStyle(.tint) }
                                }
                            }
                            .accessibilityAddTraits(selection == area.slug ? .isSelected : [])
                        }
                    }
                }
            }
            .searchable(text: $query, prompt: "Neighborhood")
            .navigationTitle("Where to?")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                if location.access == .denied {
                    ToolbarItem(placement: .bottomBar) {
                        Button("Open Settings") { location.openSettings() }
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private func choose(_ slug: String) {
        selection = slug
        dismiss()
    }
}
