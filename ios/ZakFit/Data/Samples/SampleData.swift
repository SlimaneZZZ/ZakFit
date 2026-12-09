import Foundation

// Données d'exemple de la visite sans compte (cas « Découvrir l'app »). Compilées aussi en Release, à part des faux
// de test (Data/Fakes, DEBUG seulement) : aucun lien entre les deux.
//
// Une seule source pour tous les onglets : Aujourd'hui, Repas, Activités, Objectifs et Historique lisent les mêmes
// repas, la même cible et les mêmes séances, donc leurs chiffres concordent. Les dates suivent l'horloge (aujourd'hui
// et les six jours d'avant), jamais en dur ; les identifiants sont fixes, pour qu'un écran relu retrouve ses lignes.
// Les valeurs des aliments sont celles de la table CIQUAL (pour 100 g).
struct SampleData: Sendable {
    let now: Date
    let timeZone: TimeZone
    let today: LocalDate

    init(now: Date, timeZone: TimeZone) {
        self.now = now
        self.timeZone = timeZone
        today = LocalDate(now, in: timeZone)
    }

    // MARK: Compte d'exemple

    // Profil de la visite : il n'existe pas dans l'API et n'est jamais affiché (réglages du compte masqués).
    static func profile(timeZone: TimeZone) -> UserProfile {
        UserProfile(
            id: SampleID.make(0x0001),
            firstName: "Alex",
            lastName: "Exemple",
            email: "exemple@zakfit.invalid",
            role: .user,
            status: .active,
            timeZone: timeZone.identifier,
            healthConsentActive: true,
            calorieGoalDefined: true
        )
    }

    // MARK: Objectif calorique

    // Objectif saisi de 2 200 kcal, en place depuis 30 jours : la même cible pour chaque jour de la semaine.
    static let targetKcal = 2200
    static let targetProteinG = 110
    static let targetCarbsG = 250
    static let targetFatG = 75

    var calorieGoal: CalorieGoal {
        CalorieGoal(
            mode: .manual,
            manualKcal: Self.targetKcal,
            effectiveKcal: Self.targetKcal,
            computation: nil,
            proteinG: Self.targetProteinG,
            carbsG: Self.targetCarbsG,
            fatG: Self.targetFatG,
            warnings: []
        )
    }

    var goalStart: LocalDate { today.adding(days: -30) }

    // Cible d'un jour (RG52) : celle de l'objectif, à partir de sa date d'effet.
    func target(on date: LocalDate) -> DayCalorieTarget? {
        guard date >= goalStart, date <= today else { return nil }
        return DayCalorieTarget(
            kcal: Self.targetKcal,
            proteinG: Self.targetProteinG,
            carbsG: Self.targetCarbsG,
            fatG: Self.targetFatG,
            mode: .manual,
            effectiveFrom: goalStart
        )
    }

    // MARK: Repas

    // Nombre de jours remplis : aujourd'hui et les six jours d'avant.
    static let loggedDays = 7
    // Quantités de chaque jour, d'aujourd'hui (1) au plus ancien : certains jours dépassent la cible, d'autres non.
    private static let dayFactors: [Decimal] = ["1", "0.97", "1.08", "0.9", "1.12", "0.99", "0.88"].map { Decimal(string: $0)! }

    // Les repas d'un jour, dans l'ordre de la journée. Vide hors de la semaine d'exemple.
    func meals(on date: LocalDate) -> [Meal] {
        let offset = date.days(to: today)
        guard (0..<Self.loggedDays).contains(offset) else { return [] }
        let factor = Self.dayFactors[offset]
        let createdAt = date.noon(in: timeZone)
        return Self.menu.enumerated().map { mealIndex, entry in
            let (mealType, portions) = entry
            let lines = portions.enumerated().map { lineIndex, portion in
                let grams = offset == 0 ? portion.grams : (portion.grams * factor).rounded(scale: 0)
                return MealLine(
                    id: SampleID.make(0x3000 + offset * 100 + mealIndex * 10 + lineIndex),
                    foodID: portion.food.id,
                    ciqualCode: portion.food.ciqualCode,
                    foodName: portion.food.name,
                    foodIsArchived: false,
                    quantityG: grams,
                    portion: nil,
                    values: portion.food.per100g.line(grams: grams),
                    estimatedG: nil
                )
            }
            return Meal(
                id: SampleID.make(0x2000 + offset * 10 + mealIndex),
                mealType: mealType,
                eatenOn: date,
                origin: .manual,
                lines: lines,
                totals: lines.map(\.values).total,
                createdAt: createdAt,
                updatedAt: createdAt
            )
        }
    }

    // Le jour de l'écran Repas : ses repas, leur total et la cible du jour.
    func mealDay(on date: LocalDate) -> MealDay {
        let meals = meals(on: date)
        return MealDay(date: date, meals: meals, consumed: meals.map(\.totals).total, calorieTarget: target(on: date))
    }

    // MARK: Séances

