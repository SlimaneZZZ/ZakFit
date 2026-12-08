import Fluent
import Foundation
import SQLKit

/// Filtres de la liste des repas (UC18)
struct MealFilter: Sendable {
    let from: LocalDate
    let to: LocalDate
    let mealType: MealType?
    let minKcal: Decimal?
    let maxKcal: Decimal?
}

/// Repas et lignes (RG23 à RG28). L'API calcule et fige les valeurs de chaque ligne (RG24, RG25).
enum MealService {
    // MARK: - Lecture

    /// RG26 : chaque repas porte ses lignes et son total, chaque jour le total des repas renvoyés
    static func list(_ filter: MealFilter, user: User, on db: any Database) async throws -> MealDaysResponseDTO {
        let userID = try user.requireID()
        var query = Meal.query(on: db)
            .filter(\.$userID == userID)
            .filter(\.$eatenOn >= filter.from)
            .filter(\.$eatenOn <= filter.to)
        if let mealType = filter.mealType { query = query.filter(\.$mealType == mealType) }
        let meals = try await query.all()
        let items = try await itemsByMeal(where: """
            m.id_user = \(bind: userID) AND m.eaten_on BETWEEN \(bind: filter.from) AND \(bind: filter.to)
            """, on: db)

        // Repas groupés par jour, puis triés par type (petit-déjeuner, déjeuner, dîner, collation)
        let responses = try meals.map { try response($0, items: items[try $0.requireID()] ?? []) }
            .filter { meal in
                (filter.minKcal.map { meal.totals.kcal >= $0 } ?? true) && (filter.maxKcal.map { meal.totals.kcal <= $0 } ?? true)
            }
            .sorted { a, b in
                (a.eatenOn, a.mealType.rank, a.createdAt.timeIntervalSince1970, a.id.uuidString)
                    < (b.eatenOn, b.mealType.rank, b.createdAt.timeIntervalSince1970, b.id.uuidString)
            }
        var days: [MealDayDTO] = []
        for meal in responses {
            if let last = days.last, last.date == meal.eatenOn {
                days[days.count - 1] = MealDayDTO(date: last.date, meals: last.meals + [meal], totals: last.totals + meal.totals)
            } else {
                days.append(MealDayDTO(date: meal.eatenOn, meals: [meal], totals: meal.totals))
            }
        }
        return MealDaysResponseDTO(from: filter.from, to: filter.to, days: days, totals: days.map(\.totals).total)
    }

    /// UC18, UC19. Le repas d'un autre utilisateur répond 404 (RG09).
    static func show(mealID: UUID, user: User, on db: any Database) async throws -> MealResponseDTO {
        let meal = try await ownMeal(mealID, userID: try user.requireID(), lock: false, on: db)
        return try await response(meal, on: db)
    }

    // MARK: - Écriture

    /// UC14, UC15, UC16. Jour local pas dans le futur (RG23), 1 à 50 lignes (RG24), `estimatedG` pour une photo (RG28).
    static func create(_ dto: CreateMealDTO, user: User, now: Date, on database: any Database) async throws -> MealResponseDTO {
        let userID = try user.requireID()
        try checkDay(dto.eatenOn, user: user, now: now)
        try NutritionLines.checkCount(dto.items, owner: "repas")
        let quantities = try dto.items.map(NutritionLines.quantity(of:))
        let estimates = try dto.items.map { try estimatedG($0, origin: dto.origin) }
        return try await database.transaction { db in
            let catalog = try await NutritionLines.catalog(for: dto.items, userID: userID, on: db)
            let lines = try zip(dto.items, quantities).map { item, quantity in
                try NutritionLines.resolve(foodID: item.foodID, quantity: quantity, catalog: catalog, allowArchived: false)
            }
            let meal = Meal(mealType: dto.mealType, eatenOn: dto.eatenOn, origin: dto.origin, userID: userID, now: now)
            try await meal.create(on: db)
            let mealID = try meal.requireID()
            for (line, estimate) in zip(lines, estimates) {
                try await MealItem(mealID: mealID, line: line, estimatedG: estimate).create(on: db)
            }
            return try await response(meal, on: db)
        }
    }

