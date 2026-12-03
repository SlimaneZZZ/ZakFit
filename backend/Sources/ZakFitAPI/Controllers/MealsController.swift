import Fluent
import Foundation
import Vapor

/// /appios/meals : repas de l'utilisateur, valeurs calculées et figées par l'API (UC14 à UC19)
struct MealsController: RouteCollection {
    func boot(routes: any RoutesBuilder) throws {
        let meals = routes.grouped("meals")
        meals.get(use: index)
        meals.post(use: create)
        meals.get(":mealID", use: show)
        meals.put(":mealID", use: update)
        meals.delete(":mealID", use: delete)
    }

    // MARK: - Fonctions appios seules

    /// UC18, US15, RG23, RG26. Soit `date`, soit `from` et `to` (366 jours au plus) ; sinon le jour courant.
    @Sendable
    func index(req: Request) async throws -> MealDaysResponseDTO {
        let user = try req.auth.require(User.self)
        let date = try req.queryLocalDate("date")
        let from = try req.queryLocalDate("from")
        let to = try req.queryLocalDate("to")
        let range: (LocalDate, LocalDate)
        switch (date, from, to) {
        case (let day?, nil, nil):
            range = (day, day)
        case (nil, let start?, let end?):
            guard start <= end else { throw MealsError.rangeOrder }
            // 366 jours au plus, bornes comprises
            guard start.days(to: end) < 366 else { throw MealsError.rangeTooLong }
            range = (start, end)
        case (nil, nil, nil):
            let today = LocalDate(req.application.clock.now(), in: user.zone)
            range = (today, today)
        case (.some, _, _):
            throw MealsError.dateWithRange
        default:
            throw MealsError.incompleteRange
        }
        var mealType: MealType?
        if let raw = req.queryText("mealType") {
            guard let value = MealType(rawValue: raw) else { throw RequestError.invalidMealType }
            mealType = value
        }
        let minKcal = try req.queryDecimal("minKcal")
        let maxKcal = try req.queryDecimal("maxKcal")
        if let minKcal, let maxKcal, minKcal > maxKcal { throw MealsError.kcalFilterOrder }
        let filter = MealFilter(from: range.0, to: range.1, mealType: mealType, minKcal: minKcal, maxKcal: maxKcal)
        return try await MealService.list(filter, user: user, on: req.db)
    }

    /// UC14, UC15, UC16, RG23, RG24, RG25, RG27, RG28. L'API ignore toute valeur nutritionnelle envoyée.
    @Sendable
    func create(req: Request) async throws -> Response {
        let user = try req.auth.require(User.self)
        let dto = try req.content.decode(CreateMealDTO.self)
        let meal = try await MealService.create(dto, user: user, now: req.application.clock.now(), on: req.db)
        return try await meal.encodeResponse(status: .created, for: req)
    }

    /// UC18, UC19, RG09, RG26
    @Sendable
    func show(req: Request) async throws -> MealResponseDTO {
        let user = try req.auth.require(User.self)
        return try await MealService.show(mealID: try req.uuidParameter("mealID"), user: user, on: req.db)
    }

    /// UC19, US16, RG22 à RG26. Remplace le type, le jour et la liste complète des lignes.
    @Sendable
    func update(req: Request) async throws -> MealResponseDTO {
        let user = try req.auth.require(User.self)
        let mealID = try req.uuidParameter("mealID")
        let dto = try req.content.decode(UpdateMealDTO.self)
        return try await MealService.update(mealID: mealID, dto, user: user, now: req.application.clock.now(), on: req.db)
    }

    /// UC19, US16, RG09. La confirmation est faite par l'app.
    @Sendable
    func delete(req: Request) async throws -> HTTPStatus {
        let user = try req.auth.require(User.self)
        try await MealService.delete(mealID: try req.uuidParameter("mealID"), user: user, on: req.db)
        return .noContent
    }
}
