//
//  CloseFriendsView.swift
//  TheMove
//

import SwiftUI

struct CloseFriendsView: View {
    @Binding var users: [User]
    
    var closeFriends: [User] {
        users.filter { $0.isCloseFriend }
    }
    
    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // Map Placeholder
                ZStack {
                    Rectangle()
                        .fill(Color.gray.opacity(0.15))
                    
                    VStack(spacing: 12) {
                        Image(systemName: "map.fill")
                            .font(.system(size: 50))
                            .foregroundColor(.tmOrange.opacity(0.6))
                        
                        Text("Close Friends Map")
                            .font(.title3)
                            .fontWeight(.semibold)
                            .foregroundColor(.gray)
                        
                        Text("placeholder man")
                            .font(.subheadline)
                            .foregroundColor(.gray.opacity(0.8))
                        
                        // Friend location indicators (placeholder)
                        if !closeFriends.isEmpty {
                            HStack(spacing: 20) {
                                ForEach(closeFriends.prefix(3)) { friend in
                                    VStack(spacing: 4) {
                                        Circle()
                                            .fill(Color.tmOrange)
                                            .frame(width: 40, height: 40)
                                            .overlay(
                                                Text(String(friend.displayName.prefix(1)))
                                                    .font(.headline)
                                                    .foregroundColor(.white)
                                            )
                                        
                                        Text(friend.displayName.components(separatedBy: " ").first ?? "")
                                            .font(.caption)
                                            .foregroundColor(.gray)
                                    }
                                }
                            }
                            .padding(.top, 16)
                        }
                    }
                }
                .frame(maxHeight: .infinity)
                
                // Close Friends List
                VStack(alignment: .leading, spacing: 12) {
                    Text("Close Friends (\(closeFriends.count))")
                        .font(.headline)
                        .padding(.horizontal)
                        .padding(.top, 16)
                    
                    if closeFriends.isEmpty {
                        VStack(spacing: 8) {
                            Text("No close friends yet")
                                .font(.subheadline)
                                .foregroundColor(.gray)
                            Text("Request close friends from your profile")
                                .font(.caption)
                                .foregroundColor(.gray.opacity(0.8))
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 20)
                    } else {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 16) {
                                ForEach(closeFriends) { friend in
                                    CloseFriendBubble(user: friend)
                                }
                            }
                            .padding(.horizontal)
                        }
                    }
                }
                .frame(height: 140)
                .background(Color.white)
            }
            .navigationTitle("Close Friends")
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}

struct CloseFriendBubble: View {
    let user: User
    
    var body: some View {
        VStack(spacing: 6) {
            ZStack {
                Circle()
                    .fill(Color.tmOrange.opacity(0.2))
                    .frame(width: 60, height: 60)
                
                Circle()
                    .stroke(Color.tmOrange, lineWidth: 2)
                    .frame(width: 60, height: 60)
                
                Image(systemName: "person.fill")
                    .font(.title2)
                    .foregroundColor(.tmOrange)
            }
            
            Text(user.displayName.components(separatedBy: " ").first ?? "")
                .font(.caption)
                .fontWeight(.medium)
                .lineLimit(1)
        }
        .frame(width: 70)
    }
}

#Preview {
    struct PreviewWrapper: View {
        @State var users = SampleData.users
        var body: some View {
            CloseFriendsView(users: $users)
        }
    }
    return PreviewWrapper()
}
