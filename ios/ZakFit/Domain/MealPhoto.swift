import CoreGraphics
import Foundation

// Ce que l'analyse d'une photo de plat a vu (UC16, US17) : le plat en quelques mots et les aliments visibles,
// chacun avec un nom simple et ses grammes estimés. L'aliment de la base n'est jamais choisi ici : l'utilisateur
// le choisit parmi les résultats de la recherche (décision du 09/12).
struct MealPhotoAnalysis: Equatable, Sendable {
    struct Item: Equatable, Sendable {
        let name: String
        let estimatedG: Int
    }

    let dish: String
    let items: [Item]
}

// Échecs de l'analyse, tous suivis d'un retour possible à la saisie manuelle.
enum MealPhotoAnalysisError: Error, Equatable, Sendable {
    // Modèle absent, pas prêt, ou sans lecture d'image.
    case unavailable
    // Le modèle a refusé de répondre (garde-fou, refus).
    case refused
    // Pas de réponse dans le délai.
    case timedOut
    // Modèle occupé : trop de demandes en peu de temps, ou une autre demande en cours.
    case busy
    // Demande trop grande pour le modèle (dépassement de son contexte).
    case tooComplex
    // Aucun aliment reconnu sur la photo.
    case nothingSeen
    // Fichier illisible comme image.
    case unreadableImage
    // Tout autre échec du modèle.
    case failed
}

// Échecs signalés par le modèle d'Apple, ramenés à une liste simple. Le classement se teste ainsi sans iOS 27.
enum MealPhotoModelFailure: CaseIterable, Sendable {
    case assetsUnavailable
    case unsupportedCapability
    case unsupportedLanguage
    case guardrailViolation
    case refusal
    case contextSizeExceeded
    case rateLimited
    case concurrentRequests
    case timeout
    case other
}

extension MealPhotoAnalysisError {
    // Règle unique du classement des échecs du modèle (M1, relecture du 09/12).
    init(_ failure: MealPhotoModelFailure) {
        switch failure {
        case .assetsUnavailable, .unsupportedCapability, .unsupportedLanguage:
            self = .unavailable
        case .guardrailViolation, .refusal:
            self = .refused
        case .contextSizeExceeded:
            self = .tooComplex
        case .rateLimited, .concurrentRequests:
            self = .busy
        case .timeout:
            self = .timedOut
        case .other:
            self = .failed
        }
    }

    // « Choisir une autre photo » n'a de sens que si le modèle reste utilisable.
    var allowsAnotherPhoto: Bool { self != .unavailable }
}

// Analyse d'une photo de plat. L'image reste en mémoire : elle n'est ni écrite sur disque, ni envoyée (RG28).
protocol MealPhotoAnalyzing: Sendable {
    // Vrai seulement si l'analyse peut tourner sur cet appareil (iOS 27, modèle prêt, lecture d'image).
    var isAvailable: Bool { get }
    func analyze(_ image: CGImage) async throws -> MealPhotoAnalysis
}

// Règle unique de la disponibilité de la photo (US17) : sans l'une des trois conditions, le bouton n'apparaît pas.
enum MealPhotoAvailability {
    static func isAvailable(systemSupportsImages: Bool, modelIsAvailable: Bool, modelReadsImages: Bool) -> Bool {
        systemSupportsImages && modelIsAvailable && modelReadsImages
    }
}

// Aliment choisi pour une ligne de la proposition, avec les grammes gardés et l'estimation d'origine.
struct MealPhotoChoice: Equatable, Sendable {
    let food: FoodSummary
    let grams: Decimal
    // Grammes estimés par l'analyse, enregistrés avec la ligne (`estimatedG`, RG28).
    let estimatedG: Decimal
}
