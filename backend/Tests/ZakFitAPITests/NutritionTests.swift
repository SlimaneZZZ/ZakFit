import Fluent
import Foundation
import NIOCore
import SQLKit
import Testing
import Vapor
import VaporTesting
@testable import ZakFitAPI

// Tests du lot « nutrition » (contrat memoire-claude/a-faire/contrat-nutrition-activites-2026-12-03.md) :
// référentiels, aliments, repas et favoris. Ils font partie de la suite « Socle avec base de test ».
extension ZakFitAPITests {
    /// Aliments et unités de base (02-referentiels.sql), avec leurs valeurs pour 100 g
    enum Ref {
        /// 204 kcal, 28,9 g de protéines, 0 g de glucides, 9,88 g de lipides
        static let chicken = UUID(uuidString: "1574251b-58e4-5550-8303-43da54e6be07")!
        /// 155 kcal, 3,31 g, 33,2 g, 0,7 g
        static let rice = UUID(uuidString: "bb59e421-6784-57cb-9c15-ad0de0d7b5d5")!
        /// 140 kcal, 12,8 g, 0,06 g, 9,83 g ; allergène œufs
        static let egg = UUID(uuidString: "f3341a55-848d-579a-babf-d98c9f06b7e5")!
        /// 1 œuf moyen = 50 g
        static let eggPortion = UUID(uuidString: "8d3ebf82-ebe3-5afd-96cb-8d72a4300c5b")!
        /// 87,6 kcal, 1,06 g, 19,7 g, 0 g
        static let banana = UUID(uuidString: "3b638026-41f1-5f4c-96b9-4dfd5b160d80")!
        /// 1 banane moyenne = 118 g
        static let bananaPortion = UUID(uuidString: "08fb68d6-ac22-5f35-882f-0ca771e0654d")!
        /// Porc, côte grillée : viande de porc
        static let porkChop = UUID(uuidString: "afde041a-266f-5d8e-a274-bb8249315a2f")!
        /// Groupe CIQUAL 04 « viandes, oeufs, poissons »
        static let meatGroup = UUID(uuidString: "9a39fb58-750f-59af-99e1-b84de0262213")!
    }

    func dec(_ text: String) -> Decimal { Decimal(string: text)! }

    /// Une requête de l'app, avec le jeton du compte ; le corps est du JSON
    func call(_ app: Application, _ method: HTTPMethod, _ path: String, _ body: String? = nil,
              token t: String) async throws -> TestingHTTPResponse {
        var result: TestingHTTPResponse?
        try await app.testing().test(method, path, beforeRequest: { req in
            if let body {
                json(&req, body, token: t)
            } else {
                req.headers.bearerAuthorization = .init(token: t)
            }
        }, afterResponse: { result = $0 })
        return try #require(result)
    }

    /// Consentement santé, puis profil de santé (régimes et allergènes) par l'API
    func grantProfile(_ app: Application, token t: String, _ profile: String) async throws {
        #expect(try await call(app, .POST, "appios/health-consents", #"{"textVersion":"2026-11-v1","accepted":true}"#, token: t).status == .created)
        #expect(try await call(app, .PATCH, "appios/health-profile", profile, token: t).status == .ok)
    }

