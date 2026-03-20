//
//  QRCodeSheet.swift
//  WhatsTheMove
//

import SwiftUI
import CoreImage.CIFilterBuiltins

struct QRCodeSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AuthenticationManager.self) private var authManager

    enum Tab { case myCode, scan }
    @State private var selectedTab: Tab = .myCode
    @State private var isLoadingUser = false
    @State private var scanError: String?
    @State private var cameraPermissionDenied = false
    @State private var scannerID = UUID()

    @State private var pendingUser: User? = nil
    @State private var pendingFriendshipId: String? = nil
    @State private var pendingCloseFriendshipId: String? = nil

    // MARK: - QR Generation

    private var qrImage: UIImage {
        guard let id = authManager.currentUser?.id else { return UIImage() }
        let payload = "whatsthemove://add/\(id)"
        guard let filter = CIFilter(name: "CIQRCodeGenerator"),
              let data = payload.data(using: .utf8) else { return UIImage() }
        filter.setValue(data, forKey: "inputMessage")
        filter.setValue("M", forKey: "inputCorrectionLevel")
        guard let ci = filter.outputImage else { return UIImage() }
        let scaled = ci.transformed(by: CGAffineTransform(scaleX: 10, y: 10))
        guard let colorFilter = CIFilter(name: "CIFalseColor") else { return UIImage() }
        colorFilter.setValue(scaled, forKey: "inputImage")
        colorFilter.setValue(CIColor(red: 0.95, green: 0.6, blue: 0.25), forKey: "inputColor0") // dark → tmOrange
        colorFilter.setValue(CIColor(red: 1.0, green: 1.0, blue: 1.0), forKey: "inputColor1")  // light → white
        guard let coloredCI = colorFilter.outputImage,
              let cgImage = CIContext().createCGImage(coloredCI, from: coloredCI.extent) else { return UIImage() }
        return UIImage(cgImage: cgImage)
    }

    // MARK: - URL Parsing

    private func extractBackendId(from string: String) -> String? {
        let prefix = "whatsthemove://add/"
        guard string.hasPrefix(prefix) else { return nil }
        let id = String(string.dropFirst(prefix.count))
        return id.isEmpty ? nil : id
    }

    // MARK: - Scan Handler

    private func handleScan(_ raw: String) {
        scanError = nil
        guard let backendId = extractBackendId(from: raw) else {
            scanError = "Invalid QR code"
            scannerID = UUID()
            return
        }
        if backendId == authManager.currentUser?.id {
            scanError = "That's your own code!"
            scannerID = UUID()
            return
        }
        isLoadingUser = true
        Task {
            do {
                let apiUser = try await APIClient.shared.getUserById(backendId)
                await MainActor.run {
                    pendingFriendshipId = apiUser.friendshipId
                    pendingCloseFriendshipId = apiUser.closeFriendshipId
                    pendingUser = apiUser.toUser()
                    isLoadingUser = false
                }
            } catch {
                await MainActor.run {
                    scanError = "Couldn't find this account."
                    isLoadingUser = false
                    scannerID = UUID()
                }
            }
        }
    }

    // MARK: - My Code View

    private var myCodeView: some View {
        VStack(spacing: 24) {
            Spacer()

            VStack(spacing: 20) {
                Image(uiImage: qrImage)
                    .interpolation(.none)
                    .resizable()
                    .frame(width: 250, height: 250)

                if let profile = authManager.currentUser {
                    VStack(spacing: 4) {
                        Text(profile.displayName)
                            .font(.title3)
                            .fontWeight(.bold)
                        Text("@\(profile.username)")
                            .font(.subheadline)
                            .foregroundColor(.gray)
                    }
                }
            }
            .padding(24)
            .background(Color.white)
            .cornerRadius(16)
            .shadow(color: .black.opacity(0.08), radius: 10, x: 0, y: 4)
            .padding(.horizontal, 40)

            Spacer()
        }
    }

    // MARK: - Scan View

    private var scanView: some View {
        ZStack {
            if cameraPermissionDenied {
                VStack(spacing: 16) {
                    Spacer()
                    Image(systemName: "camera.slash")
                        .font(.system(size: 48))
                        .foregroundColor(.gray)
                    Text("Camera access is required to scan QR codes.")
                        .font(.subheadline)
                        .foregroundColor(.gray)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 40)
                    Button("Open Settings") {
                        if let url = URL(string: UIApplication.openSettingsURLString) {
                            UIApplication.shared.open(url)
                        }
                    }
                    .font(.headline)
                    .foregroundColor(.white)
                    .padding(.horizontal, 32)
                    .padding(.vertical, 12)
                    .background(Color.tmOrange)
                    .cornerRadius(12)
                    Spacer()
                }
            } else {
                QRScannerView(
                    onScan: handleScan,
                    onPermissionDenied: { cameraPermissionDenied = true }
                )
                .id(scannerID)
                .ignoresSafeArea()

                // Scan area overlay
                GeometryReader { geo in
                    let size: CGFloat = 220
                    ZStack {
                        Color.black.opacity(0.4)
                            .ignoresSafeArea()
                            .mask(
                                Rectangle()
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 12)
                                            .frame(width: size, height: size)
                                            .blendMode(.destinationOut)
                                    )
                                    .compositingGroup()
                            )
                        RoundedRectangle(cornerRadius: 12)
                            .stroke(Color.white, lineWidth: 2)
                            .frame(width: size, height: size)
                            .position(x: geo.size.width / 2, y: geo.size.height / 2)
                    }
                }

                if let err = scanError {
                    VStack {
                        Text(err)
                            .font(.footnote)
                            .foregroundColor(.white)
                            .multilineTextAlignment(.center)
                            .padding(10)
                            .frame(maxWidth: .infinity)
                            .background(Color.tmOrange.opacity(0.85))
                            .cornerRadius(8)
                            .padding(.horizontal)
                            .onTapGesture {
                                scanError = nil
                            }
                        Spacer()
                    }
                    .padding(.top, 8)
                }

                if isLoadingUser {
                    Color.black.opacity(0.4)
                        .ignoresSafeArea()
                    ProgressView()
                        .scaleEffect(1.5)
                        .tint(.white)
                }
            }
        }
    }

    // MARK: - Body

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("", selection: $selectedTab) {
                    Text("My Code").tag(Tab.myCode)
                    Text("Scan").tag(Tab.scan)
                }
                .pickerStyle(.segmented)
                .padding()

                if selectedTab == .myCode {
                    myCodeView
                } else {
                    scanView
                }
            }
            .navigationTitle("Quick Add")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                        .foregroundColor(.tmOrange)
                }
            }
            .sheet(item: $pendingUser) { user in
                UserProfileCardWrapper(
                    user: user,
                    friendshipId: pendingFriendshipId,
                    closeFriendshipId: pendingCloseFriendshipId
                )
            }
        }
    }
}

// MARK: - UserProfileCardWrapper

struct UserProfileCardWrapper: View {
    @State private var localUser: User
    let friendshipId: String?
    let closeFriendshipId: String?

    @Environment(\.dismiss) private var dismiss

    init(user: User, friendshipId: String?, closeFriendshipId: String?) {
        _localUser = State(initialValue: user)
        self.friendshipId = friendshipId
        self.closeFriendshipId = closeFriendshipId
    }

    var body: some View {
        UserProfileCard(
            user: $localUser,
            friendshipId: friendshipId,
            closeFriendshipId: closeFriendshipId,
            onFriendshipChange: { dismiss() }
        )
    }
}
