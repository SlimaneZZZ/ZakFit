import Foundation

// Accès à l'app Santé. Interface figée le 08/12 pour le jalon 3 :
// les lots Activités et Profil l'appellent, le lot HealthKit la réalise (HealthKitService).
// Sans HealthKit, sans autorisation ou sans consentement santé, les écritures renvoient nil, sans erreur.
protocol HealthService: Sendable {
    // HealthKit existe sur cet appareil (faux sur un appareil sans Santé).
    var isAvailable: Bool { get }

    // Demande l'autorisation type par type (bouton « Autoriser l'accès à Santé », 22:431).
    func requestAuthorization() async throws

    // Écrit une séance saisie dans ZakFit (RG33). Renvoie l'UUID HealthKit à envoyer à l'API
    // (PATCH /appios/activities/{id} avec healthUUID), ou nil si rien n'a été écrit.
    func saveWorkout(compendiumCode: String, start: Date, durationMin: Int, kcal: Double?) async throws -> UUID?

    // Écrit une pesée saisie dans ZakFit, avant le POST /appios/weigh-ins qui portera l'UUID (RG33, RG39).
    // Renvoie nil si rien n'a été écrit.
    func saveWeight(kg: Double, day: LocalDate, timeZone: TimeZone) async throws -> UUID?
}

// Réalisation sans Santé : ne lit ni n'écrit rien. Sert tant que HealthKit n'est pas branché.
struct UnavailableHealthService: HealthService {
    var isAvailable: Bool { false }
    func requestAuthorization() async throws {}
    func saveWorkout(compendiumCode: String, start: Date, durationMin: Int, kcal: Double?) async throws -> UUID? { nil }
    func saveWeight(kg: Double, day: LocalDate, timeZone: TimeZone) async throws -> UUID? { nil }
}
