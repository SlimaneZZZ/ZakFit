import CoreGraphics
import Foundation
import FoundationModels

// Analyse d'une photo de plat par le modèle d'Apple, sur l'appareil (UC16, US17). Disponible à partir d'iOS 27,
// avec le modèle prêt et sa lecture d'image ; sinon le bouton « Photo » n'apparaît pas.
struct SystemMealPhotoAnalyzer: MealPhotoAnalyzing {
    var isAvailable: Bool {
        guard #available(iOS 27.0, *) else {
            return MealPhotoAvailability.isAvailable(systemSupportsImages: false, modelIsAvailable: false, modelReadsImages: false)
        }
        let model = SystemLanguageModel.default
        return MealPhotoAvailability.isAvailable(
            systemSupportsImages: true,
            modelIsAvailable: model.availability == .available,
            modelReadsImages: model.capabilities.contains(.vision)
        )
    }

    func analyze(_ image: CGImage) async throws -> MealPhotoAnalysis {
        guard #available(iOS 27.0, *), isAvailable else { throw MealPhotoAnalysisError.unavailable }
        return try await FoundationModelsMealPhoto.analyze(image)
    }
}

// Génération guidée d'une description libre : le modèle nomme ce qu'il voit et estime les grammes.
// Une liste imposée des aliments de la base donnait de mauvais choix (essai du 09/12) : il ne choisit pas l'aliment.
@available(iOS 27.0, *)
private enum FoundationModelsMealPhoto {
    @Generable
    struct SeenMeal {
        @Guide(description: "Ce que montre la photo, en quelques mots")
        var plat: String
        @Guide(description: "Aliments visibles, du plus important au moins important", .count(1...6))
        var lignes: [SeenFood]
    }

    @Generable
    struct SeenFood {
        @Guide(description: "Nom simple et courant de l'aliment en français, au singulier, par exemple « poulet », « tomate », « pain pita »")
        var nom: String
        @Guide(description: "Poids estimé dans l'assiette, en grammes")
        var grammes: Int
    }

    static let instructions = """
        Tu analyses la photo d'un repas. Nomme chaque aliment visible simplement et estime son poids en grammes. \
        N'invente rien qui ne soit pas visible.
        """

    static func analyze(_ image: CGImage) async throws -> MealPhotoAnalysis {
        let session = LanguageModelSession(instructions: instructions)
        let prompt = Prompt {
            "Voici la photo du repas."
            Attachment(image)
        }
        do {
            let response = try await session.respond(to: prompt, generating: SeenMeal.self)
            let seen = response.content
            return MealPhotoAnalysis(
                dish: seen.plat,
                items: seen.lignes.map { MealPhotoAnalysis.Item(name: $0.nom, estimatedG: $0.grammes) }
            )
        } catch is SystemLanguageModel.Error {
            // Seul cas d'iOS 27 : les ressources du modèle ne sont pas prêtes.
            throw MealPhotoAnalysisError(.assetsUnavailable)
        } catch let error as LanguageModelSession.GenerationError {
            throw MealPhotoAnalysisError(failure(error))
        } catch let error as LanguageModelError {
            throw MealPhotoAnalysisError(failure(error))
        } catch let error as LanguageModelSession.Error {
            throw MealPhotoAnalysisError(failure(error))
        }
    }

    private static func failure(_ error: LanguageModelSession.GenerationError) -> MealPhotoModelFailure {
        switch error {
        case .assetsUnavailable: .assetsUnavailable
        case .unsupportedLanguageOrLocale: .unsupportedLanguage
        case .guardrailViolation: .guardrailViolation
        case .refusal: .refusal
        case .exceededContextWindowSize: .contextSizeExceeded
        case .rateLimited: .rateLimited
        case .concurrentRequests: .concurrentRequests
        default: .other
        }
    }

    private static func failure(_ error: LanguageModelError) -> MealPhotoModelFailure {
        switch error {
        case .unsupportedCapability: .unsupportedCapability
        case .unsupportedLanguageOrLocale: .unsupportedLanguage
        case .guardrailViolation: .guardrailViolation
        case .refusal: .refusal
        case .contextSizeExceeded: .contextSizeExceeded
        case .rateLimited: .rateLimited
        case .timeout: .timeout
        default: .other
        }
    }

    private static func failure(_ error: LanguageModelSession.Error) -> MealPhotoModelFailure {
        switch error {
        case .concurrentRequests: .concurrentRequests
        default: .other
        }
    }
}
