import Foundation

// Import de Santé (UC26, lot HealthKit du jalon 3). 409 : le consentement santé n'est pas actif.
extension APIRequest {
    // 1 à 500 séances par lot.
    static func importWorkouts(_ body: ImportWorkoutsRequest) -> APIRequest {
        APIRequest(
            method: .post,
            path: "/appios/activities/import",
            access: .authenticated,
            body: body,
            conflictReason: .healthConsentRequired
        )
    }

    // 1 à 500 pesées par lot.
    static func importWeighIns(_ body: ImportWeighInsRequest) -> APIRequest {
        APIRequest(
            method: .post,
            path: "/appios/weigh-ins/import",
            access: .authenticated,
            body: body,
            conflictReason: .healthConsentRequired
        )
    }

    // 1 à 400 jours par lot.
    static func importActiveEnergy(_ body: ImportActiveEnergyRequest) -> APIRequest {
        APIRequest(
            method: .post,
            path: "/appios/active-energy-days/import",
            access: .authenticated,
            body: body,
            conflictReason: .healthConsentRequired
        )
    }
}
