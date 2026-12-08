import Foundation

#if DEBUG
// Données plausibles pour les faux dépôts et les aperçus : aliments de la base CIQUAL (valeurs de aliments.csv),
// unités de portions.csv, et la compatibilité vue par Zak (allergique aux arachides, sans porc).
enum FakeFoodCatalog {
    static let allergens: [Allergen] = [
        allergen("f1258d0d-f410-50f3-b5ee-931b4196064e", "gluten", "Céréales contenant du gluten", "Cereals containing gluten"),
        allergen("8df56e95-fadc-52ea-8b14-c428551b48b6", "crustaces", "Crustacés", "Crustaceans"),
        allergen("6f533ee4-c33e-5487-b5ca-84b3070fc3e6", "oeufs", "Œufs", "Eggs"),
        allergen("5a90edb7-d329-59a7-bd6c-41fe6b0c93df", "poisson", "Poissons", "Fish"),
        allergen("23f23c58-1f69-590b-a09f-1d1c36556b44", "arachides", "Arachides", "Peanuts"),
        allergen("2a952dbd-0abb-56b0-9b08-1f95cfa35b40", "soja", "Soja", "Soybeans"),
        allergen("cb621252-5426-5d66-9ea3-377eeff54ece", "lait", "Lait (y compris le lactose)", "Milk (including lactose)"),
        allergen("8f7395a0-7fc1-5481-b695-488638313a32", "fruits_a_coque", "Fruits à coque", "Nuts"),
        allergen("b55ae13f-5321-5032-b9f0-f891bad182f2", "celeri", "Céleri", "Celery"),
        allergen("13235122-3946-5875-a421-90db057f7ca4", "moutarde", "Moutarde", "Mustard"),
        allergen("fbf0633b-63a4-57b2-bb64-e1636af7d42e", "sesame", "Graines de sésame", "Sesame seeds"),
        allergen("a7e5a0b5-c066-558d-b66c-cb07a2d822eb", "sulfites", "Anhydride sulfureux et sulfites", "Sulphur dioxide and sulphites"),
        allergen("50d86340-913c-598d-87dd-87c03016a3f1", "lupin", "Lupin", "Lupin"),
        allergen("f6ddc92d-e05a-5dbf-b8f5-2024eb30a660", "mollusques", "Mollusques", "Molluscs"),
    ]

    // Quelques groupes de CIQUAL (codes et noms de la base), pour le formulaire d'aliment personnalisé.
    static let foodGroups: [FoodGroup] = [
        FoodGroup(id: UUID(uuidString: "6a000000-0000-4000-8000-000000000001")!, ciqualGroupCode: "01",
                  name: LocalizedName(fr: "entrées et plats composés", en: "starters and dishes")),
        FoodGroup(id: UUID(uuidString: "6a000000-0000-4000-8000-000000000002")!, ciqualGroupCode: "02",
                  name: LocalizedName(fr: "fruits, légumes, légumineuses et oléagineux", en: "fruits, vegetables, legumes and nuts")),
        FoodGroup(id: UUID(uuidString: "6a000000-0000-4000-8000-000000000003")!, ciqualGroupCode: "03",
                  name: LocalizedName(fr: "produits céréaliers", en: "cereal products")),
        FoodGroup(id: UUID(uuidString: "6a000000-0000-4000-8000-000000000004")!, ciqualGroupCode: "04",
                  name: LocalizedName(fr: "viandes, œufs, poissons et assimilés", en: "meat, egg and fish")),
    ]

