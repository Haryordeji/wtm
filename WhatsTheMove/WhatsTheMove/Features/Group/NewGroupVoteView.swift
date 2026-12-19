//
//  NewGroupVoteView.swift
//  WhatsTheMove
//
//  Start a group vote: where to meet and which WTM friends are coming. WTM
//  proposes three options fair to everyone's taste; anyone else votes from the
//  link without the app (DECISIONS D-010, D-020).
//

import SwiftUI
import CoreLocation

struct NewGroupVoteView: View {
    @Environment(Session.self) private var session
    @Environment(LocationService.self) private var location
    @Environment(\.dismiss) private var dismiss

    var initialArea: String = ""

    @State private var title = ""
    /// "" = near me.
    @State private var areaSlug = ""
    @State private var friends: [FriendEntry] = []
    @State private var loadingFriends = true
    @State private var invited: Set<String> = []
    @State private var created: GroupPick?
    @State private var isWorking = false
    @State private var errorMessage: String?
    @State private var showingAreaPicker = false

    private var canUseLocation: Bool { location.access == .allowed }

    private var whereLabel: String {
        if areaSlug.isEmpty { return canUseLocation ? "Near me" : "Choose a neighborhood" }
        return session.meta?.area(areaSlug)?.name ?? "Choose a neighborhood"
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("\(Date.now.formatted(.dateTime.weekday(.wide))) drinks", text: $title)
                        .submitLabel(.done)
                        // Otherwise VoiceOver reads only the placeholder.
                        .accessibilityLabel("Vote name")
                } header: {
                    Text("Name it (optional)")
                }

                Section {
                    Button {
                        showingAreaPicker = true
                    } label: {
                        HStack {
                            Label(whereLabel, systemImage: areaSlug.isEmpty ? "location" : "mappin.and.ellipse")
                                .foregroundStyle(Color.primary)
                            Spacer()
                            Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(Color(.tertiaryLabel))
                        }
                    }
                    // The section's header already says "Meet around".
                    .accessibilityHint("Choose where to meet")
                } header: {
                    Text("Meet around")
                } footer: {
                    if areaSlug.isEmpty && canUseLocation {
                        Text("WTM uses your neighborhood. Nobody sees where you are.")
                    }
                }

                Section {
                    if loadingFriends {
                        ProgressView().frame(maxWidth: .infinity)
                    } else if friends.isEmpty {
                        Text("No friends on WTM yet. That's fine: share the link and everyone votes from it.")
                            .foregroundStyle(Color.wtmSecondary)
                    } else {
                        ForEach(friends) { friend in
                            Button {
                                if invited.contains(friend.user.id) { invited.remove(friend.user.id) } else { invited.insert(friend.user.id) }
                            } label: {
                                HStack(spacing: Space.m) {
                                    Avatar(name: friend.user.firstName, size: 32)
                                    Text(friend.user.fullName).foregroundStyle(Color.primary)
                                    Spacer()
                                    Image(systemName: invited.contains(friend.user.id) ? "checkmark.circle.fill" : "circle")
                                        .font(.title3)
                                        .foregroundStyle(invited.contains(friend.user.id) ? AnyShapeStyle(.tint) : AnyShapeStyle(.tertiary))
                                }
                                .contentShape(.rect)
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(invited.contains(friend.user.id) ? .isSelected : [])
                            .accessibilityHint(invited.contains(friend.user.id) ? "Takes them off the vote" : "Asks them to vote")
                        }
                    }
                } header: {
                    Text("Who's coming")
                } footer: {
                    Text("Their taste shapes the options. Anyone with the link can vote too, no app needed.")
                }

                if let errorMessage {
                    Section {
                        Label(errorMessage, systemImage: "exclamationmark.circle")
                            .foregroundStyle(Color.wtmError)
                    }
                }
            }
            .navigationTitle("Group vote")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
            .safeAreaInset(edge: .bottom) {
                ProgressButton(title: "Get 3 options", isWorking: isWorking, action: create)
                    .padding(.horizontal, Space.l)
                    .padding(.vertical, Space.s)
                    .background(.bar)
            }
            .sheet(isPresented: $showingAreaPicker) {
                AreaPicker(selection: $areaSlug, allowsNearMe: true)
            }
            .navigationDestination(item: $created) { pick in
                GroupVoteView(pickId: pick.id, initial: pick, onDone: { dismiss() })
            }
            .task { await loadFriends() }
            .onAppear {
                if areaSlug.isEmpty { areaSlug = initialArea }
            }
        }
    }

    private func loadFriends() async {
        defer { loadingFriends = false }
        if let response: FriendsResponse = try? await APIClient.shared.get("friends") {
            friends = response.friends.sorted { $0.user.firstName < $1.user.firstName }
        }
    }

    private func create() {
        errorMessage = nil
        isWorking = true
        Task {
            defer { isWorking = false }
            var body: JSONBody = [
                "title": title.trimmingCharacters(in: .whitespaces).isEmpty ? nil : title.trimmingCharacters(in: .whitespaces),
                "memberIds": Array(invited),
            ]
            // "Near me" sends the location in the header only (D-012): the server
            // picks the nearest neighborhood and stores only that.
            var here: CLLocationCoordinate2D?
            if !areaSlug.isEmpty {
                body["area"] = areaSlug
            } else if let fix = await location.currentLocation() {
                here = fix.coordinate
            } else {
                errorMessage = "Choose a neighborhood to meet around."
                showingAreaPicker = true
                return
            }
            do {
                let response: GroupPickResponse = try await APIClient.shared.send("POST", "picks", body: body, near: here)
                created = response.pick
                session.noteChange()
            } catch {
                errorMessage = APIError.from(error).message
            }
        }
    }
}
