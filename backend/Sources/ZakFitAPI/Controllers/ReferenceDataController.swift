import Fluent
import Foundation
import SQLKit
import Vapor

/// Référentiels lisibles par tout compte connecté, back-office compris (UC05, UC08, UC12, UC13, UC35)
struct ReferenceDataController: RouteCollection {
    func boot(routes: any RoutesBuilder) throws {
        routes.get("allergens", use: allergens)
        routes.get("food-groups", use: foodGroups)
        routes.get("activity-categories", use: activityCategories)
        routes.get("activity-types", use: activityTypes)
        routes.get("muscle-groups", use: muscleGroups)
    }

    // MARK: - Fonctions transversales

    /// RG17, RG49 : les 14 allergènes réglementaires, triés par nom
    @Sendable
    func allergens(req: Request) async throws -> [AllergenResponseDTO] {
        try await (req.db as! any SQLDatabase).raw("""
            SELECT id_allergen, code, name_fr, name_en FROM allergen ORDER BY name_fr, code
            """).all().map {
                AllergenResponseDTO(id: try $0.decode(column: "id_allergen", as: UUID.self),
                                    code: try $0.decode(column: "code", as: String.self),
                                    nameFr: try $0.decode(column: "name_fr", as: String.self),
                                    nameEn: try $0.decode(column: "name_en", as: String.self))
            }
    }

    /// RG19, RG49 : groupes d'aliments de CIQUAL, triés par code
    @Sendable
    func foodGroups(req: Request) async throws -> [FoodGroupResponseDTO] {
        try await (req.db as! any SQLDatabase).raw("""
            SELECT id_food_group, ciqual_group_code, name_fr, name_en FROM food_group ORDER BY ciqual_group_code
            """).all().map {
                FoodGroupResponseDTO(id: try $0.decode(column: "id_food_group", as: UUID.self),
                                     ciqualGroupCode: try $0.decode(column: "ciqual_group_code", as: String.self),
                                     nameFr: try $0.decode(column: "name_fr", as: String.self),
                                     nameEn: try $0.decode(column: "name_en", as: String.self))
            }
    }

    /// UC08, RG29 : chaque catégorie avec ses types non archivés, leur MET et leurs groupes musculaires
    @Sendable
    func activityCategories(req: Request) async throws -> [ActivityCategoryWithTypesDTO] {
        try await ActivityCatalogService.categoriesWithTypes(on: req.db)
    }

    /// UC08, UC10, RG29 : types non archivés, filtre facultatif par catégorie, tri par catégorie puis par nom dans `lang`
    @Sendable
    func activityTypes(req: Request) async throws -> [ActivityTypeResponseDTO] {
        var categoryID: UUID?
        if let raw = req.queryText("activityCategoryID") {
            guard let id = UUID(uuidString: raw) else { throw RequestError.invalidID("activityCategoryID") }
            categoryID = id
        }
        var lang = FoodSearch.Lang.fr
        if let raw = req.queryText("lang") {
            guard let value = FoodSearch.Lang(rawValue: raw) else { throw RequestError.invalidLang }
            lang = value
        }
        return try await ActivityCatalogService.types(categoryID: categoryID, lang: lang, on: req.db)
    }

    /// UC08, UC35, RG29 : groupes musculaires, triés par nom
    @Sendable
    func muscleGroups(req: Request) async throws -> [MuscleGroupResponseDTO] {
        try await ActivityCatalogService.muscleGroups(on: req.db)
    }
}