    static let oatFlakes = food(
        "32140", "Flocons d'avoine", "Oat flakes", kcal: "369", protein: "11.4", carbs: "57.7", fat: "7.82",
        fiber: "11.2", allergens: ["gluten"],
        portions: [("1/3 de tasse US de flocons d'avoine", "1/3 US cup of oat flakes", "27")]
    )
    static let banana = food(
        "13005", "Banane, chair sans peau, crue", "Banana, flesh without skin, raw",
        kcal: "87.6", protein: "1.06", carbs: "19.7", fat: "0", fiber: "2.7",
        portions: [("1 banane moyenne", "1 medium banana", "118"), ("1 petite banane", "1 small banana", "101")]
    )
    static let semiSkimmedMilk = food(
        "19041", "Lait demi-écrémé, UHT", "Milk, semi-skimmed, UHT", kcal: "47.7", protein: "3.41", carbs: "5", fat: "1.56",
        allergens: ["lait"], animalProduct: true
    )
    static let wholemealSandwichBread = food(
        "7111", "Pain de mie complet, préemballé", "Sandwich loaf, wholemeal, prepacked",
        kcal: "257", protein: "8", carbs: "41.8", fat: "4.1", fiber: "7.3", alcohol: "0.82",
        allergens: ["gluten"], alcoholLabel: true, notices: [.containsAlcohol],
        portions: [("1 tranche de pain de mie complet", "1 slice of wholemeal sandwich bread", "32")]
    )
    static let chickenBreast = food(
        "36018", "Poulet, filet sans peau grillé/poêlé", "Chicken, breast, without skin, grilled/pan-fried",
        kcal: "141", protein: "30.1", carbs: "0", fat: "2", meat: true, animalProduct: true, notices: [.certificationUnknown],
        portions: [("1 filet de poulet (cuit)", "1 chicken breast fillet (cooked)", "86")]
    )
    static let cookedWhiteRice = food(
        "9104", "Riz blanc, cuit, sans sel ajouté", "Rice, white, cooked, no added salt",
        kcal: "155", protein: "3.31", carbs: "33.2", fat: "0.7", fiber: "1.4"
    )
    static let oliveOil = food(
        "17270", "Huile d'olive vierge extra", "Olive oil, extra virgin", kcal: "899", protein: "0.25", carbs: "0", fat: "99.9",
        portions: [("1 cuillère à soupe", "1 tablespoon", "13.5"), ("1 cuillère à café", "1 teaspoon", "4.5")]
    )
    static let rawEgg = food(
        "22000", "Oeuf cru", "Egg, raw", kcal: "140", protein: "12.8", carbs: "0.06", fat: "9.83",
        allergens: ["oeufs"], animalProduct: true,
        portions: [
            ("1 œuf moyen (calibre US « large »)", "1 medium egg (US large)", "50"),
            ("1 gros œuf (calibre US « extra large »)", "1 large egg (US extra large)", "56"),
        ]
    )
    static let peanutButter = food(
        "15202", "Beurre de cacahuète ou pâte d'arachide", "Peanut butter or peanut paste",
        kcal: "643", protein: "25.4", carbs: "17.3", fat: "51.4", fiber: "5", allergens: ["arachides"],
        conflicts: [CompatibilityConflict(kind: .allergen, code: "arachides")]
    )
    static let curedHam = food(
        "28800", "Jambon cru", "Cured ham", kcal: "239", protein: "25.9", carbs: "4.27", fat: "13.2",
        meat: true, pork: true, animalProduct: true,
        conflicts: [CompatibilityConflict(kind: .pork, code: "no_pork")]
    )
    // Aliment personnalisé de Zak : sans étiquettes vérifiées, il n'est jamais « compatible » (RG21).
    static let proteinPancakes = FoodDetail(
        id: UUID(uuidString: "f00d0000-0000-4000-8000-c05700000001")!,
        ciqualCode: nil,
        name: LocalizedName(fr: "Pancakes protéinés maison", en: nil),
        per100g: NutritionTotals(kcal: 220, proteinG: 18, carbsG: 25, fatG: 5),
        fiber100g: nil,
        alcohol100g: nil,
        containsMeat: false,
        containsPork: false,
        containsAnimalProduct: false,
        containsAlcohol: false,
        labelsVerified: false,
        isArchived: false,
        isCustom: true,
        foodGroup: nil,
        allergens: [],
        portions: [],
        compatibility: Compatibility(status: .unverified, conflicts: [], notices: [.labelsNotVerified]),
        createdAt: createdAt
    )

