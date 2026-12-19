//
//  AppConfig.swift
//  WhatsTheMove
//
//  Where the API lives. Override for a device or another server with a launch
//  argument, which UserDefaults reads automatically:
//    xcrun simctl launch booted com.ayo.WhatsTheMove -apiBaseURL http://192.168.1.20:3000
//

import Foundation

enum AppConfig {
    static var apiBaseURL: URL {
        if let override = UserDefaults.standard.string(forKey: "apiBaseURL"), let url = URL(string: override) {
            return url
        }
        #if DEBUG
        return URL(string: "http://localhost:3000")!
        #else
        // No production host yet (a founder decision). Release builds must set one.
        return URL(string: "https://api.wtm.invalid")!
        #endif
    }

    /// The group vote page that people without the app open from the group chat.
    static func voteLink(token: String) -> URL {
        apiBaseURL.appending(path: "p").appending(path: token)
    }

    static let attributionURL = URL(string: "https://www.openstreetmap.org/copyright")!
    /// Venue categories come in part from Foursquare OS Places (D-029).
    static let foursquareLicenseURL = URL(string: "https://www.apache.org/licenses/LICENSE-2.0")!
}