    func allergenID(_ app: Application, _ code: String) async throws -> UUID {
        try #require(try await (app.db as! any SQLDatabase).raw("SELECT id_allergen FROM allergen WHERE code = \(bind: code)")
            .first()?.decode(column: "id_allergen", as: UUID.self))
    }

    func totals(_ kcal: String, _ protein: String, _ carbs: String, _ fat: String) -> NutritionTotalsDTO {
        NutritionTotalsDTO(kcal: dec(kcal), proteinG: dec(protein), carbsG: dec(carbs), fatG: dec(fat))
    }

    /// Corps JSON d'un aliment personnalisé ; `extra` complète ou remplace des champs
    func customFood(_ name: String, kcal: String, protein: String, carbs: String, fat: String, extra: String = "") -> String {
        #"{"nameFr":"\#(name)","kcal100g":\#(kcal),"protein100g":\#(protein),"carbs100g":\#(carbs),"fat100g":\#(fat)\#(extra)}"#
    }

    // MARK: - Référentiels et recherche

    @Test("Référentiels et recherche : tri, pagination, casse et accents ignorés, paramètres contrôlés")
    func nutritionReferenceAndSearch() async throws {
        try await withAuthApp { app in
            let t = try token(app, for: try await makeUser(app, email: "r@example.com"))

            let allergens = try await call(app, .GET, "appios/allergens", token: t).content.decode([AllergenResponseDTO].self)
            #expect(allergens.count == 14)
            #expect(allergens.first?.nameFr == "Anhydride sulfureux et sulfites")
            let groups = try await call(app, .GET, "appios/food-groups", token: t).content.decode([FoodGroupResponseDTO].self)
            #expect(groups.map(\.ciqualGroupCode) == ["01", "02", "03", "04", "05", "06", "07", "08", "09", "10"])

            // Sans texte : ordre alphabétique, 10 par page, total des 302 aliments de base
            let first = try await call(app, .GET, "appios/foods", token: t).content.decode(PageDTO<FoodSummaryDTO>.self)
            #expect(first.items.count == 10 && first.metadata.total == 302 && first.metadata.page == 1 && first.metadata.per == 10)
            let page2 = try await call(app, .GET, "appios/foods?page=2&per=10", token: t).content.decode(PageDTO<FoodSummaryDTO>.self)
            #expect(Set(page2.items.map(\.id)).isDisjoint(with: first.items.map(\.id)))

            // Ni la casse ni les accents : « ROTIE » trouve « rôties » ; les noms qui commencent par le texte d'abord
            let roast = try await call(app, .GET, "appios/foods?search=ROTIE&per=100", token: t).content.decode(PageDTO<FoodSummaryDTO>.self)
            #expect(roast.items.contains { $0.id == Ref.chicken })
            let poulet = try await call(app, .GET, "appios/foods?search=poulet&per=100", token: t).content.decode(PageDTO<FoodSummaryDTO>.self)
            let startsWith = poulet.items.map { $0.nameFr.lowercased().hasPrefix("poulet") }
            #expect(startsWith.first == true)
            #expect(startsWith == startsWith.sorted { $0 && !$1 })
            let chicken = try #require(poulet.items.first { $0.id == Ref.chicken })
            #expect(chicken.kcal100g == 204 && chicken.protein100g == dec("28.9") && chicken.fat100g == dec("9.88"))
            #expect(chicken.foodGroupID == Ref.meatGroup && !chicken.isCustom && !chicken.isArchived)
            // Sans profil de santé : un aliment vérifié est compatible, sans conflit
            #expect(chicken.compatibility == CompatibilityDTO(status: .compatible, conflicts: [], notices: []))
            // Un joker de LIKE est cherché tel quel
            #expect(try await call(app, .GET, "appios/foods?search=%25%25", token: t).content.decode(PageDTO<FoodSummaryDTO>.self).metadata.total == 0)
            // Langue anglaise : « chicken » commence le nom anglais
            let english = try await call(app, .GET, "appios/foods?search=chicken&lang=en&per=100", token: t).content.decode(PageDTO<FoodSummaryDTO>.self)
            #expect(english.items.first?.nameEn?.lowercased().hasPrefix("chicken") == true)
            let group = try await call(app, .GET, "appios/foods?foodGroupID=\(Ref.meatGroup)&per=100", token: t).content.decode(PageDTO<FoodSummaryDTO>.self)
            #expect(group.items.allSatisfy { $0.foodGroupID == Ref.meatGroup } && group.metadata.total > 0)

            for bad in ["search=p", "per=101", "per=0", "page=0", "lang=de", "includeIncompatible=oui", "foodGroupID=abc"] {
                let res = try await call(app, .GET, "appios/foods?\(bad)", token: t)
                #expect(res.status == .badRequest, "\(bad)")
            }
            #expect(try await call(app, .GET, "appios/foods/pas-un-uuid", token: t).status == .badRequest)
        }
    }

    // MARK: - Aliments personnalisés (RG18, RG21)

    @Test("Aliment personnalisé : contrôles RG18 et RG21, unités, modification et aliment de base protégé")
    func nutritionCustomFoodRules() async throws {
        try await withAuthApp { app in
            let t = try token(app, for: try await makeUser(app, email: "f@example.com"))
            let eggs = try await allergenID(app, "oeufs")
            func create(_ body: String) async throws -> TestingHTTPResponse {
                try await call(app, .POST, "appios/foods", body, token: t)
            }

            // RG18 : le poulet rôti (165 kcal, 31 g de protéines, 3,6 g de lipides, 156,4 kcal calculées) est accepté
            let roast = try await create(customFood("Poulet rôti maison", kcal: "165", protein: "31", carbs: "0", fat: "3.6",
                                                    extra: #","containsMeat":true,"containsAnimalProduct":true,"labelsVerified":true"#))
            #expect(roast.status == .created)
            // 50 kcal déclarées avec 30 g de lipides (270 kcal calculées) : refusé
            let fat = try await create(customFood("Faux allégé", kcal: "50", protein: "0", carbs: "0", fat: "30"))
            #expect(fat.status == .badRequest)
            #expect(reason(fat).contains("trop loin"))
            // Le vin rouge passe grâce au terme 7 × alcool, et seulement grâce à lui
            let wine = #","alcohol100g":10.8,"containsAlcohol":true"#
            #expect(try await create(customFood("Vin rouge maison", kcal: "75.7", protein: "0.16", carbs: "0", fat: "0", extra: wine)).status == .created)
            #expect(try await create(customFood("Vin sans alcool déclaré", kcal: "75.7", protein: "0.16", carbs: "0", fat: "0")).status == .badRequest)
            // RG21 : alcool de 0,5 g ou plus sans l'étiquette, porc sans viande, viande sans produit animal
            #expect(try await create(customFood("Vin", kcal: "75.7", protein: "0.16", carbs: "0", fat: "0", extra: #","alcohol100g":10.8"#)).status == .badRequest)
            #expect(try await create(customFood("Porc", kcal: "165", protein: "31", carbs: "0", fat: "3.6", extra: #","containsPork":true,"containsAnimalProduct":true"#)).status == .badRequest)
            #expect(try await create(customFood("Viande", kcal: "165", protein: "31", carbs: "0", fat: "3.6", extra: #","containsMeat":true"#)).status == .badRequest)
            // Bornes : énergie, macros, somme de 100 g au plus, nom
            #expect(try await create(customFood("Trop", kcal: "901", protein: "0", carbs: "100", fat: "56")).status == .badRequest)
            #expect(try await create(customFood("Somme", kcal: "644", protein: "50", carbs: "50", fat: "1")).status == .badRequest)
            #expect(try await create(customFood("Négatif", kcal: "0", protein: "-1", carbs: "0", fat: "0")).status == .badRequest)
            #expect(try await create(customFood("   ", kcal: "0", protein: "0", carbs: "0", fat: "0")).status == .badRequest)
            #expect(try await create(customFood("Groupe", kcal: "0", protein: "0", carbs: "0", fat: "0", extra: #","foodGroupID":"\#(UUID())""#)).status == .notFound)
            #expect(try await create(customFood("Allergène", kcal: "0", protein: "0", carbs: "0", fat: "0", extra: #","allergenIDs":["\#(UUID())"]"#)).status == .notFound)
            #expect(try await create(customFood("Doublon", kcal: "0", protein: "0", carbs: "0", fat: "0", extra: #","allergenIDs":["\#(eggs)","\#(eggs)"]"#)).status == .badRequest)
            #expect(try await create(customFood("Unité", kcal: "0", protein: "0", carbs: "0", fat: "0", extra: #","portions":[{"labelFr":"1 bol","grams":0}]"#)).status == .badRequest)

            // Création complète : unités (labelEn vide reprend labelFr), allergènes, groupe ; étiquettes non vérifiées par défaut
            let galette = try await create(customFood("  Galette de sarrasin maison ", kcal: "180", protein: "6.5", carbs: "33", fat: "2.2", extra: #"""
                ,"fiber100g":3.1,"foodGroupID":"2ee768c1-2b62-5634-b241-b5265b09618f","containsAnimalProduct":true,
                "allergenIDs":["\#(eggs)"],"portions":[{"labelFr":"1 galette","labelEn":null,"grams":60},{"labelFr":"1 grande galette","labelEn":"1 large crepe","grams":90}]
                """#))
            #expect(galette.status == .created)
            let detail = try galette.content.decode(FoodDetailResponseDTO.self)
            #expect(detail.nameFr == "Galette de sarrasin maison" && detail.nameEn == nil && detail.ciqualCode == nil)
            #expect(detail.isCustom && !detail.isArchived && !detail.labelsVerified && detail.fiber100g == dec("3.1") && detail.alcohol100g == nil)
            #expect(detail.foodGroup?.ciqualGroupCode == "03")
            #expect(detail.allergens.map(\.code) == ["oeufs"])
            #expect(detail.portions.map(\.labelEn) == ["1 galette", "1 large crepe"] && detail.portions.map(\.grams) == [60, 90])
            #expect(detail.createdAt == Self.now)
            // Étiquettes non vérifiées : jamais compatible, même sans profil
            #expect(detail.compatibility.status == .unverified && detail.compatibility.notices == [.labelsNotVerified])
            // Les champs vides sont présents à null (contrat)
            for key in [#""nameEn":null"#, #""ciqualCode":null"#, #""alcohol100g":null"#, #""provenance":null"#] {
                #expect(galette.body.string.contains(key), "\(key)")
            }

            // Modification : champs absents inchangés, contrôles sur l'état final, null refusé sur un champ obligatoire
            let path = "appios/foods/\(detail.id)"
            #expect(try await call(app, .PATCH, path, "{}", token: t).status == .badRequest)
            #expect(try await call(app, .PATCH, path, #"{"kcal100g":null}"#, token: t).status == .badRequest)
            #expect(try await call(app, .PATCH, path, #"{"fat100g":30}"#, token: t).status == .badRequest)       // 434,2 kcal calculées
            let patched = try await call(app, .PATCH, path, #"{"kcal100g":175,"fat100g":1.8,"nameEn":"Buckwheat crepe","allergenIDs":[],"labelsVerified":true}"#, token: t)
            #expect(patched.status == .ok)
            let patchedBody = try patched.content.decode(FoodDetailResponseDTO.self)
            #expect(patchedBody.kcal100g == 175 && patchedBody.fat100g == dec("1.8") && patchedBody.protein100g == dec("6.5"))
            #expect(patchedBody.nameEn == "Buckwheat crepe" && patchedBody.allergens.isEmpty && patchedBody.compatibility.status == .compatible)
            #expect(try await call(app, .PATCH, path, #"{"nameEn":null,"foodGroupID":null}"#, token: t).content.decode(FoodDetailResponseDTO.self).foodGroup == nil)

            // Unités : ajout, poids contrôlé
            #expect(try await call(app, .POST, "\(path)/portions", #"{"labelFr":"1 part","grams":2001}"#, token: t).status == .badRequest)
            let portion = try await call(app, .POST, "\(path)/portions", #"{"labelFr":"1 part","labelEn":"","grams":45.5}"#, token: t)
            #expect(portion.status == .created)
            let portionBody = try portion.content.decode(FoodPortionResponseDTO.self)
            #expect(portionBody.labelEn == "1 part" && portionBody.grams == dec("45.5") && portionBody.provenance == nil)

            // Un aliment de base ne se modifie que dans le back-office : 403 ; un aliment inconnu : 404
            let base = "appios/foods/\(Ref.chicken)"
            #expect(try await call(app, .PATCH, base, #"{"kcal100g":200}"#, token: t).status == .forbidden)
            #expect(try await call(app, .DELETE, base, token: t).status == .forbidden)
            #expect(try await call(app, .POST, "\(base)/portions", #"{"labelFr":"1 cuisse","grams":150}"#, token: t).status == .forbidden)
            #expect(try await call(app, .DELETE, "\(base)/portions/\(Ref.eggPortion)", token: t).status == .forbidden)
            #expect(try await call(app, .GET, "appios/foods/\(UUID())", token: t).status == .notFound)
            // Lecture d'un aliment de base : groupe, allergènes et unités
            let egg = try await call(app, .GET, "appios/foods/\(Ref.egg)", token: t).content.decode(FoodDetailResponseDTO.self)
            #expect(egg.ciqualCode == "22000" && egg.allergens.map(\.code) == ["oeufs"] && egg.portions.contains { $0.id == Ref.eggPortion && $0.grams == 50 })
        }
    }

    // MARK: - Compatibilité (RG16, RG17, RG21)

    @Test("Compatibilité : allergène exclu par défaut, includeIncompatible, porc et halal, végétarien, non vérifié")
    func nutritionCompatibility() async throws {
        try await withAuthApp { app in
            let user = try await makeUser(app, email: "halal@example.com")
            let t = try token(app, for: user)
            let eggs = try await allergenID(app, "oeufs")
            try await grantProfile(app, token: t, #"{"meatPreference":"halal","allergenIDs":["\#(eggs)"]}"#)
            func search(_ query: String) async throws -> PageDTO<FoodSummaryDTO> {
                try await call(app, .GET, "appios/foods?\(query)", token: t).content.decode(PageDTO<FoodSummaryDTO>.self)
            }

            // L'œuf contient un allergène déclaré : exclu par défaut, rendu avec includeIncompatible et le statut incompatible
            #expect(try await search("search=oeuf%20cru").items.contains { $0.id == Ref.egg } == false)
            let withEgg = try await search("search=oeuf%20cru&includeIncompatible=true")
            let egg = try #require(withEgg.items.first { $0.id == Ref.egg })
            #expect(egg.compatibility == CompatibilityDTO(status: .incompatible, conflicts: [.init(kind: .allergen, code: "oeufs")], notices: []))
            let eggDetail = try await call(app, .GET, "appios/foods/\(Ref.egg)", token: t).content.decode(FoodDetailResponseDTO.self)
            #expect(eggDetail.compatibility.status == .incompatible)

            // Halal : le porc est incompatible, les autres viandes portent « certification non connue »
            #expect(try await search("search=porc&per=100").items.contains { $0.id == Ref.porkChop } == false)
            let pork = try #require(try await search("search=porc&per=100&includeIncompatible=true").items.first { $0.id == Ref.porkChop })
            #expect(pork.compatibility.conflicts == [.init(kind: .pork, code: "halal")])
            let chicken = try #require(try await search("search=poulet&per=100").items.first { $0.id == Ref.chicken })
            #expect(chicken.compatibility == CompatibilityDTO(status: .compatible, conflicts: [], notices: [.certificationUnknown]))

            // La règle SQL et la règle Swift excluent exactement les mêmes aliments (groupe des viandes, œufs, poissons)
            let all = try await search("foodGroupID=\(Ref.meatGroup)&per=100&includeIncompatible=true")
            let compatibleOnly = try await search("foodGroupID=\(Ref.meatGroup)&per=100")
            #expect(all.metadata.total <= 100)
            #expect(Set(compatibleOnly.items.map(\.id)) == Set(all.items.filter { $0.compatibility.status != .incompatible }.map(\.id)))
            #expect(compatibleOnly.metadata.total < all.metadata.total)

            // Un aliment personnalisé aux étiquettes non vérifiées n'est jamais compatible
            let unverified = try await call(app, .POST, "appios/foods", customFood("Compote maison", kcal: "70", protein: "0.3", carbs: "17", fat: "0.1"), token: t)
            #expect(try unverified.content.decode(FoodDetailResponseDTO.self).compatibility.status == .unverified)
            let found = try #require(try await search("search=compote%20maison").items.first)
            #expect(found.isCustom && found.compatibility.status == .unverified && found.compatibility.notices == [.labelsNotVerified])
            // Non vérifié mais avec un allergène déclaré : incompatible, donc exclu par défaut
            _ = try await call(app, .POST, "appios/foods", customFood("Flan maison", kcal: "120", protein: "4", carbs: "18", fat: "3.5",
                                                                       extra: #","containsAnimalProduct":true,"allergenIDs":["\#(eggs)"]"#), token: t)
            #expect(try await search("search=flan%20maison").metadata.total == 0)
            let flan = try #require(try await search("search=flan%20maison&includeIncompatible=true").items.first)
            #expect(flan.compatibility.status == .incompatible)
            #expect(try await search("onlyCustom=true&includeIncompatible=true").metadata.total == 2)

            // Végétarien et végan : la viande, le poisson (allergène) et les produits animaux sont exclus
            let veggie = try token(app, for: try await makeUser(app, email: "veggie@example.com"))
            try await grantProfile(app, token: veggie, #"{"isVegetarian":true,"isVegan":true}"#)
            let veggieAll = try await call(app, .GET, "appios/foods?foodGroupID=\(Ref.meatGroup)&per=100&includeIncompatible=true", token: veggie)
                .content.decode(PageDTO<FoodSummaryDTO>.self)
            let veggieChicken = try #require(veggieAll.items.first { $0.id == Ref.chicken })
            #expect(veggieChicken.compatibility.conflicts.map(\.kind) == [.vegetarian, .vegan])
            let veggieEgg = try #require(veggieAll.items.first { $0.id == Ref.egg })
            #expect(veggieEgg.compatibility.conflicts == [.init(kind: .vegan, code: "vegan")])
            #expect(try await call(app, .GET, "appios/foods?foodGroupID=\(Ref.meatGroup)&per=100", token: veggie)
                .content.decode(PageDTO<FoodSummaryDTO>.self).metadata.total == veggieAll.items.filter { $0.compatibility.status != .incompatible }.count)

            // Sans consentement, le profil ne compte plus : l'œuf redevient visible et compatible
            #expect(try await call(app, .PATCH, "appios/health-consents/withdraw", "{}", token: t).status == .ok)
            let eggAfter = try #require(try await search("search=oeuf%20cru").items.first { $0.id == Ref.egg })
            #expect(eggAfter.compatibility.status == .compatible)
        }
    }

    // MARK: - Repas : calculs (RG23, RG24, RG26, RG28)

    @Test("Repas : 150 g × 204 kcal = 306,00, totaux exacts, unités, arrondi 0,5 vers le haut, contrôles des lignes")
    func nutritionMealCalculations() async throws {
        try await withAuthApp { app in
            let t = try token(app, for: try await makeUser(app, email: "m@example.com"))
            func post(_ body: String) async throws -> TestingHTTPResponse {
                try await call(app, .POST, "appios/meals", body, token: t)
            }

            // Les valeurs envoyées par le client sont ignorées (RG24)
            let lunch = try await post(#"""
                {"mealType":"lunch","eatenOn":"2026-12-01","origin":"manual","items":[
                  {"foodID":"\#(Ref.chicken)","quantityG":150,"kcal":9999,"proteinG":1},
                  {"foodID":"\#(Ref.rice)","quantityG":200}]}
                """#)
            #expect(lunch.status == .created)
            let meal = try lunch.content.decode(MealResponseDTO.self)
            let chicken = try #require(meal.items.first { $0.foodID == Ref.chicken })
            #expect(chicken.values == totals("306", "43.35", "0", "14.82"))
            #expect(chicken.quantityG == 150 && chicken.foodPortionID == nil && chicken.portionCount == nil && chicken.estimatedG == nil)
            #expect(chicken.foodNameFr == "Poulet, viande et peau rôties/cuites au four" && chicken.foodNameEn == "Chicken, meat and skin, roasted/baked")
            let rice = try #require(meal.items.first { $0.foodID == Ref.rice })
            #expect(rice.values == totals("310", "6.62", "66.4", "1.4"))
            // Le total du repas est la somme exacte de ses lignes (RG26)
            #expect(meal.totals == totals("616", "49.97", "66.4", "16.22"))
            #expect(meal.mealType == .lunch && meal.eatenOn == LocalDate("2026-12-01") && meal.origin == .manual)
            #expect(meal.createdAt == Self.now && meal.updatedAt == Self.now)
            // Nombres JSON (pas de chaînes) et instants ISO 8601 en UTC. Les valeurs sont comparées après décodage :
            // l'ordre des clés de JSONEncoder n'est pas garanti
            let lunchJSON = try #require(try JSONSerialization.jsonObject(with: Data(lunch.body.readableBytesView)) as? [String: Any])
            let chickenJSON = try #require((lunchJSON["items"] as? [[String: Any]])?.first {
                ($0["foodID"] as? String).flatMap(UUID.init(uuidString:)) == Ref.chicken
            })
            #expect(!(chickenJSON["kcal"] is String) && (chickenJSON["kcal"] as? NSNumber)?.doubleValue == 306)
            #expect(!(chickenJSON["proteinG"] is String) && (chickenJSON["proteinG"] as? NSNumber)?.doubleValue == 43.35)
            #expect(lunch.body.string.contains(#""createdAt":"2026-12-02T10:00:00Z""#) && lunch.body.string.contains(#""eatenOn":"2026-12-01""#))
            for key in [#""foodPortionID":null"#, #""portionLabelFr":null"#, #""portionCount":null"#, #""estimatedG":null"#] {
                #expect(lunch.body.string.contains(key), "\(key)")
            }
            // Valeurs figées en base, à 2 décimales
            let stored = try await count(app, "SELECT COUNT(*) AS n FROM meal_item WHERE id_food = \(bind: Ref.chicken) AND kcal = 306.00 AND protein_g = 43.35 AND fat_g = 14.82")
            #expect(stored == 1)

            // Saisie en unités : 2 œufs de 50 g = 100 g ; l'unité est gardée pour l'affichage (RG20)
            let breakfast = try await post(#"{"mealType":"breakfast","eatenOn":"2026-12-02","origin":"manual","items":[{"foodID":"\#(Ref.egg)","foodPortionID":"\#(Ref.eggPortion)","portionCount":2}]}"#)
            #expect(breakfast.status == .created)
            let eggLine = try #require(try breakfast.content.decode(MealResponseDTO.self).items.first)
            #expect(eggLine.quantityG == 100 && eggLine.portionCount == 2 && eggLine.foodPortionID == Ref.eggPortion)
            #expect(eggLine.portionLabelFr == "1 œuf moyen (calibre US « large »)" && eggLine.portionLabelEn == "1 medium egg (US large)")
            #expect(eggLine.values == totals("140", "12.8", "0.06", "9.83"))

            // Arrondi au plus proche, 0,5 vers le haut : 150 g de riz font 3,31 × 1,5 = 4,965 g de protéines → 4,97
            let photo = try await post(#"{"mealType":"dinner","eatenOn":"2026-12-02","origin":"photo","items":[{"foodID":"\#(Ref.rice)","quantityG":150,"estimatedG":120.5}]}"#)
            #expect(photo.status == .created)
            let photoMeal = try photo.content.decode(MealResponseDTO.self)
            #expect(photoMeal.items.first?.values == totals("232.5", "4.97", "49.8", "1.05"))
            #expect(photoMeal.items.first?.estimatedG == dec("120.5") && photoMeal.origin == .photo)
            // 1 banane moyenne (118 g) : 103,368 kcal → 103,37
            let snack = try await post(#"{"mealType":"snack","eatenOn":"2026-12-02","origin":"favorite","items":[{"foodID":"\#(Ref.banana)","foodPortionID":"\#(Ref.bananaPortion)","portionCount":1}]}"#)
            #expect(try snack.content.decode(MealResponseDTO.self).items.first?.values == totals("103.37", "1.25", "23.25", "0"))

            // Contrôles : jour futur, lignes, quantités, unité d'un autre aliment, estimatedG hors photo
            let line = #"{"foodID":"\#(Ref.rice)","quantityG":100}"#
            func mealBody(_ items: String, day: String = "2026-12-02", origin: String = "manual") -> String {
                #"{"mealType":"lunch","eatenOn":"\#(day)","origin":"\#(origin)","items":[\#(items)]}"#
            }
            let future = try await post(mealBody(line, day: "2026-12-03"))
            #expect(future.status == .badRequest && reason(future).contains("futur"))
            #expect(try await post(mealBody("")).status == .badRequest)
            #expect(try await post(mealBody(Array(repeating: line, count: 51).joined(separator: ","))).status == .badRequest)
            #expect(try await post(mealBody(#"{"foodID":"\#(Ref.rice)","quantityG":0.5}"#)).status == .badRequest)
            let tooMuch = try await post(mealBody(#"{"foodID":"\#(Ref.rice)","quantityG":5001}"#))
            #expect(tooMuch.status == .badRequest && reason(tooMuch) == "La quantité d'une ligne doit être comprise entre 1 et 5 000 g.")
            #expect(try await post(mealBody(#"{"foodID":"\#(Ref.rice)"}"#)).status == .badRequest)
            #expect(try await post(mealBody(#"{"foodID":"\#(Ref.egg)","quantityG":100,"foodPortionID":"\#(Ref.eggPortion)","portionCount":1}"#)).status == .badRequest)
            #expect(try await post(mealBody(#"{"foodID":"\#(Ref.egg)","foodPortionID":"\#(Ref.eggPortion)","portionCount":0}"#)).status == .badRequest)
            // 101 œufs de 50 g = 5 050 g
            #expect(try await post(mealBody(#"{"foodID":"\#(Ref.egg)","foodPortionID":"\#(Ref.eggPortion)","portionCount":101}"#)).status == .badRequest)
            #expect(try await post(mealBody(#"{"foodID":"\#(Ref.rice)","foodPortionID":"\#(Ref.eggPortion)","portionCount":1}"#)).status == .notFound)
            #expect(try await post(mealBody(#"{"foodID":"\#(UUID())","quantityG":100}"#)).status == .notFound)
            #expect(try await post(mealBody(#"{"foodID":"\#(Ref.rice)","quantityG":100,"estimatedG":90}"#)).status == .badRequest)
            #expect(try await post(mealBody(#"{"foodID":"\#(Ref.rice)","quantityG":100,"estimatedG":5001}"#, origin: "photo")).status == .badRequest)
            #expect(try await post(#"{"mealType":"brunch","eatenOn":"2026-12-02","origin":"manual","items":[\#(line)]}"#).status == .badRequest)
            #expect(try await count(app, "SELECT COUNT(*) AS n FROM meal") == 4)

            // Lecture et suppression (les lignes partent en cascade)
            let path = "appios/meals/\(meal.id)"
            #expect(try await call(app, .GET, path, token: t).content.decode(MealResponseDTO.self).totals == meal.totals)
            #expect(try await call(app, .DELETE, path, token: t).status == .noContent)
            #expect(try await call(app, .GET, path, token: t).status == .notFound)
            #expect(try await count(app, "SELECT COUNT(*) AS n FROM meal_item WHERE id_meal = \(bind: meal.id)") == 0)
        }
    }

    // MARK: - Repas : modification (RG25)

    @Test("PUT d'un repas : ligne inchangée figée après correction de l'aliment, ligne modifiée recalculée")
    func nutritionMealUpdateKeepsFrozenValues() async throws {
        try await withAuthApp { app in
            let t = try token(app, for: try await makeUser(app, email: "p@example.com"))
            let galette = try await call(app, .POST, "appios/foods", customFood("Galette", kcal: "180", protein: "6.5", carbs: "33", fat: "2.2",
                                                                                  extra: #","fiber100g":3.1,"labelsVerified":true"#), token: t)
                .content.decode(FoodDetailResponseDTO.self)
            let created = try await call(app, .POST, "appios/meals", #"""
                {"mealType":"dinner","eatenOn":"2026-12-01","origin":"photo","items":[
                  {"foodID":"\#(galette.id)","quantityG":100,"estimatedG":80},
                  {"foodID":"\#(galette.id)","quantityG":200,"estimatedG":250},
                  {"foodID":"\#(Ref.rice)","quantityG":100}]}
                """#, token: t).content.decode(MealResponseDTO.self)
            #expect(created.totals == totals("695", "22.81", "132.2", "7.3"))
            let lineA = try #require(created.items.first { $0.quantityG == 100 && $0.foodID == galette.id })
            let lineB = try #require(created.items.first { $0.quantityG == 200 })
            let riceLine = try #require(created.items.first { $0.foodID == Ref.rice })

            // L'aliment est corrigé : 175 kcal et 1,8 g de lipides pour 100 g
            #expect(try await call(app, .PATCH, "appios/foods/\(galette.id)", #"{"kcal100g":175,"fat100g":1.8}"#, token: t).status == .ok)

            // Ligne A inchangée : valeurs figées ; ligne B à 150 g : nouvelles valeurs ; riz retiré ; banane ajoutée
            app.clock = FixedClock(instant: Self.now.addingTimeInterval(600))
            let put = try await call(app, .PUT, "appios/meals/\(created.id)", #"""
                {"mealType":"lunch","eatenOn":"2026-11-30","items":[
                  {"id":"\#(lineA.id)","foodID":"\#(galette.id)","quantityG":100},
                  {"id":"\#(lineB.id)","foodID":"\#(galette.id)","quantityG":150},
                  {"foodID":"\#(Ref.banana)","quantityG":100,"estimatedG":3}]}
                """#, token: t)
            #expect(put.status == .ok)
            let updated = try put.content.decode(MealResponseDTO.self)
            let keptA = try #require(updated.items.first { $0.id == lineA.id })
            #expect(keptA.values == totals("180", "6.5", "33", "2.2") && keptA.estimatedG == 80)
            let changedB = try #require(updated.items.first { $0.id == lineB.id })
            #expect(changedB.values == totals("262.5", "9.75", "49.5", "2.7") && changedB.quantityG == 150 && changedB.estimatedG == 250)
            let banana = try #require(updated.items.first { $0.foodID == Ref.banana })
            #expect(banana.values == totals("87.6", "1.06", "19.7", "0") && banana.estimatedG == nil)
            #expect(!updated.items.contains { $0.id == riceLine.id })
            #expect(updated.totals == totals("530.1", "17.31", "102.2", "4.9"))
            // Type et jour remplacés, origine gardée, date de modification mise à jour
            #expect(updated.mealType == .lunch && updated.eatenOn == LocalDate("2026-11-30") && updated.origin == .photo)
            #expect(updated.createdAt == Self.now && updated.updatedAt == Self.now.addingTimeInterval(600))
            #expect(try await count(app, "SELECT COUNT(*) AS n FROM meal_item WHERE id_meal = \(bind: created.id)") == 3)

            // Passer la ligne A en unités la recalcule aussi (unité de 60 g, 175 kcal pour 100 g)
            let portion = try await call(app, .POST, "appios/foods/\(galette.id)/portions", #"{"labelFr":"1 galette","grams":60}"#, token: t)
                .content.decode(FoodPortionResponseDTO.self)
            let units = try await call(app, .PUT, "appios/meals/\(created.id)", #"""
                {"mealType":"lunch","eatenOn":"2026-11-30","items":[
                  {"id":"\#(lineA.id)","foodID":"\#(galette.id)","foodPortionID":"\#(portion.id)","portionCount":2}]}
                """#, token: t).content.decode(MealResponseDTO.self)
            #expect(units.items.count == 1 && units.items[0].values == totals("210", "7.8", "39.6", "2.16") && units.items[0].quantityG == 120)

            // Contrôles du PUT : ligne d'un autre repas, aliment changé, ligne en double, jour futur
            let other = try await call(app, .POST, "appios/meals", #"{"mealType":"snack","eatenOn":"2026-12-02","origin":"manual","items":[{"foodID":"\#(Ref.rice)","quantityG":50}]}"#, token: t)
                .content.decode(MealResponseDTO.self)
            func putItems(_ items: String, day: String = "2026-12-02") async throws -> TestingHTTPResponse {
                try await call(app, .PUT, "appios/meals/\(created.id)", #"{"mealType":"lunch","eatenOn":"\#(day)","items":[\#(items)]}"#, token: t)
            }
            #expect(try await putItems(#"{"id":"\#(other.items[0].id)","foodID":"\#(Ref.rice)","quantityG":50}"#).status == .notFound)
            #expect(try await putItems(#"{"id":"\#(lineA.id)","foodID":"\#(Ref.rice)","quantityG":100}"#).status == .badRequest)
            #expect(try await putItems(#"{"id":"\#(lineA.id)","foodID":"\#(galette.id)","quantityG":100},{"id":"\#(lineA.id)","foodID":"\#(galette.id)","quantityG":90}"#).status == .badRequest)
            #expect(try await putItems(#"{"foodID":"\#(Ref.rice)","quantityG":100}"#, day: "2026-12-03").status == .badRequest)
            #expect(try await putItems("").status == .badRequest)
            #expect(try await call(app, .PUT, "appios/meals/\(UUID())", #"{"mealType":"lunch","eatenOn":"2026-12-02","items":[{"foodID":"\#(Ref.rice)","quantityG":100}]}"#, token: t).status == .notFound)
        }
    }

    // MARK: - Repas : liste et filtres (RG23, RG26)

    @Test("Liste des repas : jour par défaut, plage, groupés par jour et par type, filtres mealType, minKcal, maxKcal")
    func nutritionMealList() async throws {
        try await withAuthApp { app in
            let user = try await makeUser(app, email: "l@example.com")
            let t = try token(app, for: user)
            func post(_ type: String, _ day: String, _ items: String) async throws {
                let res = try await call(app, .POST, "appios/meals", #"{"mealType":"\#(type)","eatenOn":"\#(day)","origin":"manual","items":[\#(items)]}"#, token: t)
                #expect(res.status == .created)
            }
            // 01/12 : déjeuner 616 kcal puis petit-déjeuner 140 kcal ; 02/12 : collation 103,37 et dîner 232,5
            try await post("lunch", "2026-12-01", #"{"foodID":"\#(Ref.chicken)","quantityG":150},{"foodID":"\#(Ref.rice)","quantityG":200}"#)
            try await post("breakfast", "2026-12-01", #"{"foodID":"\#(Ref.egg)","foodPortionID":"\#(Ref.eggPortion)","portionCount":2}"#)
            try await post("snack", "2026-12-02", #"{"foodID":"\#(Ref.banana)","foodPortionID":"\#(Ref.bananaPortion)","portionCount":1}"#)
            try await post("dinner", "2026-12-02", #"{"foodID":"\#(Ref.rice)","quantityG":150}"#)
            // Un repas d'un autre compte, le même jour, n'apparaît jamais
            let other = try token(app, for: try await makeUser(app, email: "l2@example.com"))
            _ = try await call(app, .POST, "appios/meals", #"{"mealType":"lunch","eatenOn":"2026-12-02","origin":"manual","items":[{"foodID":"\#(Ref.rice)","quantityG":1000}]}"#, token: other)

            func list(_ query: String) async throws -> MealDaysResponseDTO {
                let res = try await call(app, .GET, "appios/meals\(query)", token: t)
                #expect(res.status == .ok, "\(query)")
                return try res.content.decode(MealDaysResponseDTO.self)
            }
            // Sans paramètre : aujourd'hui dans le fuseau du profil (02/12 à Paris)
            let today = try await list("")
            #expect(today.from == LocalDate("2026-12-02") && today.to == LocalDate("2026-12-02"))
            #expect(today.days.count == 1 && today.days[0].meals.map(\.mealType) == [.dinner, .snack])
            #expect(today.totals == totals("335.87", "6.22", "73.05", "1.05"))
            // À Honolulu (UTC−10), il est minuit le 02/12 ; à Pago Pago (UTC−11), encore 23 h le 01/12
            user.timeZone = "Pacific/Honolulu"
            try await user.save(on: app.db)
            #expect(try await list("").from == LocalDate("2026-12-02"))
            user.timeZone = "Pacific/Pago_Pago"
            try await user.save(on: app.db)
            #expect(try await list("").from == LocalDate("2026-12-01"))

            let day1 = try await list("?date=2026-12-01")
            #expect(day1.days.count == 1 && day1.days[0].meals.map(\.mealType) == [.breakfast, .lunch])
            #expect(day1.days[0].totals == totals("756", "62.77", "66.46", "26.05") && day1.totals == day1.days[0].totals)

            // Plage : jours dans l'ordre, total de la plage = somme des jours (RG26)
            let range = try await list("?from=2026-11-25&to=2026-12-02")
            #expect(range.days.map(\.date) == [LocalDate("2026-12-01")!, LocalDate("2026-12-02")!])
            #expect(range.totals == totals("1091.87", "68.99", "139.51", "27.1"))
            #expect(range.days.map(\.totals).total == range.totals)

            // Filtres : type, seuil sur le total du repas ; le total d'un jour est celui des repas renvoyés
            let lunches = try await list("?from=2026-12-01&to=2026-12-02&mealType=lunch")
            #expect(lunches.days.count == 1 && lunches.days[0].meals.count == 1 && lunches.totals == totals("616", "49.97", "66.4", "16.22"))
            let big = try await list("?from=2026-12-01&to=2026-12-02&minKcal=500")
            #expect(big.days.flatMap(\.meals).map(\.mealType) == [.lunch])
            let small = try await list("?from=2026-12-01&to=2026-12-02&maxKcal=150")
            #expect(small.days.flatMap(\.meals).map(\.mealType) == [.breakfast, .snack])
            #expect(small.days.map(\.totals) == [totals("140", "12.8", "0.06", "9.83"), totals("103.37", "1.25", "23.25", "0")])
            let between = try await list("?from=2026-12-01&to=2026-12-02&minKcal=140&maxKcal=232.5")
            #expect(between.days.flatMap(\.meals).map(\.mealType) == [.breakfast, .dinner])
            #expect(try await list("?date=2026-11-01").days.isEmpty)
            // 366 jours, bornes comprises, sont acceptés
            #expect(try await list("?from=2025-12-02&to=2026-12-02").days.count == 2)

            for bad in ["?from=2026-12-02&to=2026-12-01", "?from=2025-11-30&to=2026-12-01", "?date=2026-12-01&from=2026-12-01&to=2026-12-01",
                        "?from=2026-12-01", "?to=2026-12-01", "?date=2026-02-30", "?date=01/12/2026", "?mealType=brunch",
                        "?minKcal=-1", "?minKcal=abc", "?minKcal=600&maxKcal=500"] {
                #expect(try await call(app, .GET, "appios/meals\(bad)", token: t).status == .badRequest, "\(bad)")
            }
        }
    }

    // MARK: - Archivage et unités (RG20, RG22)

    @Test("Aliment personnel : supprimé s'il n'a pas servi, archivé sinon ; nouvelle ligne 409, ligne existante modifiable")
    func nutritionArchiveAndPortions() async throws {
        try await withAuthApp { app in
            let t = try token(app, for: try await makeUser(app, email: "a@example.com"))
            func create(_ name: String) async throws -> FoodDetailResponseDTO {
                try await call(app, .POST, "appios/foods", customFood(name, kcal: "100", protein: "10", carbs: "10", fat: "2",
                                                                      extra: #","labelsVerified":true,"portions":[{"labelFr":"1 pot","grams":125},{"labelFr":"1 cuillère","grams":15}]"#), token: t)
                    .content.decode(FoodDetailResponseDTO.self)
            }
            // Jamais utilisé : supprimé, avec ses unités
            let unused = try await create("Yaourt test")
            let deleted = try await call(app, .DELETE, "appios/foods/\(unused.id)", token: t).content.decode(DeletionOutcomeDTO.self)
            #expect(deleted.id == unused.id && deleted.outcome == .deleted)
            #expect(try await count(app, "SELECT COUNT(*) AS n FROM food_portion WHERE id_food = \(bind: unused.id)") == 0)
            #expect(try await call(app, .GET, "appios/foods/\(unused.id)", token: t).status == .notFound)

            // Utilisé dans un repas, par son unité « 1 pot »
            let used = try await create("Skyr test")
            let pot = try #require(used.portions.first { $0.labelFr == "1 pot" })
            let spoon = try #require(used.portions.first { $0.labelFr == "1 cuillère" })
            let meal = try await call(app, .POST, "appios/meals", #"{"mealType":"breakfast","eatenOn":"2026-12-02","origin":"manual","items":[{"foodID":"\#(used.id)","foodPortionID":"\#(pot.id)","portionCount":1}]}"#, token: t)
                .content.decode(MealResponseDTO.self)
            #expect(meal.items[0].values == totals("125", "12.5", "12.5", "2.5"))
            // Unité utilisée : 409 ; unité libre : supprimée ; unité d'un autre aliment : 404
            #expect(try await call(app, .DELETE, "appios/foods/\(used.id)/portions/\(pot.id)", token: t).status == .conflict)
            #expect(try await call(app, .DELETE, "appios/foods/\(used.id)/portions/\(Ref.eggPortion)", token: t).status == .notFound)
            #expect(try await call(app, .DELETE, "appios/foods/\(used.id)/portions/\(spoon.id)", token: t).status == .noContent)

            let archived = try await call(app, .DELETE, "appios/foods/\(used.id)", token: t).content.decode(DeletionOutcomeDTO.self)
            #expect(archived.outcome == .archived)
            // Sorti de la recherche, toujours lisible
            #expect(try await call(app, .GET, "appios/foods?search=skyr", token: t).content.decode(PageDTO<FoodSummaryDTO>.self).metadata.total == 0)
            let detail = try await call(app, .GET, "appios/foods/\(used.id)", token: t)
            #expect(detail.status == .ok)
            #expect(try detail.content.decode(FoodDetailResponseDTO.self).isArchived)
            // Les lignes existantes le montrent archivé
            let read = try await call(app, .GET, "appios/meals/\(meal.id)", token: t).content.decode(MealResponseDTO.self)
            #expect(read.items[0].foodIsArchived)
            // Nouvelle ligne : 409, dans un repas comme dans un favori ; plus de modification ni d'unité
            let newLine = try await call(app, .POST, "appios/meals", #"{"mealType":"lunch","eatenOn":"2026-12-02","origin":"manual","items":[{"foodID":"\#(used.id)","quantityG":100}]}"#, token: t)
            #expect(newLine.status == .conflict && reason(newLine).contains("archivé"))
            #expect(try await call(app, .POST, "appios/favorite-meals", #"{"name":"Skyr","items":[{"foodID":"\#(used.id)","quantityG":100}]}"#, token: t).status == .conflict)
            #expect(try await call(app, .PATCH, "appios/foods/\(used.id)", #"{"kcal100g":90}"#, token: t).status == .conflict)
            #expect(try await call(app, .POST, "appios/foods/\(used.id)/portions", #"{"labelFr":"1 bol","grams":200}"#, token: t).status == .conflict)
            // Ligne existante : modifiable (nouvelle quantité recalculée), mais pas une nouvelle ligne dans le PUT
            let line = meal.items[0].id
            let put = try await call(app, .PUT, "appios/meals/\(meal.id)", #"{"mealType":"breakfast","eatenOn":"2026-12-02","items":[{"id":"\#(line)","foodID":"\#(used.id)","foodPortionID":"\#(pot.id)","portionCount":2}]}"#, token: t)
            #expect(put.status == .ok)
            #expect(try put.content.decode(MealResponseDTO.self).items[0].values == totals("250", "25", "25", "5"))
            let unchanged = try await call(app, .PUT, "appios/meals/\(meal.id)", #"{"mealType":"breakfast","eatenOn":"2026-12-02","items":[{"id":"\#(line)","foodID":"\#(used.id)","foodPortionID":"\#(pot.id)","portionCount":2}]}"#, token: t)
            #expect(unchanged.status == .ok)
            let added = try await call(app, .PUT, "appios/meals/\(meal.id)", #"{"mealType":"breakfast","eatenOn":"2026-12-02","items":[{"id":"\#(line)","foodID":"\#(used.id)","foodPortionID":"\#(pot.id)","portionCount":2},{"foodID":"\#(used.id)","quantityG":50}]}"#, token: t)
            #expect(added.status == .conflict)
            // Supprimer de nouveau un aliment archivé : il reste archivé
            #expect(try await call(app, .DELETE, "appios/foods/\(used.id)", token: t).content.decode(DeletionOutcomeDTO.self).outcome == .archived)
            #expect(try await count(app, "SELECT COUNT(*) AS n FROM food WHERE id_food = \(bind: used.id) AND is_archived") == 1)
        }
    }

    // MARK: - Favoris (RG27)

    @Test("Favoris : valeurs actuelles, nom unique (409, casse et accents compris), renommage, lignes remplacées")
    func nutritionFavorites() async throws {
        try await withAuthApp { app in
            let t = try token(app, for: try await makeUser(app, email: "fav@example.com"))
            let body = #"{"name":"Déjeuner poulet riz","items":[{"foodID":"\#(Ref.chicken)","quantityG":150},{"foodID":"\#(Ref.rice)","quantityG":200}]}"#
            let created = try await call(app, .POST, "appios/favorite-meals", body, token: t)
            #expect(created.status == .created)
            let favorite = try created.content.decode(FavoriteMealResponseDTO.self)
            #expect(favorite.name == "Déjeuner poulet riz" && favorite.createdAt == Self.now)
            #expect(favorite.items.first { $0.foodID == Ref.chicken }?.currentValues == totals("306", "43.35", "0", "14.82"))
            #expect(favorite.totals == totals("616", "49.97", "66.4", "16.22"))
            #expect(created.body.string.contains(#""foodPortionID":null"#))

            // Même nom, même aux accents et à la casse près : 409, rien n'est écrit
            let duplicate = try await call(app, .POST, "appios/favorite-meals", body.replacingOccurrences(of: "Déjeuner", with: "  DEJEUNER"), token: t)
            #expect(duplicate.status == .conflict)
            #expect(try await count(app, "SELECT COUNT(*) AS n FROM favorite_meal") == 1)
            // Contrôles : nom, lignes, aliment inconnu
            #expect(try await call(app, .POST, "appios/favorite-meals", #"{"name":" ","items":[{"foodID":"\#(Ref.rice)","quantityG":100}]}"#, token: t).status == .badRequest)
            #expect(try await call(app, .POST, "appios/favorite-meals", #"{"name":"\#(String(repeating: "a", count: 81))","items":[{"foodID":"\#(Ref.rice)","quantityG":100}]}"#, token: t).status == .badRequest)
            #expect(try await call(app, .POST, "appios/favorite-meals", #"{"name":"Vide","items":[]}"#, token: t).status == .badRequest)
            #expect(try await call(app, .POST, "appios/favorite-meals", #"{"name":"Inconnu","items":[{"foodID":"\#(UUID())","quantityG":100}]}"#, token: t).status == .notFound)

            // Second favori en unités ; liste triée par nom
            let eggs = try await call(app, .POST, "appios/favorite-meals", #"{"name":"Brunch œufs","items":[{"foodID":"\#(Ref.egg)","foodPortionID":"\#(Ref.eggPortion)","portionCount":3}]}"#, token: t)
                .content.decode(FavoriteMealResponseDTO.self)
            #expect(eggs.items[0].quantityG == 150 && eggs.items[0].portionCount == 3 && eggs.items[0].currentValues == totals("210", "19.2", "0.09", "14.75"))
            let list = try await call(app, .GET, "appios/favorite-meals", token: t).content.decode([FavoriteMealResponseDTO].self)
            #expect(list.map(\.name) == ["Brunch œufs", "Déjeuner poulet riz"])

            // Renommer vers un nom pris : 409 ; vers un nom libre : 200 ; corps vide : 400
            let path = "appios/favorite-meals/\(eggs.id)"
            #expect(try await call(app, .PATCH, path, #"{"name":"déjeuner POULET riz"}"#, token: t).status == .conflict)
            #expect(try await call(app, .PATCH, path, "{}", token: t).status == .badRequest)
            let renamed = try await call(app, .PATCH, path, #"{"name":"Brunch"}"#, token: t).content.decode(FavoriteMealResponseDTO.self)
            #expect(renamed.name == "Brunch" && renamed.items.count == 1)
            // Le même nom pour le même favori n'est pas un doublon
            #expect(try await call(app, .PATCH, path, #"{"name":"BRUNCH"}"#, token: t).status == .ok)
            // Les lignes sont remplacées
            let replaced = try await call(app, .PATCH, path, #"{"items":[{"foodID":"\#(Ref.banana)","quantityG":100},{"foodID":"\#(Ref.rice)","quantityG":50}]}"#, token: t)
                .content.decode(FavoriteMealResponseDTO.self)
            #expect(Set(replaced.items.map(\.foodID)) == [Ref.banana, Ref.rice] && replaced.totals == totals("165.1", "2.72", "36.3", "0.35"))
            #expect(try await call(app, .PATCH, path, #"{"items":[]}"#, token: t).status == .badRequest)

            // Lecture pour préremplir un repas, puis repas créé depuis le favori : mêmes valeurs
            let read = try await call(app, .GET, "appios/favorite-meals/\(favorite.id)", token: t).content.decode(FavoriteMealResponseDTO.self)
            let items = read.items.map { #"{"foodID":"\#($0.foodID)","quantityG":\#($0.quantityG)}"# }.joined(separator: ",")
            let meal = try await call(app, .POST, "appios/meals", #"{"mealType":"lunch","eatenOn":"2026-12-02","origin":"favorite","items":[\#(items)]}"#, token: t)
                .content.decode(MealResponseDTO.self)
            #expect(meal.totals == read.totals && meal.origin == .favorite)

            // Les valeurs d'un favori sont celles du moment : un aliment personnel corrigé change le favori
            let food = try await call(app, .POST, "appios/foods", customFood("Soupe", kcal: "40", protein: "1", carbs: "8", fat: "0.5"), token: t)
                .content.decode(FoodDetailResponseDTO.self)
            let soup = try await call(app, .POST, "appios/favorite-meals", #"{"name":"Soupe","items":[{"foodID":"\#(food.id)","quantityG":300}]}"#, token: t)
                .content.decode(FavoriteMealResponseDTO.self)
            #expect(soup.totals.kcal == 120)
            _ = try await call(app, .PATCH, "appios/foods/\(food.id)", #"{"kcal100g":50,"carbs100g":10}"#, token: t)
            #expect(try await call(app, .GET, "appios/favorite-meals/\(soup.id)", token: t).content.decode(FavoriteMealResponseDTO.self).totals.kcal == 150)
            // Utilisé dans un favori : l'aliment est archivé, et la ligne du favori le dit
            #expect(try await call(app, .DELETE, "appios/foods/\(food.id)", token: t).content.decode(DeletionOutcomeDTO.self).outcome == .archived)
            #expect(try await call(app, .GET, "appios/favorite-meals/\(soup.id)", token: t).content.decode(FavoriteMealResponseDTO.self).items[0].foodIsArchived)

            // Suppression : le repas créé depuis le favori ne change pas
            #expect(try await call(app, .DELETE, "appios/favorite-meals/\(favorite.id)", token: t).status == .noContent)
            #expect(try await call(app, .GET, "appios/favorite-meals/\(favorite.id)", token: t).status == .notFound)
            #expect(try await call(app, .GET, "appios/meals/\(meal.id)", token: t).content.decode(MealResponseDTO.self).totals == meal.totals)
        }
    }

    // MARK: - Code CIQUAL dans les listes (illustrations de l'app)

    /// Poulet rôti (02-referentiels.sql) : code CIQUAL 36005
    static let chickenCiqual = "36005"

    @Test("Recherche : ciqualCode présent pour un aliment de base, null pour un aliment personnalisé")
    func ciqualCodeInSearch() async throws {
        try await withAuthApp { app in
            let t = try token(app, for: try await makeUser(app, email: "ciqual-search@example.com"))
            let soup = try await call(app, .POST, "appios/foods", customFood("Soupe de poulet maison", kcal: "40", protein: "1", carbs: "8", fat: "0.5"), token: t)
                .content.decode(FoodDetailResponseDTO.self)

            let page = try await call(app, .GET, "appios/foods?search=poulet&per=100", token: t).content.decode(PageDTO<FoodSummaryDTO>.self)
            #expect(page.items.first { $0.id == Ref.chicken }?.ciqualCode == Self.chickenCiqual)
            let custom = try #require(page.items.first { $0.id == soup.id })
            #expect(custom.isCustom && custom.ciqualCode == nil)
            // Le champ vide est présent dans le JSON, à null (contrat)
            let onlyCustom = try await call(app, .GET, "appios/foods?onlyCustom=true", token: t).body.string
            #expect(onlyCustom.contains(#""ciqualCode":null"#))
        }
    }

    @Test("Repas : ciqualCode dans chaque ligne, aussi dans la liste et l'historique du jour ; null pour un aliment personnalisé")
    func ciqualCodeInMealItems() async throws {
        try await withAuthApp { app in
            let t = try token(app, for: try await makeUser(app, email: "ciqual-meal@example.com"))
            let soup = try await call(app, .POST, "appios/foods", customFood("Soupe maison", kcal: "40", protein: "1", carbs: "8", fat: "0.5"), token: t)
                .content.decode(FoodDetailResponseDTO.self)
            let created = try await call(app, .POST, "appios/meals", #"""
                {"mealType":"lunch","eatenOn":"2026-12-01","origin":"manual","items":[
                  {"foodID":"\#(Ref.chicken)","quantityG":150},{"foodID":"\#(soup.id)","quantityG":300}]}
                """#, token: t)
            #expect(created.status == .created)
            #expect(created.body.string.contains(#""ciqualCode":"\#(Self.chickenCiqual)""#) && created.body.string.contains(#""ciqualCode":null"#))

            func check(_ items: [MealItemResponseDTO]) {
                #expect(items.first { $0.foodID == Ref.chicken }?.ciqualCode == Self.chickenCiqual)
                #expect(items.contains { $0.foodID == soup.id && $0.ciqualCode == nil })
            }
            let meal = try created.content.decode(MealResponseDTO.self)
            check(meal.items)
            check(try await call(app, .GET, "appios/meals/\(meal.id)", token: t).content.decode(MealResponseDTO.self).items)
            let days = try await call(app, .GET, "appios/meals?date=2026-12-01", token: t).content.decode(MealDaysResponseDTO.self)
            check(try #require(days.days.first?.meals.first).items)
            // L'historique du jour reprend les mêmes lignes
            let history = try await call(app, .GET, "appios/history/days/2026-12-01", token: t).body.string
            #expect(history.contains(#""ciqualCode":"\#(Self.chickenCiqual)""#) && history.contains(#""ciqualCode":null"#))
        }
    }

    @Test("Favori : ciqualCode dans chaque ligne, null pour un aliment personnalisé")
    func ciqualCodeInFavoriteItems() async throws {
        try await withAuthApp { app in
            let t = try token(app, for: try await makeUser(app, email: "ciqual-fav@example.com"))
            let soup = try await call(app, .POST, "appios/foods", customFood("Soupe maison", kcal: "40", protein: "1", carbs: "8", fat: "0.5"), token: t)
                .content.decode(FoodDetailResponseDTO.self)
            let created = try await call(app, .POST, "appios/favorite-meals",
                                         #"{"name":"Poulet et soupe","items":[{"foodID":"\#(Ref.chicken)","quantityG":150},{"foodID":"\#(soup.id)","quantityG":300}]}"#, token: t)
            #expect(created.status == .created)
            #expect(created.body.string.contains(#""ciqualCode":"\#(Self.chickenCiqual)""#) && created.body.string.contains(#""ciqualCode":null"#))

            func check(_ items: [FavoriteItemResponseDTO]) {
                #expect(items.first { $0.foodID == Ref.chicken }?.ciqualCode == Self.chickenCiqual)
                #expect(items.contains { $0.foodID == soup.id && $0.ciqualCode == nil })
            }
            let favorite = try created.content.decode(FavoriteMealResponseDTO.self)
            check(favorite.items)
            check(try await call(app, .GET, "appios/favorite-meals/\(favorite.id)", token: t).content.decode(FavoriteMealResponseDTO.self).items)
            check(try #require(try await call(app, .GET, "appios/favorite-meals", token: t).content.decode([FavoriteMealResponseDTO].self).first).items)
        }
    }

    @Test("Deux favoris du même nom envoyés en même temps : un seul est créé, l'autre reçoit 409")
    func nutritionConcurrentFavoriteNames() async throws {
        try await withAuthApp { app in
            let t = try token(app, for: try await makeUser(app, email: "race@example.com"))
            let body = #"{"name":"Même nom","items":[{"foodID":"\#(Ref.rice)","quantityG":100}]}"#
            // Mode simulé : en mode serveur, chaque appel démarrerait son propre serveur
            let tester = try app.testing()
            @Sendable func create() async throws -> HTTPStatus {
                var status: HTTPStatus = .internalServerError
                try await tester.test(.POST, "appios/favorite-meals", beforeRequest: { req in
                    req.headers.contentType = .json
                    req.body = ByteBuffer(string: body)
                    req.headers.bearerAuthorization = .init(token: t)
                }, afterResponse: { status = $0.status })
                return status
            }
            async let a = create()
            async let b = create()
            async let c = create()
            let statuses = try await [a, b, c]
            #expect(statuses.filter { $0 == .created }.count == 1)
            #expect(statuses.filter { $0 == .conflict }.count == 2)
            #expect(try await count(app, "SELECT COUNT(*) AS n FROM favorite_meal") == 1)
            // L'erreur de la base nomme bien l'index que FavoriteMealService reconnaît pour répondre 409
            let owner = try #require(try await FavoriteMeal.query(on: app.db).first()?.userID)
            let error = await #expect(throws: (any Error).self) {
                try await FavoriteMeal(name: "MÊME NOM", userID: owner, now: Self.now).create(on: app.db)
            }
            #expect(String(reflecting: error).contains("uq_favorite_meal_name"))
        }
    }

    // MARK: - Données d'un autre utilisateur (RG09)

    @Test("RG09 : aliment personnel, repas et favori d'un autre répondent 404, en lecture comme en écriture")
    func nutritionOtherUsersData() async throws {
        try await withAuthApp { app in
            let owner = try token(app, for: try await makeUser(app, email: "owner@example.com"))
            let intruder = try token(app, for: try await makeUser(app, email: "intruder@example.com"))

            let food = try await call(app, .POST, "appios/foods", customFood("Recette secrète", kcal: "100", protein: "10", carbs: "10", fat: "2",
                                                                              extra: #","portions":[{"labelFr":"1 part","grams":80}]"#), token: owner)
                .content.decode(FoodDetailResponseDTO.self)
            let portion = try #require(food.portions.first)
            let meal = try await call(app, .POST, "appios/meals", #"{"mealType":"lunch","eatenOn":"2026-12-02","origin":"manual","items":[{"foodID":"\#(food.id)","quantityG":100}]}"#, token: owner)
                .content.decode(MealResponseDTO.self)
            let favorite = try await call(app, .POST, "appios/favorite-meals", #"{"name":"Secret","items":[{"foodID":"\#(food.id)","quantityG":100}]}"#, token: owner)
                .content.decode(FavoriteMealResponseDTO.self)

            let foodPath = "appios/foods/\(food.id)"
            let mealPath = "appios/meals/\(meal.id)"
            let favoritePath = "appios/favorite-meals/\(favorite.id)"
            let line = #"{"foodID":"\#(Ref.rice)","quantityG":100}"#
            let attempts: [(HTTPMethod, String, String?)] = [
                (.GET, foodPath, nil),
                (.PATCH, foodPath, #"{"nameFr":"Volé"}"#),
                (.DELETE, foodPath, nil),
                (.POST, "\(foodPath)/portions", #"{"labelFr":"1 bol","grams":100}"#),
                (.DELETE, "\(foodPath)/portions/\(portion.id)", nil),
                (.GET, mealPath, nil),
                (.PUT, mealPath, #"{"mealType":"lunch","eatenOn":"2026-12-02","items":[\#(line)]}"#),
                (.DELETE, mealPath, nil),
                (.GET, favoritePath, nil),
                (.PATCH, favoritePath, #"{"name":"Volé"}"#),
                (.DELETE, favoritePath, nil),
                // L'aliment personnel d'un autre, utilisé dans une ligne
                (.POST, "appios/meals", #"{"mealType":"lunch","eatenOn":"2026-12-02","origin":"manual","items":[{"foodID":"\#(food.id)","quantityG":100}]}"#),
                (.POST, "appios/meals", #"{"mealType":"lunch","eatenOn":"2026-12-02","origin":"manual","items":[{"foodID":"\#(food.id)","foodPortionID":"\#(portion.id)","portionCount":1}]}"#),
                (.POST, "appios/favorite-meals", #"{"name":"Volé","items":[{"foodID":"\#(food.id)","quantityG":100}]}"#),
            ]
            for (method, path, body) in attempts {
                let res = try await call(app, method, path, body, token: intruder)
                #expect(res.status == .notFound, "\(method) \(path)")
                #expect(!res.body.string.contains("Recette secrète") && !res.body.string.contains("Secret"))
            }
            // Ni la recherche, ni les listes de l'intrus ne montrent ces données
            let search = try await call(app, .GET, "appios/foods?search=recette&includeIncompatible=true", token: intruder).content.decode(PageDTO<FoodSummaryDTO>.self)
            #expect(search.metadata.total == 0)
            #expect(try await call(app, .GET, "appios/foods?onlyCustom=true", token: intruder).content.decode(PageDTO<FoodSummaryDTO>.self).metadata.total == 0)
            #expect(try await call(app, .GET, "appios/meals", token: intruder).content.decode(MealDaysResponseDTO.self).days.isEmpty)
            #expect(try await call(app, .GET, "appios/favorite-meals", token: intruder).content.decode([FavoriteMealResponseDTO].self).isEmpty)

            // Rien n'a changé chez le propriétaire
            let after = try await call(app, .GET, foodPath, token: owner).content.decode(FoodDetailResponseDTO.self)
            #expect(after.nameFr == "Recette secrète" && after.portions.count == 1 && !after.isArchived)
            #expect(try await call(app, .GET, mealPath, token: owner).status == .ok)
            #expect(try await call(app, .GET, favoritePath, token: owner).content.decode(FavoriteMealResponseDTO.self).name == "Secret")
            // PUT de son propre repas avec l'identifiant d'une ligne d'un autre : 404, la ligne de l'autre reste intacte
            let ownerLine = try #require(meal.items.first)
            let intruderMeal = try await call(app, .POST, "appios/meals", #"{"mealType":"dinner","eatenOn":"2026-12-02","origin":"manual","items":[\#(line)]}"#, token: intruder)
                .content.decode(MealResponseDTO.self)
            let stolenLine = try await call(app, .PUT, "appios/meals/\(intruderMeal.id)",
                                            #"{"mealType":"dinner","eatenOn":"2026-12-02","items":[{"id":"\#(ownerLine.id)","foodID":"\#(Ref.rice)","quantityG":250}]}"#, token: intruder)
            #expect(stolenLine.status == .notFound)
            #expect(try await count(app, "SELECT COUNT(*) AS n FROM meal_item WHERE id_meal_item = \(bind: ownerLine.id) AND id_meal = \(bind: meal.id) AND quantity_g = 100") == 1)

            // Sans jeton : 401
            try await app.testing().test(.GET, "appios/foods", afterResponse: { #expect($0.status == .unauthorized) })
        }
    }

    // MARK: - Bornes

    @Test("Les bornes portent sur la valeur reçue, avant l'arrondi à la précision de la colonne")
    func boundsCheckedBeforeRounding() async throws {
        try await withAuthApp { app in
            let t = try token(app, for: try await makeUser(app, email: "bounds@example.com"))
            func meal(_ item: String, origin: String = "manual") -> String {
                #"{"mealType":"lunch","eatenOn":"2026-12-02","origin":"\#(origin)","items":[\#(item)]}"#
            }
            let refused: [(String, String)] = [
                ("appios/meals", meal(#"{"foodID":"\#(Ref.rice)","quantityG":0.995}"#)),
                ("appios/meals", meal(#"{"foodID":"\#(Ref.rice)","quantityG":5000.004}"#)),
                ("appios/meals", meal(#"{"foodID":"\#(Ref.egg)","foodPortionID":"\#(Ref.eggPortion)","portionCount":0.004}"#)),
                ("appios/meals", meal(#"{"foodID":"\#(Ref.rice)","quantityG":100,"estimatedG":-0.004}"#, origin: "photo")),
                ("appios/foods", customFood("Bornes", kcal: "900.0004", protein: "0", carbs: "0", fat: "100")),
                ("appios/foods", customFood("Bornes", kcal: "100", protein: "-0.00004", carbs: "20", fat: "2")),
                ("appios/foods", customFood("Bornes", kcal: "100", protein: "10", carbs: "10", fat: "2", extra: #","portions":[{"labelFr":"1 miette","grams":0.004}]"#)),
            ]
            for (path, body) in refused {
                #expect(try await call(app, .POST, path, body, token: t).status == .badRequest, "\(body)")
            }
            #expect(try await count(app, "SELECT COUNT(*) AS n FROM meal") == 0)
            #expect(try await count(app, "SELECT COUNT(*) AS n FROM food WHERE name_fr = 'Bornes'") == 0)
            // Les bornes elles-mêmes restent acceptées
            #expect(try await call(app, .POST, "appios/meals", meal(#"{"foodID":"\#(Ref.rice)","quantityG":1}"#), token: t).status == .created)
        }
    }
}
