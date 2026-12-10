import Foundation
import Observation

// Compte (décision Q5, Figma 40:1157) : un seul ViewModel pour les deux écrans du compte.
// « Compte et mot de passe » : prénom, nom, email, puis changement du mot de passe à part.
// « Supprimer mon compte » (RG43) : confirmé par le mot de passe. Réussi, la session se ferme et l'app revient
// à l'accueil. Mot de passe faux (400) : un message, la session continue.
@MainActor
@Observable
final class AccountViewModel {
    var firstName: String
    var lastName: String
    var email: String
    var currentPassword = ""
    var newPassword = ""
    var confirmation = ""

    private(set) var isSaving = false
    private(set) var error: AppError?
    private(set) var passwordError: AppError?
    private(set) var fieldErrors: [Field: LocalizedStringResource] = [:]
    private(set) var savedMessage: LocalizedStringResource?

    // Suppression du compte.
    var deletePassword = ""
    private(set) var isDeleting = false
    private(set) var deleteError: AppError?
    private(set) var deletePasswordError: LocalizedStringResource?

    enum Field: Hashable {
        case firstName, lastName, email, currentPassword, newPassword, confirmation
    }

    private let service: ProfileService
    private let session: SessionStore
    private var original: UserProfile?

    init(service: ProfileService, session: SessionStore) {
        self.service = service
        self.session = session
        if let profile = session.user {
            original = profile
            firstName = profile.firstName
            lastName = profile.lastName
            email = profile.email
        } else {
            firstName = ""
            lastName = ""
            email = ""
        }
    }

    private func trimmed(_ text: String) -> String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    var hasProfileChanges: Bool {
        guard let original else { return false }
        return trimmed(firstName) != original.firstName || trimmed(lastName) != original.lastName
            || trimmed(email).lowercased() != original.email.lowercased()
    }

    var canSaveProfile: Bool { hasProfileChanges && !isSaving }
    var canChangePassword: Bool { !currentPassword.isEmpty && !newPassword.isEmpty && !confirmation.isEmpty && !isSaving }

    // Seuls les champs changés sont envoyés (PATCH). Noms de 1 à 50 caractères, email au bon format.
    func saveProfile() async {
        guard canSaveProfile, let original else { return }
        error = nil
        savedMessage = nil
        fieldErrors = [:]
        let first = trimmed(firstName), last = trimmed(lastName), mail = trimmed(email)
        if !(1...50).contains(first.count) {
            fieldErrors[.firstName] = LocalizedStringResource("De 1 à 50 caractères.", comment: "Erreur : longueur d'un nom.")
        }
        if !(1...50).contains(last.count) {
            fieldErrors[.lastName] = LocalizedStringResource("De 1 à 50 caractères.", comment: "Erreur : longueur d'un nom.")
        }
        if !Self.looksLikeEmail(mail) {
            fieldErrors[.email] = LocalizedStringResource("Format attendu : nom@domaine.fr", comment: "Erreur : email mal formé.")
        }
        guard fieldErrors.isEmpty else { return }
        isSaving = true
        defer { isSaving = false }
        do {
            let profile = try await service.updateProfile(
                firstName: first == original.firstName ? nil : first,
                lastName: last == original.lastName ? nil : last,
                email: mail.lowercased() == original.email.lowercased() ? nil : mail
            )
            self.original = profile
            session.updateProfile(profile)
            savedMessage = LocalizedStringResource("Ton compte est à jour.", comment: "Confirmation : prénom, nom ou email enregistrés.")
        } catch AppError.conflict(reason: .emailTaken) {
            fieldErrors[.email] = ConflictReason.emailTaken.message
        } catch let error as AppError {
            if !session.handle(error) { self.error = error }
        } catch {}
    }

    // 8 caractères au moins, une lettre et un chiffre (RG02), confirmation identique.
    func changePassword() async {
        guard canChangePassword else { return }
        passwordError = nil
        savedMessage = nil
        fieldErrors = [:]
        if !Self.isStrong(newPassword) {
            fieldErrors[.newPassword] = LocalizedStringResource("Au moins 8 caractères, dont une lettre et un chiffre.", comment: "Erreur : mot de passe trop faible (RG02).")
        }
        if newPassword != confirmation {
            fieldErrors[.confirmation] = LocalizedStringResource("Les deux mots de passe sont différents.", comment: "Erreur : confirmation du mot de passe.")
        }
        guard fieldErrors.isEmpty else { return }
        isSaving = true
        defer { isSaving = false }
        do {
            try await service.changePassword(current: currentPassword, new: newPassword, confirmation: confirmation)
            currentPassword = ""
            newPassword = ""
            confirmation = ""
            savedMessage = LocalizedStringResource("Ton mot de passe est changé.", comment: "Confirmation : mot de passe changé.")
        } catch AppError.validation {
            fieldErrors[.currentPassword] = LocalizedStringResource("Mot de passe actuel incorrect, ou nouveau mot de passe refusé.", comment: "Erreur 400 du changement de mot de passe.")
        } catch let error as AppError {
            if !session.handle(error) { passwordError = error }
        } catch {}
    }

    // MARK: Suppression du compte

    var canDelete: Bool { !deletePassword.isEmpty && !isDeleting }

    func delete() async {
        guard canDelete else { return }
        isDeleting = true
        defer { isDeleting = false }
        deleteError = nil
        deletePasswordError = nil
        do {
            try await service.deleteAccount(password: deletePassword)
            deletePassword = ""
            session.didDeleteAccount()
        } catch AppError.validation {
            deletePasswordError = LocalizedStringResource("Le mot de passe est incorrect.", comment: "Erreur sous le champ de la suppression du compte (400).")
        } catch let error as AppError {
            if !session.handle(error) { deleteError = error }
        } catch {}
    }

    // MARK: Outils

    static func looksLikeEmail(_ text: String) -> Bool {
        let parts = text.split(separator: "@", omittingEmptySubsequences: false)
        guard parts.count == 2, !parts[0].isEmpty, parts[1].contains("."), !text.contains(" ") else { return false }
        return !parts[1].hasPrefix(".") && !parts[1].hasSuffix(".")
    }

    static func isStrong(_ password: String) -> Bool {
        password.count >= 8 && password.contains(where: \.isLetter) && password.contains(where: \.isNumber)
    }
}
