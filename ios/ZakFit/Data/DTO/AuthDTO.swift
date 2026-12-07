import Foundation

// Corps de POST /auth/register. `adultDeclared` vaut toujours true : l'écran ne l'envoie qu'une fois la case cochée (RG12).
struct RegisterRequest: Encodable, Sendable {
    let lastName: String
    let firstName: String
    let email: String
    let password: String
    let passwordConfirmation: String
    let adultDeclared: Bool
    let timeZone: String
}

// Corps de POST /auth/login. Le fuseau de l'appareil met à jour le profil (RG23).
struct LoginRequest: Encodable, Sendable {
    let email: String
    let password: String
    let timeZone: String
}

struct LoginResponse: Decodable, Sendable {
    let token: String
    let expiresAt: Date
    let user: ProfileResponse
}