    /// UC19, US16, RG25. Remplace le type, le jour et la liste des lignes :
    /// - ligne avec `id`, même aliment, même quantité et même unité : valeurs figées gardées ;
    /// - ligne avec `id` dont la quantité ou l'unité change : recalculée avec les valeurs actuelles,
    ///   même si l'aliment a été archivé depuis (RG22) ; son `estimatedG` est gardé ;
    /// - ligne sans `id` : ajoutée et calculée, refusée (409) sur un aliment archivé ;
    /// - ligne existante absente de la liste : supprimée.
    static func update(mealID: UUID, _ dto: UpdateMealDTO, user: User, now: Date, on database: any Database) async throws -> MealResponseDTO {
        let userID = try user.requireID()
        try checkDay(dto.eatenOn, user: user, now: now)
        try NutritionLines.checkCount(dto.items, owner: "repas")
        let quantities = try dto.items.map(NutritionLines.quantity(of:))
        let keptIDs = dto.items.compactMap(\.id)
        guard Set(keptIDs).count == keptIDs.count else { throw MealsError.duplicateLine }

        return try await database.transaction { db in
            // Le verrou du repas fait passer deux modifications simultanées l'une après l'autre
            let meal = try await ownMeal(mealID, userID: userID, lock: true, on: db)
            let existing = Dictionary(uniqueKeysWithValues: try await MealItem.query(on: db)
                .filter(\.$mealID == mealID).all().map { (try $0.requireID(), $0) })
            let catalog = try await NutritionLines.catalog(for: dto.items, userID: userID, on: db)

            var toSave: [MealItem] = []
            var toCreate: [MealItem] = []
            for (item, quantity) in zip(dto.items, quantities) {
                guard let lineID = item.id else {
                    let line = try NutritionLines.resolve(foodID: item.foodID, quantity: quantity, catalog: catalog, allowArchived: false)
                    toCreate.append(MealItem(mealID: mealID, line: line, estimatedG: nil))
                    continue
                }
                guard let current = existing[lineID] else { throw MealsError.lineNotFound }
                guard current.foodID == item.foodID else { throw MealsError.lineFoodChanged }
                if quantity == storedQuantity(of: current) { continue }
                current.apply(try NutritionLines.resolve(foodID: item.foodID, quantity: quantity, catalog: catalog, allowArchived: true))
                toSave.append(current)
            }

            let kept = Set(keptIDs)
            let removed = existing.keys.filter { !kept.contains($0) }
            if !removed.isEmpty {
                try await MealItem.query(on: db).filter(\.$id ~~ removed).delete()
            }
            for item in toSave { try await item.save(on: db) }
            for item in toCreate { try await item.create(on: db) }
            meal.mealType = dto.mealType
            meal.eatenOn = dto.eatenOn
            meal.updatedAt = now
            try await meal.save(on: db)
            return try await response(meal, on: db)
        }
    }

    /// UC19, RG09. Les lignes partent en cascade.
    static func delete(mealID: UUID, user: User, on database: any Database) async throws {
        let userID = try user.requireID()
        try await database.transaction { db in
            let meal = try await ownMeal(mealID, userID: userID, lock: true, on: db)
            try await meal.delete(on: db)
        }
    }

    // MARK: - Outils

    /// RG23 : le jour local du repas, dans le fuseau du profil, n'est jamais après aujourd'hui
    private static func checkDay(_ day: LocalDate, user: User, now: Date) throws {
        guard day <= LocalDate(now, in: user.zone) else { throw MealsError.futureDay }
    }

    /// RG28 : grammes estimés par l'analyse photo, seulement pour une origine photo, de 0 à 5 000 g
    private static func estimatedG(_ item: LineInputDTO, origin: MealOrigin) throws -> Decimal? {
        guard let value = item.estimatedG else { return nil }
        guard origin == .photo else { throw MealsError.estimatedOnlyForPhoto }
        guard value >= 0, value <= 5000 else { throw MealsError.invalidEstimated }
        return value.rounded(scale: 2)
    }

    /// La saisie enregistrée d'une ligne, pour la comparer à celle du PUT (RG25)
    private static func storedQuantity(of item: MealItem) -> NutritionLines.Quantity {
        if let portionID = item.foodPortionID, let count = item.portionCount {
            return .units(portionID: portionID, count: count)
        }
        return .grams(item.quantityG)
    }