    // Poids de la pesée d'exemple, qui sert aussi à estimer les kcal de la marche.
    static let weightKg = Decimal(string: "72.4")!

    // Deux séances : une marche aujourd'hui (kcal estimées), une course il y a deux jours (kcal saisies).
    var activities: [Activity] {
        let walkingStart = min(at(hour: 7, minute: 30, on: today), now)
        let walkingKcal = SampleCatalog.netKcal(met: SampleCatalog.walking.met, weightKg: Self.weightKg, minutes: 40)
        return [
            activity(number: 1, type: SampleCatalog.walking, category: SampleCatalog.walkingCategory, start: walkingStart,
                     minutes: 40, kcal: walkingKcal, status: .estimated),
            activity(number: 2, type: SampleCatalog.running, category: SampleCatalog.cardioCategory,
                     start: at(hour: 18, minute: 15, on: today.adding(days: -2)), minutes: 30, kcal: 320, status: .entered),
        ]
    }

    private func activity(
        number: Int,
        type: ActivityType,
        category: ActivityCategory,
        start: Date,
        minutes: Int,
        kcal: Decimal,
        status: KcalStatus
    ) -> Activity {
        Activity(
            id: SampleID.make(0x4000 + number),
            performedAt: start,
            performedOn: LocalDate(start, in: timeZone),
            durationMin: minutes,
            kcal: kcal,
            kcalStatus: status,
            source: .manual,
            healthUUID: nil,
            typeID: type.id,
            typeName: type.name,
            categoryID: category.id,
            categoryCode: category.code
        )
    }

    // MARK: Objectifs d'activité

    // Deux objectifs hebdomadaires, pour toutes les catégories : 150 minutes et 3 séances.
    var activityGoals: [ActivityGoal] {
        [
            ActivityGoal(id: SampleID.make(0x5001), metric: .minutes, period: .week, categoryID: nil, categoryCode: nil,
                         targetValue: 150, validFrom: goalStart, validTo: nil),
            ActivityGoal(id: SampleID.make(0x5002), metric: .sessions, period: .week, categoryID: nil, categoryCode: nil,
                         targetValue: 3, validFrom: goalStart, validTo: nil),
        ]
    }

    // Progression d'un objectif sur la semaine ISO d'aujourd'hui (RG37), comme le tableau de bord de l'API.
    func progress(of goal: ActivityGoal) -> DashboardActivityGoal {
        let monday = today.isoWeekMonday
        let range: ClosedRange<LocalDate> = goal.period == .week ? monday...monday.adding(days: 6) : today...today
        let sessions = activities.filter {
            range.contains($0.performedOn) && $0.performedOn <= today && (goal.categoryID == nil || $0.categoryID == goal.categoryID)
        }
        let achieved: Decimal = switch (goal.metric, goal.period) {
        case (.minutes, _): Decimal(sessions.map(\.durationMin).reduce(0, +))
        case (.sessions, _): Decimal(sessions.count)
        case (.kcal, .session): sessions.compactMap(\.kcal).max() ?? 0
        case (.kcal, _): sessions.compactMap(\.kcal).reduce(0, +)
        }
        return DashboardActivityGoal(
            id: goal.id,
            metric: goal.metric,
            period: goal.period,
            categoryID: goal.categoryID,
            targetValue: goal.targetValue,
            periodStart: range.lowerBound,
            periodEnd: range.upperBound,
            achievedValue: achieved,
            percent: (achieved * 100 / Decimal(goal.targetValue)).rounded(scale: 1),
            reached: achieved >= Decimal(goal.targetValue)
        )
    }

    // MARK: Pesée

    // Une pesée, hier.
    var weighIns: [WeighIn] {
        [WeighIn(id: SampleID.make(0x6001), weighedOn: today.adding(days: -1), weightKg: Self.weightKg, source: .manual, healthUUID: nil)]
    }

    // MARK: Outils

    private func at(hour: Int, minute: Int, on date: LocalDate) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let components = DateComponents(year: date.year, month: date.month, day: date.day, hour: hour, minute: minute)
        return calendar.date(from: components) ?? date.noon(in: timeZone)
    }

    private struct Portion {
        let food: SampleFood
        let grams: Decimal
    }

    // Menu d'aujourd'hui ; les autres jours en reprennent les quantités, multipliées par leur facteur.
    private static let menu: [(MealType, [Portion])] = [
        (.breakfast, [
            Portion(food: SampleCatalog.oatFlakes, grams: 60),
            Portion(food: SampleCatalog.semiSkimmedMilk, grams: 250),
            Portion(food: SampleCatalog.banana, grams: 118),
        ]),
        (.lunch, [
            Portion(food: SampleCatalog.chickenBreast, grams: 150),
            Portion(food: SampleCatalog.cookedWhiteRice, grams: 250),
            Portion(food: SampleCatalog.oliveOil, grams: 10),
        ]),
        (.dinner, [
            Portion(food: SampleCatalog.egg, grams: 100),
            Portion(food: SampleCatalog.curedHam, grams: 40),
            Portion(food: SampleCatalog.cookedWhiteRice, grams: 150),
            Portion(food: SampleCatalog.oliveOil, grams: 10),
            Portion(food: SampleCatalog.wholemealBread, grams: 32),
        ]),
        (.snack, [
            Portion(food: SampleCatalog.wholemealBread, grams: 64),
            Portion(food: SampleCatalog.peanutButter, grams: 20),
        ]),
    ]
}

