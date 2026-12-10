import Foundation
import Testing
@testable import ZakFit

// Favoris (lot 4) : partir d'un favori (brouillon `origin = favorite`, lignes archivées retirées), enregistrer un repas
// comme favori (nom prérempli, 409 qui garde la saisie), renommer et supprimer.
@MainActor
struct FavoriteMealsTests {
    private let today = LocalDate("2026-12-08")!

    // MARK: - Corrections de la relecture du lot 4

    // I1 : les deux 409 d'un favori. L'API n'envoie pas de code : seul le texte exact de LinesError.archivedFood
    // donne « aliment archivé » ; tout autre 409 de ces routes garde le sens de la route (nom pris).
    @Test(arguments: [
        ("POST", "L'aliment « Biscuit four » est archivé : il ne s'ajoute plus à un repas ni à un favori.", ConflictReason.favoriteArchivedFood),
        ("PATCH", "L'aliment « Biscuit four » est archivé : il ne s'ajoute plus à un repas ni à un favori.", .favoriteArchivedFood),
        ("POST", "Tu as déjà un favori de ce nom.", .favoriteNameTaken),
        ("PATCH", "Tu as déjà un favori de ce nom.", .favoriteNameTaken),
        // Texte voisin, mais pas celui de l'API : le sens de la route.
        ("POST", "L'aliment « Biscuit four » est introuvable.", .favoriteNameTaken),
        ("POST", "", .favoriteNameTaken),
    ])
    func favoriteConflictsAreToldApart(method: String, reason: String, expected: ConflictReason) {
        // POST /appios/favorite-meals et PATCH /appios/favorite-meals/{id} portent le même sens du 409.
        let path = method == "POST" ? "/appios/favorite-meals" : "/appios/favorite-meals/\(UUID().uuidString.lowercased())"
        let data = Data(Fixtures.errorJSON(reason).utf8)

        #expect(APIClient.error(forStatus: 409, data: data, path: path, conflictReason: .favoriteNameTaken) == .conflict(reason: expected))
        // Sans corps lisible : le sens de la route.
        #expect(APIClient.error(forStatus: 409, data: Data(), path: path, conflictReason: .favoriteNameTaken) == .conflict(reason: .favoriteNameTaken))
    }

    // La lecture ne vaut que pour les favoris : le 409 d'un repas garde son sens, quel que soit le texte.
    @Test func mealConflictKeepsItsRouteMeaning() {
        let data = Data(Fixtures.errorJSON("Tu as déjà un favori de ce nom.").utf8)
        #expect(APIClient.error(forStatus: 409, data: data, path: "/appios/meals", conflictReason: .archivedFood) == .conflict(reason: .archivedFood))
    }

}
