import Foundation
import Vapor

/// Contrôles des champs du compte, partagés par l'inscription et le profil (RG01, RG02, RG23)
enum AccountRules {
    /// RG01 : espaces retirés, minuscules, format valide, 254 caractères au plus
    static func normalizedEmail(_ raw: String) throws -> String {
        let email = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard email.unicodeScalars.count <= 254, !Validator<String>.email.validate(email).isFailure else {
            throw UsersError.invalidEmail
        }
        return email
    }

    /// Nom ou prénom : espaces retirés, 1 à 50 caractères
    static func name(_ raw: String, field: String) throws -> String {
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        // MariaDB compte les points de code : « é » décomposé ou un émoji famille en valent plusieurs
        guard (1...50).contains(value.unicodeScalars.count) else { throw UsersError.invalidName(field: field) }
        return value
    }

    /// RG02 : 8 caractères au moins, une lettre et un chiffre, 72 octets UTF-8 au plus (limite de bcrypt)
    static func checkPassword(_ password: String, confirmation: String) throws {
        guard password.count >= 8,
              password.contains(where: \.isLetter),
              password.contains(where: \.isNumber) else {
            throw UsersError.weakPassword
        }
        guard password.utf8.count <= 72 else { throw UsersError.passwordTooLong }
        guard password == confirmation else { throw UsersError.passwordMismatch }
    }

    /// RG23 : nom IANA connu, 64 caractères au plus
    static func timeZone(_ raw: String) throws -> String {
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard value.unicodeScalars.count <= 64, TimeZone(identifier: value) != nil else { throw UsersError.invalidTimeZone }
        return value
    }

    /// Une violation de l'index unique de l'email, levée par la base (deux inscriptions simultanées)
    static func isDuplicateEmail(_ error: any Error) -> Bool {
        String(reflecting: error).contains("uq_user_email")
    }
}
