import Vapor

/// Erreurs de l'objectif calorique (RG34 à RG36)
enum GoalsError: Error {
    case notFound
    case manualKcalRequired
    case manualKcalWithComputed
    case invalidManualKcal
    case macrosRequired
    case invalidMacro
    case incompleteProfile
    case noWeighIn
}

extension GoalsError: AbortError {
    var status: HTTPResponseStatus {
        switch self {
        case .notFound: .notFound
        case .incompleteProfile, .noWeighIn: .conflict
        default: .badRequest
        }
    }

    var reason: String {
        switch self {
        case .notFound: "Aucun objectif calorique n'est encore défini."
        case .manualKcalRequired: "En mode saisi, l'objectif (manualKcal) est obligatoire."
        case .manualKcalWithComputed: "En mode calculé, manualKcal doit être vide."
        case .invalidManualKcal: "L'objectif saisi doit être compris entre 1 200 et 6 000 kcal."
        case .macrosRequired: "Des macros personnalisées demandent les protéines, les glucides et les lipides."
        case .invalidMacro: "Chaque objectif de macros doit être compris entre 0 et 1 000 g."
        case .incompleteProfile: "Le calcul demande un profil de santé complet : année de naissance, sexe, taille, niveau d'activité et orientation."
        case .noWeighIn: "Le calcul demande au moins une pesée."
        }
    }
}
