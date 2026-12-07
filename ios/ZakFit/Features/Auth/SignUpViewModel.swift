import Foundation
import Observation

// Erreur affichée sous un champ de l'inscription. Textes de Figma (38:417) quand ils existent.
enum SignUpFieldError: Equatable, Sendable {
    case firstNameMissing
    case lastNameMissing
    case nameTooLong
    case invalidEmail
    case emailTaken
    case passwordTooShort
    case passwordMissingLetter
    case passwordMissingDigit
    case passwordTooLong
    case confirmationMissing
    case passwordMismatch

    var message: LocalizedStringResource {
        switch self {
        case .firstNameMissing:
            LocalizedStringResource("Indique ton prénom.", comment: "Erreur sous le champ Prénom de l'inscription, laissé vide.")
        case .lastNameMissing:
            LocalizedStringResource("Indique ton nom.", comment: "Erreur sous le champ Nom de l'inscription, laissé vide.")
        case .nameTooLong:
            LocalizedStringResource("50 caractères au plus.", comment: "Erreur sous le champ Prénom ou Nom : trop long.")
        case .invalidEmail:
            LocalizedStringResource("Format attendu : nom@domaine.fr", comment: "Erreur sous le champ email : format invalide. Texte de la maquette, sans point final.")
        case .emailTaken:
            ConflictReason.emailTaken.message
        case .passwordTooShort:
            LocalizedStringResource("Il faut au moins 8 caractères.", comment: "Erreur sous le mot de passe : moins de 8 caractères.")
        case .passwordMissingLetter:
            LocalizedStringResource("Il manque au moins une lettre.", comment: "Erreur sous le mot de passe : aucune lettre.")
        case .passwordMissingDigit:
            LocalizedStringResource("Il manque au moins un chiffre.", comment: "Erreur sous le mot de passe : aucun chiffre. Texte de la maquette.")
        case .passwordTooLong:
            LocalizedStringResource("Mot de passe trop long : 72 caractères au plus, une lettre accentuée compte pour 2.", comment: "Erreur sous le mot de passe : plus de 72 octets UTF-8 (limite de bcrypt).")
        case .confirmationMissing:
            LocalizedStringResource("Retape ton mot de passe.", comment: "Erreur sous la confirmation du mot de passe, laissée vide.")
        case .passwordMismatch:
            LocalizedStringResource("Les deux mots de passe sont différents.", comment: "Erreur sous la confirmation : différente du mot de passe. Texte de la maquette.")
        }
    }
}

// Règles RG01 et RG02, les mêmes que l'API (AccountRules), vérifiées avant tout envoi.
enum SignUpRules {
    static func nameError(_ value: String, missing: SignUpFieldError) -> SignUpFieldError? {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return missing }
        // La base compte les points de code, comme l'API.
        if trimmed.unicodeScalars.count > 50 { return .nameTooLong }
        return nil
    }

    static func emailError(_ value: String) -> SignUpFieldError? {
        let email = value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard email.unicodeScalars.count <= 254,
              let at = email.firstIndex(of: "@"),
              email[..<at].count <= 64,
              email.wholeMatch(of: emailPattern) != nil else {
            return .invalidEmail
        }
        return nil
    }

    static func passwordError(_ value: String) -> SignUpFieldError? {
        if value.count < 8 { return .passwordTooShort }
        if !value.contains(where: \.isLetter) { return .passwordMissingLetter }
        if !value.contains(where: \.isNumber) { return .passwordMissingDigit }
        if value.utf8.count > 72 { return .passwordTooLong }
        return nil
    }

    static func confirmationError(_ confirmation: String, password: String) -> SignUpFieldError? {
        if confirmation.isEmpty { return .confirmationMissing }
        if confirmation != password { return .passwordMismatch }
        return nil
    }

    // Partie locale et domaine à au moins deux libellés, comme le validateur email de Vapor.
    nonisolated(unsafe) private static let emailPattern = /[a-z0-9!#$%&'*+\/=?^_`{|}~-]+(\.[a-z0-9!#$%&'*+\/=?^_`{|}~-]+)*@([a-z0-9]([a-z0-9-]*[a-z0-9])?\.)+[a-z0-9]([a-z0-9-]*[a-z0-9])?/
}

@MainActor
@Observable
final class SignUpViewModel {
    enum Field: Hashable, CaseIterable {
        case firstName
        case lastName
        case email
        case password
        case passwordConfirmation
    }

    // Un champ déjà en erreur se revalide à chaque frappe : l'erreur disparaît dès qu'elle est corrigée.
    var firstName = "" { didSet { revalidateIfShown(.firstName) } }
    var lastName = "" { didSet { revalidateIfShown(.lastName) } }
    var email = "" { didSet { revalidateIfShown(.email) } }
    var password = "" {
        didSet {
            revalidateIfShown(.password)
            revalidateIfShown(.passwordConfirmation)
        }
    }
    var passwordConfirmation = "" { didSet { revalidateIfShown(.passwordConfirmation) } }
    var isAdult = false

    private(set) var errors: [Field: SignUpFieldError] = [:]
    private(set) var submitError: AppError?
    private(set) var isSubmitting = false

    @ObservationIgnored private let authRepository: any AuthRepository

    init(authRepository: any AuthRepository) {
        self.authRepository = authRepository
    }

    // Désactivé tant qu'une erreur est affichée ou que la case n'est pas cochée (38:434).
    var canSubmit: Bool {
        errors.isEmpty && isAdult && !isSubmitting
    }

    func error(for field: Field) -> SignUpFieldError? {
        errors[field]
    }

    // Validation à la sortie du champ. Un champ vide qu'on ne fait que traverser n'affiche rien.
    func fieldDidLoseFocus(_ field: Field) {
        guard !value(of: field).isEmpty || errors[field] != nil else { return }
        validate(field)
    }

    // Renvoie l'email du compte créé, pour préremplir la connexion ; nil si rien n'a été créé.
    func submit() async -> String? {
        guard !isSubmitting else { return nil }
        submitError = nil
        for field in Field.allCases { validate(field) }
        guard errors.isEmpty, isAdult else { return nil }

        isSubmitting = true
        defer { isSubmitting = false }
        let trimmedEmail = email.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            _ = try await authRepository.register(
                firstName: firstName.trimmingCharacters(in: .whitespacesAndNewlines),
                lastName: lastName.trimmingCharacters(in: .whitespacesAndNewlines),
                email: trimmedEmail,
                password: password,
                passwordConfirmation: passwordConfirmation
            )
            return trimmedEmail
        } catch AppError.conflict(reason: .emailTaken) {
            errors[.email] = .emailTaken
        } catch let error as AppError {
            submitError = error
        } catch {
            // Tâche annulée : l'écran a disparu, rien à afficher.
        }
        return nil
    }

    private func value(of field: Field) -> String {
        switch field {
        case .firstName: firstName
        case .lastName: lastName
        case .email: email
        case .password: password
        case .passwordConfirmation: passwordConfirmation
        }
    }

    private func validate(_ field: Field) {
        let error: SignUpFieldError? = switch field {
        case .firstName: SignUpRules.nameError(firstName, missing: .firstNameMissing)
        case .lastName: SignUpRules.nameError(lastName, missing: .lastNameMissing)
        case .email: SignUpRules.emailError(email)
        case .password: SignUpRules.passwordError(password)
        case .passwordConfirmation: SignUpRules.confirmationError(passwordConfirmation, password: password)
        }
        errors[field] = error
    }

    private func revalidateIfShown(_ field: Field) {
        if errors[field] != nil { validate(field) }
    }
}
