import CoreGraphics

// Règle commune aux écrans à barre de boutons en bas (Welcome, consentement) :
// la barre passe dans le défilement quand elle mangerait l'écran.
enum ActionBarPlacement {
    // Une barre fixe ne doit pas manger plus d'un quart de la hauteur.
    static let maximumBarShare: CGFloat = 0.25

    // Vrai aux tailles d'accessibilité, ou quand la barre prendrait trop de place
    // (petit écran, Duo fermé, fenêtre réduite, texte grand).
    static func scrollsWithContent(
        isAccessibilitySize: Bool,
        availableHeight: CGFloat,
        actionsHeight: CGFloat
    ) -> Bool {
        if isAccessibilitySize { return true }
        guard availableHeight > 0 else { return false }
        return actionsHeight > availableHeight * maximumBarShare
    }
}
