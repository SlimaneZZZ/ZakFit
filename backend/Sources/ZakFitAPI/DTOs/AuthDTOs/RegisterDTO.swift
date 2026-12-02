import Vapor

struct RegisterDTO: Content {
    let lastName: String
    let firstName: String
    let email: String
    let password: String
    let passwordConfirmation: String
    let adultDeclared: Bool
    let timeZone: String?
}
