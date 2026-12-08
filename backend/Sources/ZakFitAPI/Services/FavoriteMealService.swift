import Fluent
import Foundation
import SQLKit

/// Repas favoris (RG27) : un nom unique pour l'utilisateur et des lignes sans valeurs stockées,
/// recalculées à chaque lecture avec les valeurs actuelles des aliments
enum FavoriteMealService {
    /// UC15, UC17. Triés par nom.
    static func list(user: User, on db: any Database) async throws -> [FavoriteMealResponseDTO] {
        let userID = try user.requireID()
        let favorites = try await FavoriteMeal.query(on: db).filter(\.$userID == userID).sort(\.$name).all()
        let items = try await itemsByFavorite(where: "fm.id_user = \(bind: userID)", on: db)
        return try favorites.map { try response($0, items: items[try $0.requireID()] ?? []) }
    }

    /// UC15. Le favori d'un autre utilisateur répond 404 (RG09).
    static func show(favoriteID: UUID, user: User, on db: any Database) async throws -> FavoriteMealResponseDTO {
        let favorite = try await ownFavorite(favoriteID, userID: try user.requireID(), lock: false, on: db)
        return try await response(favorite, on: db)
    }

    /// UC17. Mêmes règles de ligne qu'un repas : aliment accessible et non archivé, unité de l'aliment, grammes (RG20).
    static func create(_ dto: CreateFavoriteMealDTO, user: User, now: Date, on database: any Database) async throws -> FavoriteMealResponseDTO {
        let userID = try user.requireID()
        let name = try checkedName(dto.name)
        try NutritionLines.checkCount(dto.items, owner: "favori")
        let quantities = try dto.items.map(NutritionLines.quantity(of:))
        return try await uniqueName {
            try await database.transaction { db in
                try await checkNameIsFree(name, userID: userID, except: nil, on: db)
                let lines = try await resolvedLines(dto.items, quantities: quantities, userID: userID, on: db)
                let favorite = FavoriteMeal(name: name, userID: userID, now: now)
                try await favorite.create(on: db)
                let favoriteID = try favorite.requireID()
                for line in lines { try await FavoriteItem(favoriteMealID: favoriteID, line: line).create(on: db) }
                return try await response(favorite, on: db)
            }
        }
    }

    /// UC17. `name` renomme (unique) ; `items`, s'il est présent, remplace toutes les lignes.
    static func update(favoriteID: UUID, _ dto: UpdateFavoriteMealDTO, user: User, on database: any Database) async throws -> FavoriteMealResponseDTO {
        guard dto.name != nil || dto.items != nil else { throw FavoriteMealsError.emptyUpdate }
        let userID = try user.requireID()
        let name = try dto.name.map(checkedName)
        if let items = dto.items { try NutritionLines.checkCount(items, owner: "favori") }
        let quantities = try dto.items?.map(NutritionLines.quantity(of:))
        return try await uniqueName {
            try await database.transaction { db in
                let favorite = try await ownFavorite(favoriteID, userID: userID, lock: true, on: db)
                if let name {
                    try await checkNameIsFree(name, userID: userID, except: favoriteID, on: db)
                    favorite.name = name
                    try await favorite.save(on: db)
                }
                if let items = dto.items, let quantities {
                    let lines = try await resolvedLines(items, quantities: quantities, userID: userID, on: db)
                    try await FavoriteItem.query(on: db).filter(\.$favoriteMealID == favoriteID).delete()
                    for line in lines { try await FavoriteItem(favoriteMealID: favoriteID, line: line).create(on: db) }
                }
                return try await response(favorite, on: db)
            }
        }
    }

    /// UC17, RG09. Les repas déjà créés depuis ce favori ne changent pas ; les lignes partent en cascade.
    static func delete(favoriteID: UUID, user: User, on database: any Database) async throws {
        let userID = try user.requireID()
        try await database.transaction { db in
            let favorite = try await ownFavorite(favoriteID, userID: userID, lock: true, on: db)
            try await favorite.delete(on: db)
        }
    }

    // MARK: - Outils

    /// Nom de 1 à 80 caractères, espaces retirés
    private static func checkedName(_ raw: String) throws -> String {
        let name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        // MariaDB compte les points de code
        guard (1...80).contains(name.unicodeScalars.count) else { throw FavoriteMealsError.invalidName }
        return name
    }

    /// RG27 : 409 si l'utilisateur a déjà un favori de ce nom. La comparaison se fait en SQL, avec la collation
    /// de la colonne, comme l'index unique : « Déjeuner » et « dejeuner » sont le même nom.
    private static func checkNameIsFree(_ name: String, userID: UUID, except favoriteID: UUID?, on db: any Database) async throws {
        var query: SQLQueryString = "SELECT COUNT(*) AS n FROM favorite_meal WHERE id_user = \(bind: userID) AND name = \(bind: name)"
        if let favoriteID { query += " AND id_favorite_meal <> \(bind: favoriteID)" }
        let taken = try await (db as! any SQLDatabase).raw(query).first()?.decode(column: "n", as: Int.self) ?? 0
        guard taken == 0 else { throw FavoriteMealsError.takenName }
    }

