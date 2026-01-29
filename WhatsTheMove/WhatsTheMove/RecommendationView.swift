//
//  RecommendationView.swift
//  TheMove
//

import SwiftUI

struct RecommendationView: View {
    let bars = SampleData.bars
    
    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // Map Placeholder
                ZStack {
                    Rectangle()
                        .fill(Color.gray.opacity(0.2))
                    
                    VStack(spacing: 8) {
                        Image(systemName: "map")
                            .font(.system(size: 40))
                            .foregroundColor(.gray)
                        Text("map here")
                            .font(.headline)
                            .foregroundColor(.gray)
                        Text("placeholder")
                            .font(.caption)
                            .foregroundColor(.gray.opacity(0.8))
                    }
                }
                .frame(height: 280)
                
                // Recommendations List
                VStack(alignment: .leading, spacing: 16) {
                    Text("Tonight's Picks")
                        .font(.title2)
                        .fontWeight(.bold)
                        .padding(.horizontal)
                        .padding(.top, 16)
                    
                    ScrollView {
                        VStack(spacing: 12) {
                            ForEach(bars) { bar in
                                BarCard(bar: bar)
                            }
                        }
                        .padding(.horizontal)
                    }
                }
                .background(Color.white)
            }
            .navigationTitle("For You")
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}

struct BarCard: View {
    let bar: Bar
    
    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text(bar.name)
                    .font(.headline)
                
                Text(bar.address)
                    .font(.subheadline)
                    .foregroundColor(.gray)
            }
            
            Spacer()
            
            Text("\(bar.matchPercentage)%")
                .font(.title2)
                .fontWeight(.bold)
                .foregroundColor(.tmOrange)
        }
        .padding()
        .background(Color.white)
        .cornerRadius(12)
        .shadow(color: .black.opacity(0.05), radius: 5, x: 0, y: 2)
    }
}

#Preview {
    RecommendationView()
}
