import Vapor

/// Champs absents : inchangés. Au moins un champ.
struct UpdateProfileDTO: Content {
    let lastName: String?
    let firstName: String?
    let email: String?
}