    /// Repas de l'utilisateur ; celui d'un autre répond 404 (RG09)
    private static func ownMeal(_ mealID: UUID, userID: UUID, lock: Bool, on db: any Database) async throws -> Meal {
        if lock {
            _ = try await (db as! any SQLDatabase).raw("""
                SELECT id_meal FROM meal WHERE id_meal = \(bind: mealID) AND id_user = \(bind: userID) FOR UPDATE
                """).first()
        }
        guard let meal = try await Meal.query(on: db)
            .filter(\.$id == mealID)
            .filter(\.$userID == userID)
            .first() else { throw MealsError.notFound }
        return meal
    }

    private static func response(_ meal: Meal, on db: any Database) async throws -> MealResponseDTO {
        let mealID = try meal.requireID()
        let items = try await itemsByMeal(where: "m.id_meal = \(bind: mealID)", on: db)
        return try response(meal, items: items[mealID] ?? [])
    }

    private static func response(_ meal: Meal, items: [MealItemResponseDTO]) throws -> MealResponseDTO {
        MealResponseDTO(id: try meal.requireID(), mealType: meal.mealType, eatenOn: meal.eatenOn, origin: meal.origin,
                        items: items, totals: items.map(\.values).total,
                        createdAt: meal.createdAt, updatedAt: meal.updatedAt)
    }

    /// Lignes des repas choisis par la condition (sur l'alias `m` de `meal`), avec le nom de l'aliment et le libellé de
    /// l'unité. Le schéma ne garde pas l'ordre de saisie : les lignes sont triées par nom d'aliment.
    private static func itemsByMeal(where condition: SQLQueryString, on db: any Database) async throws -> [UUID: [MealItemResponseDTO]] {
        let rows = try await (db as! any SQLDatabase).raw("""
            SELECT mi.id_meal, mi.id_meal_item, mi.id_food, mi.quantity_g, mi.id_food_portion, mi.portion_count,
                   mi.kcal, mi.protein_g, mi.carbs_g, mi.fat_g, mi.estimated_g,
                   f.ciqual_code, f.name_fr, f.name_en, f.is_archived, fp.label_fr AS portion_label_fr, fp.label_en AS portion_label_en
            FROM meal m
            JOIN meal_item mi ON mi.id_meal = m.id_meal
            JOIN food f ON f.id_food = mi.id_food
            LEFT JOIN food_portion fp ON fp.id_food_portion = mi.id_food_portion
            WHERE \(condition)
            ORDER BY f.name_fr, mi.id_meal_item
            """).all()
        var result: [UUID: [MealItemResponseDTO]] = [:]
        for row in rows {
            let item = MealItemResponseDTO(
                id: try row.decode(column: "id_meal_item", as: UUID.self),
                foodID: try row.decode(column: "id_food", as: UUID.self),
                ciqualCode: try row.decode(column: "ciqual_code", as: String?.self),
                foodNameFr: try row.decode(column: "name_fr", as: String.self),
                foodNameEn: try row.decode(column: "name_en", as: String?.self),
                foodIsArchived: try row.decode(column: "is_archived", as: Bool.self),
                quantityG: try row.decode(column: "quantity_g", as: Decimal.self),
                foodPortionID: try row.decode(column: "id_food_portion", as: UUID?.self),
                portionLabelFr: try row.decode(column: "portion_label_fr", as: String?.self),
                portionLabelEn: try row.decode(column: "portion_label_en", as: String?.self),
                portionCount: try row.decode(column: "portion_count", as: Decimal?.self),
                kcal: try row.decode(column: "kcal", as: Decimal.self),
                proteinG: try row.decode(column: "protein_g", as: Decimal.self),
                carbsG: try row.decode(column: "carbs_g", as: Decimal.self),
                fatG: try row.decode(column: "fat_g", as: Decimal.self),
                estimatedG: try row.decode(column: "estimated_g", as: Decimal?.self))
            result[try row.decode(column: "id_meal", as: UUID.self), default: []].append(item)
        }
        return result
    }
}
