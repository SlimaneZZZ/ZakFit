import Vapor

struct UpdatePasswordDTO: Content {
    let currentPassword: String
    let newPassword: String
    let newPasswordConfirmation: String
}
