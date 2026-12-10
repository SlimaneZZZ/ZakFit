import CoreGraphics
import Foundation
import FoundationModels
import ImageIO

// Ce que l'analyse a vu sur la photo : le plat en quelques mots, et chaque aliment avec ses grammes estimés.
// L'aliment de la base n'est jamais choisi ici : l'utilisateur le choisit parmi les résultats de la recherche.
struct MealPhotoAnalysis: Equatable {
    struct Item: Equatable {
        let name: String
        let estimatedG: Int
    }

    let dish: String
    let items: [Item]
}

// L'analyse n'a pas abouti (modèle, image illisible) : un seul message, puis la saisie à la main.
struct MealPhotoAnalysisFailed: Error {}

// Analyse d'une photo de plat par le modèle d'Apple, sur l'iPhone (UC16, US17). La photo reste en mémoire :
// elle n'est ni écrite sur le disque, ni envoyée (RG28). Les fonctions async de cette struct tournent hors du
// thread principal : réduire une grande photo prend du temps.
struct MealPhotoAnalyzer {
    // Le modèle ne lit les images qu'à partir d'iOS 27. Sans iOS 27, sans modèle prêt ou sans lecture d'image,
    // le bouton « Photo » n'apparaît pas.
    var isAvailable: Bool {
        guard #available(iOS 27.0, *) else { return false }
        let model = SystemLanguageModel.default
        return model.availability == .available && model.capabilities.contains(.vision)
    }

    // Photo réduite à 1 024 px au plus grand côté, orientation appliquée. nil si ce n'est pas une image.
    func prepare(_ data: Data) async -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 1024,
        ] as CFDictionary
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options)
    }

    // Pas de délai maximum : le modèle répond en 5 à 13 s (essai du 09/12), et « Annuler l'analyse » arrête la tâche.
    func analyze(_ image: CGImage) async throws -> MealPhotoAnalysis {
        guard #available(iOS 27.0, *) else { throw MealPhotoAnalysisFailed() }
        return try await SeenMeal.analyze(image)
    }
}

// Réponse guidée du modèle : il nomme ce qu'il voit et estime les grammes. Une liste imposée des aliments
// de la base donnait de mauvais choix (essai du 09/12).
@available(iOS 27.0, *)
@Generable
private struct SeenMeal {
    @Guide(description: "Ce que montre la photo, en quelques mots")
    var plat: String
    @Guide(description: "Aliments visibles, du plus important au moins important", .count(1...6))
    var lignes: [SeenFood]

    static func analyze(_ image: CGImage) async throws -> MealPhotoAnalysis {
        let session = LanguageModelSession(instructions: """
            Tu analyses la photo d'un repas. Nomme chaque aliment visible simplement et estime son poids en grammes. \
            N'invente rien qui ne soit pas visible.
            """)
        let prompt = Prompt {
            "Voici la photo du repas."
            Attachment(image)
        }
        let seen = try await session.respond(to: prompt, generating: SeenMeal.self).content
        return MealPhotoAnalysis(
            dish: seen.plat,
            items: seen.lignes.map { MealPhotoAnalysis.Item(name: $0.nom, estimatedG: $0.grammes) }
        )
    }
}

@available(iOS 27.0, *)
@Generable
private struct SeenFood {
    @Guide(description: "Nom simple et courant de l'aliment en français, au singulier, par exemple « poulet », « tomate », « pain pita »")
    var nom: String
    @Guide(description: "Poids estimé dans l'assiette, en grammes")
    var grammes: Int
}