    /// Deux écritures simultanées du même nom : l'index unique de la base tranche, et la seconde reçoit 409
    private static func uniqueName<T>(_ write: () async throws -> T) async throws -> T {
        do {
            return try await write()
        } catch where String(reflecting: error).contains("uq_favorite_meal_name") {
            throw FavoriteMealsError.takenName
        }
    }

    private static func resolvedLines(_ items: [LineInputDTO], quantities: [NutritionLines.Quantity], userID: UUID,
                                      on db: any Database) async throws -> [ResolvedLine] {
        let catalog = try await NutritionLines.catalog(for: items, userID: userID, on: db)
        return try zip(items, quantities).map { item, quantity in
            try NutritionLines.resolve(foodID: item.foodID, quantity: quantity, catalog: catalog, allowArchived: false)
        }
    }

    /// Favori de l'utilisateur ; celui d'un autre répond 404 (RG09)
    private static func ownFavorite(_ favoriteID: UUID, userID: UUID, lock: Bool, on db: any Database) async throws -> FavoriteMeal {
        if lock {
            _ = try await (db as! any SQLDatabase).raw("""
                SELECT id_favorite_meal FROM favorite_meal
                WHERE id_favorite_meal = \(bind: favoriteID) AND id_user = \(bind: userID) FOR UPDATE
                """).first()
        }
        guard let favorite = try await FavoriteMeal.query(on: db)
            .filter(\.$id == favoriteID)
            .filter(\.$userID == userID)
            .first() else { throw FavoriteMealsError.notFound }
        return favorite
    }

    private static func response(_ favorite: FavoriteMeal, on db: any Database) async throws -> FavoriteMealResponseDTO {
        let favoriteID = try favorite.requireID()
        let items = try await itemsByFavorite(where: "fm.id_favorite_meal = \(bind: favoriteID)", on: db)
        return try response(favorite, items: items[favoriteID] ?? [])
    }

    private static func response(_ favorite: FavoriteMeal, items: [FavoriteItemResponseDTO]) throws -> FavoriteMealResponseDTO {
        FavoriteMealResponseDTO(id: try favorite.requireID(), name: favorite.name, createdAt: favorite.createdAt,
                                items: items, totals: items.map(\.currentValues).total)
    }

    /// Lignes des favoris choisis par la condition (sur l'alias `fm` de `favorite_meal`), avec leurs valeurs
    /// calculées sur les valeurs actuelles de l'aliment : unités × poids de l'unité, ou grammes enregistrés.
    private static func itemsByFavorite(where condition: SQLQueryString, on db: any Database) async throws -> [UUID: [FavoriteItemResponseDTO]] {
        let rows = try await (db as! any SQLDatabase).raw("""
            SELECT fi.id_favorite_meal, fi.id_favorite_item, fi.id_food, fi.quantity_g, fi.id_food_portion, fi.portion_count,
                   f.ciqual_code, f.name_fr, f.name_en, f.is_archived, f.kcal_100g, f.protein_100g, f.carbs_100g, f.fat_100g,
                   fp.label_fr AS portion_label_fr, fp.label_en AS portion_label_en, fp.grams AS portion_grams
            FROM favorite_meal fm
            JOIN favorite_item fi ON fi.id_favorite_meal = fm.id_favorite_meal
            JOIN food f ON f.id_food = fi.id_food
            LEFT JOIN food_portion fp ON fp.id_food_portion = fi.id_food_portion
            WHERE \(condition)
            ORDER BY f.name_fr, fi.id_favorite_item
            """).all()
        var result: [UUID: [FavoriteItemResponseDTO]] = [:]
        for row in rows {
            let quantity = try row.decode(column: "quantity_g", as: Decimal.self)
            let count = try row.decode(column: "portion_count", as: Decimal?.self)
            let portionGrams = try row.decode(column: "portion_grams", as: Decimal?.self)
            let grams = if let count, let portionGrams { count * portionGrams } else { quantity }
            let values = FoodValues100g(kcal: try row.decode(column: "kcal_100g", as: Decimal.self),
                                        protein: try row.decode(column: "protein_100g", as: Decimal.self),
                                        carbs: try row.decode(column: "carbs_100g", as: Decimal.self),
                                        fat: try row.decode(column: "fat_100g", as: Decimal.self))
            let item = FavoriteItemResponseDTO(
                id: try row.decode(column: "id_favorite_item", as: UUID.self),
                foodID: try row.decode(column: "id_food", as: UUID.self),
                ciqualCode: try row.decode(column: "ciqual_code", as: String?.self),
                foodNameFr: try row.decode(column: "name_fr", as: String.self),
                foodNameEn: try row.decode(column: "name_en", as: String?.self),
                foodIsArchived: try row.decode(column: "is_archived", as: Bool.self),
                quantityG: quantity,
                foodPortionID: try row.decode(column: "id_food_portion", as: UUID?.self),
                portionLabelFr: try row.decode(column: "portion_label_fr", as: String?.self),
                portionLabelEn: try row.decode(column: "portion_label_en", as: String?.self),
                portionCount: count,
                currentValues: NutritionRules.lineValues(values, grams: grams))
            result[try row.decode(column: "id_favorite_meal", as: UUID.self), default: []].append(item)
        }
        return result
    }
}