    static let foods: [FoodDetail] = [
        oatFlakes, banana, semiSkimmedMilk, wholemealSandwichBread, chickenBreast, cookedWhiteRice,
        oliveOil, rawEgg, peanutButter, curedHam, proteinPancakes,
    ]

    // Objectif de Zak (2 440 kcal, macros 92 / 293 / 100 g), en vigueur depuis un mois.
    static func calorieTarget(today: LocalDate) -> DayCalorieTarget {
        DayCalorieTarget(kcal: 2440, proteinG: 92, carbsG: 293, fatG: 100, mode: .computed, effectiveFrom: today.adding(days: -30))
    }

    private static let createdAt = Date(timeIntervalSince1970: 1_796_000_000)

    private static func decimal(_ text: String) -> Decimal {
        Decimal(string: text, locale: Locale(identifier: "en_US_POSIX"))!
    }

    private static func allergen(_ id: String, _ code: String, _ nameFr: String, _ nameEn: String) -> Allergen {
        Allergen(id: UUID(uuidString: id)!, code: code, name: LocalizedName(fr: nameFr, en: nameEn))
    }

    // Les identifiants reprennent le code CIQUAL, pour rester stables d'un lancement à l'autre.
    private static func food(
        _ ciqualCode: String,
        _ nameFr: String,
        _ nameEn: String,
        kcal: String,
        protein: String,
        carbs: String,
        fat: String,
        fiber: String? = nil,
        alcohol: String? = nil,
        allergens allergenCodes: [String] = [],
        meat: Bool = false,
        pork: Bool = false,
        animalProduct: Bool = false,
        alcoholLabel: Bool = false,
        conflicts: [CompatibilityConflict] = [],
        notices: [CompatibilityNotice] = [],
        portions: [(fr: String, en: String, grams: String)] = []
    ) -> FoodDetail {
        let code = String(repeating: "0", count: 6 - ciqualCode.count) + ciqualCode
        let foodAllergens = allergenCodes.compactMap { code in allergens.first { $0.code == code } }
        return FoodDetail(
            id: UUID(uuidString: "f00d0000-0000-4000-8000-000000\(code)")!,
            ciqualCode: ciqualCode,
            name: LocalizedName(fr: nameFr, en: nameEn),
            per100g: NutritionTotals(kcal: decimal(kcal), proteinG: decimal(protein), carbsG: decimal(carbs), fatG: decimal(fat)),
            fiber100g: fiber.map(decimal),
            alcohol100g: alcohol.map(decimal),
            containsMeat: meat,
            containsPork: pork,
            containsAnimalProduct: animalProduct,
            containsAlcohol: alcoholLabel,
            labelsVerified: true,
            isArchived: false,
            isCustom: false,
            foodGroup: nil,
            allergens: foodAllergens,
            portions: portions.enumerated().map { index, portion in
                FoodPortion(
                    id: UUID(uuidString: "90470000-0000-4000-8000-\(code)\(String(format: "%06d", index + 1))")!,
                    label: LocalizedName(fr: portion.fr, en: portion.en),
                    grams: decimal(portion.grams),
                    provenance: "USDA SR Legacy"
                )
            },
            compatibility: Compatibility(
                status: conflicts.isEmpty ? .compatible : .incompatible,
                conflicts: conflicts,
                notices: notices
            ),
            createdAt: createdAt
        )
    }
}

extension FoodDetail {
    // Le résultat de recherche correspondant, comme le renverrait l'API.
    var summary: FoodSummary {
        FoodSummary(
            id: id,
            ciqualCode: ciqualCode,
            name: name,
            per100g: per100g,
            foodGroupID: foodGroup?.id,
            isCustom: isCustom,
            isArchived: isArchived,
            compatibility: compatibility
        )
    }
}
#endif