// Aliment d'exemple : de quoi remplir une ligne de repas.
struct SampleFood: Sendable {
    let id: UUID
    let ciqualCode: String
    let name: LocalizedName
    let per100g: NutritionTotals
}

// Petit référentiel d'exemple : aliments CIQUAL et types d'activité du Compendium 2024, avec leurs illustrations.
enum SampleCatalog {
    static let oatFlakes = food(1, "32140", "Flocons d'avoine", "Oat flakes", "369", "11.4", "57.7", "7.82")
    static let semiSkimmedMilk = food(2, "19041", "Lait demi-écrémé, UHT", "Milk, semi-skimmed, UHT", "47.7", "3.41", "5", "1.56")
    static let banana = food(3, "13005", "Banane, chair sans peau, crue", "Banana, flesh without skin, raw", "87.6", "1.06", "19.7", "0")
    static let chickenBreast = food(4, "36018", "Poulet, filet sans peau grillé/poêlé", "Chicken, breast, without skin, grilled/pan-fried", "141", "30.1", "0", "2")
    static let cookedWhiteRice = food(5, "9104", "Riz blanc, cuit, sans sel ajouté", "Rice, white, cooked, no added salt", "155", "3.31", "33.2", "0.7")
    static let oliveOil = food(6, "17270", "Huile d'olive vierge extra", "Olive oil, extra virgin", "899", "0.25", "0", "99.9")
    static let egg = food(7, "22000", "Oeuf cru", "Egg, raw", "140", "12.8", "0.06", "9.83")
    static let curedHam = food(8, "28800", "Jambon cru", "Cured ham", "239", "25.9", "4.27", "13.2")
    static let wholemealBread = food(9, "7111", "Pain de mie complet, préemballé", "Sandwich loaf, wholemeal, prepacked", "257", "8", "41.8", "4.1")
    static let peanutButter = food(10, "15202", "Beurre de cacahuète ou pâte d'arachide", "Peanut butter or peanut paste", "643", "25.4", "17.3", "51.4")

    static let walkingCategoryID = SampleID.make(0x7001)
    static let cardioCategoryID = SampleID.make(0x7002)

    static let walking = ActivityType(
        id: SampleID.make(0x7101),
        compendiumCode: "17190",
        name: LocalizedName(fr: "Marche modérée", en: "Walking, moderate pace"),
        met: Decimal(string: "3.5")!,
        difficulty: .moderate,
        categoryID: walkingCategoryID
    )
    static let running = ActivityType(
        id: SampleID.make(0x7102),
        compendiumCode: "12050",
        name: LocalizedName(fr: "Course modérée (~10 km/h)", en: "Running, moderate (~10 km/h)"),
        met: Decimal(string: "9.3")!,
        difficulty: .hard,
        categoryID: cardioCategoryID
    )

    static let walkingCategory = ActivityCategory(
        id: walkingCategoryID, code: "walking", name: LocalizedName(fr: "Marche", en: "Walking"), types: [walking]
    )
    static let cardioCategory = ActivityCategory(
        id: cardioCategoryID, code: "cardio", name: LocalizedName(fr: "Cardio", en: "Cardio"), types: [running]
    )
    static let categories = [cardioCategory, walkingCategory]

    // Dépense par MET net (02-formules §6) : (MET − 1) × poids × durée en heures, à 0,01 près.
    static func netKcal(met: Decimal, weightKg: Decimal, minutes: Int) -> Decimal {
        ((met - 1) * weightKg * Decimal(minutes) / 60).rounded(scale: 2)
    }

    private static func food(
        _ number: Int, _ ciqualCode: String, _ nameFr: String, _ nameEn: String,
        _ kcal: String, _ protein: String, _ carbs: String, _ fat: String
    ) -> SampleFood {
        // Valeurs écrites en texte : un littéral décimal passerait par Double et perdrait sa précision.
        func decimal(_ text: String) -> Decimal { Decimal(string: text)! }
        return SampleFood(
            id: SampleID.make(0x1000 + number),
            ciqualCode: ciqualCode,
            name: LocalizedName(fr: nameFr, en: nameEn),
            per100g: NutritionTotals(kcal: decimal(kcal), proteinG: decimal(protein), carbsG: decimal(carbs), fatG: decimal(fat))
        )
    }
}

// Identifiants fixes des données d'exemple, reconnaissables à leur début « 5A3D1E00- ».
enum SampleID {
    static func make(_ number: Int) -> UUID {
        UUID(uuidString: String(format: "5A3D1E00-0000-4000-8000-%012X", number))!
    }
}
