import SwiftUI

extension ErrorBanner {
    // Le message vient du catalogue, sauf pour un compte bloqué ou suspendu :
    // le texte de l'API porte la date de fin du blocage (décision 4).
    init(error: AppError) {
        if case .forbidden(let reason?) = error, !reason.isEmpty {
            self.init(verbatim: reason)
        } else {
            self.init(error.message)
        }
    }
}
