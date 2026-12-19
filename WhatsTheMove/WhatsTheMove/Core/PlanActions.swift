//
//  PlanActions.swift
//  WhatsTheMove
//
//  One commitment per night. Making a plan or saying "I'm in" replaces what you
//  had committed to, after asking, so friends never see you "going" to two
//  places and the next-day reminder points at the right one.
//

import Foundation

enum PlanActions {
    /// Your commitment tonight: your own plan, or a friend's you joined.
    static func current() async -> Plan? {
        guard let response: PlansResponse = try? await APIClient.shared.get("plans") else { return nil }
        return response.plans.first { $0.isMine } ?? response.plans.first { $0.viewerJoined }
    }

    /// Undo a commitment: delete your own plan, or leave a friend's.
    static func release(_ plan: Plan) async throws {
        try await APIClient.shared.send("DELETE", plan.isMine ? "plans/\(plan.id)" : "plans/\(plan.id)/join")
        CheckInReminder.cancel(venueId: plan.venue.id)
    }

    /// After making or joining a plan: the server has already released what you
    /// had (it holds one commitment per night, in one transaction), so only its
    /// reminder is left to cancel. Releasing first could leave you with nothing
    /// if the new request failed.
    static func replaced(_ old: Plan?) {
        if let old { CheckInReminder.cancel(venueId: old.venue.id) }
    }

    /// "You're going to bOb Bar, and Maya is in. Switching cancels that plan."
    static func switchMessage(from plan: Plan) -> String {
        if plan.isMine {
            let names = plan.joined.map(\.firstName)
            let who = names.isEmpty ? (plan.otherJoinCount > 0 ? ", and \(plan.otherJoinCount) more are in" : "") : ", and \(Format.names(names)) \(names.count == 1 ? "is" : "are") in"
            return "You're going to \(plan.venue.name)\(who). Switching cancels that plan."
        }
        return "You're in on \(plan.owner.firstName)'s plan at \(plan.venue.name). Switching takes you off it."
    }
}
