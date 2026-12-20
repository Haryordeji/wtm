//
//  DebugLaunch.swift
//  WhatsTheMove
//
//  Debug builds only: launch arguments that sign in and open a screen, so every
//  state can be screenshotted from the command line. UserDefaults reads
//  "-key value" launch arguments automatically. Example:
//    xcrun simctl launch booted com.ayo.WhatsTheMove -apiBaseURL http://localhost:3001 \
//      -wtmDevToken "$(cat token)" -wtmTab friends -wtmVenue <id> -wtmSheet groupVote
//  Compiled out of release builds.
//

import Foundation

#if DEBUG
enum DebugLaunch {
    private static var defaults: UserDefaults { .standard }

    /// A token for a local dev account, saved as if the user had signed in.
    static var token: String? { defaults.string(forKey: "wtmDevToken") }
    static var tab: AppTab? {
        switch defaults.string(forKey: "wtmTab") {
        case "tonight": return .tonight
        case "friends": return .friends
        case "you": return .you
        default: return nil
        }
    }
    static var venueId: String? { defaults.string(forKey: "wtmVenue") }
    static var pickId: String? { defaults.string(forKey: "wtmPick") }
    /// The venue page opens scrolled to its end (its title in the bar).
    static var scrolledToEnd: Bool { defaults.bool(forKey: "wtmScrolled") }
    /// groupVote, area, rate, report, settings
    static var sheet: String? { defaults.string(forKey: "wtmSheet") }
    static var showsMap: Bool { defaults.bool(forKey: "wtmMap") }
    /// The map opens on this pick (1 is the first) instead of the first.
    static var mapPick: Int? { defaults.object(forKey: "wtmMapPick") == nil ? nil : defaults.integer(forKey: "wtmMapPick") }
    /// The map zooms in close on its first pin, then two seconds in swipes to
    /// -wtmMapPick's card, as a person would (checks the camera follows).
    static var mapZoom: Bool { defaults.bool(forKey: "wtmMapZoom") }
    /// The map opens as usual, then two seconds in swipes to -wtmMapPick's
    /// card, as a person would from the first view.
    static var mapSwipe: Bool { defaults.bool(forKey: "wtmMapSwipe") }
    /// The map taps its own "Show all" three seconds in.
    static var showAll: Bool { defaults.bool(forKey: "wtmShowAll") }
    /// Screens lay out for VoiceOver as if it were running (the simulator
    /// can't run it), so -wtmAXDump reads what VoiceOver would.
    static var voiceOver: Bool { defaults.bool(forKey: "wtmVoiceOver") }
    /// Tonight opens its first pick's page four seconds in and comes back
    /// three seconds later, as a person would (checks the map keeps its place).
    static var roundTrip: Bool { defaults.bool(forKey: "wtmRoundTrip") }
    /// Tonight hides its first pick (or the map's -wtmMapPick) two seconds in, with Undo (nothing is sent).
    static var showsHidden: Bool { defaults.bool(forKey: "wtmHidden") }
    /// Tonight acts as if a check-in reminder, about its first check-in, was
    /// tapped two seconds in.
    static var reminderTap: Bool { defaults.bool(forKey: "wtmReminder") }
    /// Signed out: "signUp" or "signIn" opens that screen.
    static var welcomeRoute: String? { defaults.string(forKey: "wtmWelcome") }
    /// Onboarding: "location" or "favorites" starts at that step.
    static var onboardingStep: String? { defaults.string(forKey: "wtmOnboarding") }
}
#endif
