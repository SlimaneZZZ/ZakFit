import Fluent
import Foundation
import SQLKit

/// Une ligne contrôlée et calculée, prête à être enregistrée
struct ResolvedLine: Sendable {
    let foodID: UUID
    /// Grammes enregistrés (2 décimales, comme la colonne)
    let quantityG: Decimal
    let foodPortionID: UUID?
    let portionCount: Decimal?
    let values: NutritionTotalsDTO
}

/// Lignes de repas et de favoris : forme de la saisie, aliment accessible, unité de l'aliment, grammes (RG19, RG20, RG24)
enum NutritionLines {
    /// Saisie d'une ligne : en grammes, ou en unités
    enum Quantity: Equatable {
        case grams(Decimal)
        case units(portionID: UUID, count: Decimal)
    }

    struct FoodRow: Sendable {
        let id: UUID
        let nameFr: String
        let isArchived: Bool
        let values: FoodValues100g
    }

    struct PortionRow: Sendable {
        let id: UUID
        let foodID: UUID
        let grams: Decimal
    }

    /// Les aliments et unités des lignes, lus une fois pour toutes les lignes
    struct Catalog: Sendable {
        let foods: [UUID: FoodRow]
        let portions: [UUID: PortionRow]
    }

    /// 400 si le nombre de lignes sort de 1 à 50 (RG24)
    static func checkCount(_ items: [LineInputDTO], owner: String) throws {
        guard (1...50).contains(items.count) else { throw LinesError.invalidCount(owner: owner) }
    }

    /// Forme de la saisie : soit des grammes (1 à 5 000), soit une unité et un nombre d'unités (plus de 0)
    static func quantity(of item: LineInputDTO) throws -> Quantity {
        switch (item.quantityG, item.foodPortionID, item.portionCount) {
        case (let grams?, nil, nil):
            // Bornes contrôlées sur la valeur reçue, avant l'arrondi : 0,995 g est refusé, pas enregistré à 1 g
            guard NutritionRules.lineGrams.contains(grams) else { throw LinesError.quantityOutOfRange }
            return .grams(grams.rounded(scale: 2))
        case (nil, let portionID?, let count?):
            let value = count.rounded(scale: 2)
            // portion_count est un DECIMAL(6,2) ; la valeur reçue et la valeur arrondie doivent rester dans les bornes
            guard count > 0, value > 0, count <= Decimal(string: "9999.99")! else { throw LinesError.invalidPortionCount }
            return .units(portionID: portionID, count: value)
        default:
            throw LinesError.quantityMode
        }
    }

    /// Lit les aliments accessibles (de base, ou personnels de l'utilisateur) et les unités des lignes.
    /// Les lignes lues sont verrouillées en partage jusqu'à la fin de la transaction : une suppression ou un
    /// archivage simultané de l'aliment (ou de l'unité) attend, puis voit la ligne et archive au lieu de supprimer.
    static func catalog(for items: [LineInputDTO], userID: UUID, on db: any Database) async throws -> Catalog {
        let sql = db as! any SQLDatabase
        let foodIDs = Array(Set(items.map(\.foodID)))
        let portionIDs = Array(Set(items.compactMap(\.foodPortionID)))
        var foods: [UUID: FoodRow] = [:]
        if !foodIDs.isEmpty {
            for row in try await sql.raw("""
                SELECT id_food, name_fr, is_archived, kcal_100g, protein_100g, carbs_100g, fat_100g
                FROM food
                WHERE id_food IN (\(binds: foodIDs)) AND (id_user IS NULL OR id_user = \(bind: userID))
                LOCK IN SHARE MODE
                """).all() {
                let id = try row.decode(column: "id_food", as: UUID.self)
                foods[id] = FoodRow(
                    id: id,
                    nameFr: try row.decode(column: "name_fr", as: String.self),
                    isArchived: try row.decode(column: "is_archived", as: Bool.self),
                    values: FoodValues100g(kcal: try row.decode(column: "kcal_100g", as: Decimal.self),
                                           protein: try row.decode(column: "protein_100g", as: Decimal.self),
                                           carbs: try row.decode(column: "carbs_100g", as: Decimal.self),
                                           fat: try row.decode(column: "fat_100g", as: Decimal.self)))
            }
        }
        var portions: [UUID: PortionRow] = [:]
        if !portionIDs.isEmpty {
            for row in try await sql.raw("""
                SELECT id_food_portion, id_food, grams FROM food_portion
                WHERE id_food_portion IN (\(binds: portionIDs)) LOCK IN SHARE MODE
                """).all() {
                let id = try row.decode(column: "id_food_portion", as: UUID.self)
                portions[id] = PortionRow(id: id, foodID: try row.decode(column: "id_food", as: UUID.self),
                                          grams: try row.decode(column: "grams", as: Decimal.self))
            }
        }
        return Catalog(foods: foods, portions: portions)
    }

    /// Contrôle une ligne et calcule ses valeurs avec les valeurs actuelles de l'aliment (RG24).
    /// - aliment absent ou d'un autre utilisateur : 404 (RG09, RG19) ;
    /// - aliment archivé : 409, sauf pour une ligne existante d'un repas (`allowArchived`, RG22) ;
    /// - unité qui n'est pas celle de l'aliment : 404 ; grammes calculés hors de 1 à 5 000 : 400 (RG20).
    static func resolve(foodID: UUID, quantity: Quantity, catalog: Catalog, allowArchived: Bool) throws -> ResolvedLine {
        guard let food = catalog.foods[foodID] else { throw FoodsError.notFound }
        if food.isArchived && !allowArchived { throw LinesError.archivedFood(food.nameFr) }
        switch quantity {
        case .grams(let grams):
            return ResolvedLine(foodID: foodID, quantityG: grams, foodPortionID: nil, portionCount: nil,
                                values: NutritionRules.lineValues(food.values, grams: grams))
        case .units(let portionID, let count):
            guard let portion = catalog.portions[portionID], portion.foodID == foodID else {
                throw FoodsError.portionNotFound
            }
            // Les valeurs viennent des grammes exacts ; seule la quantité enregistrée est arrondie
            let grams = count * portion.grams
            guard NutritionRules.lineGrams.contains(grams) else { throw LinesError.quantityOutOfRange }
            return ResolvedLine(foodID: foodID, quantityG: grams.rounded(scale: 2), foodPortionID: portionID,
                                portionCount: count, values: NutritionRules.lineValues(food.values, grams: grams))
        }
    }
}
