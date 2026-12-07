import Foundation

// Sur iPhone, une entrée du Trousseau survit à la suppression de l'app. Au premier lancement
// après une installation, on efface le jeton laissé par l'installation précédente.
// Le drapeau dit seulement que la purge a eu lieu : ce n'est pas une donnée de l'utilisateur.
enum FirstLaunchTokenPurge {
    static let flagKey = "didPurgeTokenAfterInstall"

    // À appeler au démarrage, avant de lire le jeton. Le drapeau n'est posé qu'après un effacement réussi.
    static func run(defaults: UserDefaults, tokenStore: any TokenStore) throws {
        guard !defaults.bool(forKey: flagKey) else { return }
        try tokenStore.deleteToken()
        markDone(defaults: defaults)
    }

    // Un jeton enregistré après la purge (connexion) a remplacé celui d'avant : la purge n'a plus
    // lieu d'être, même si elle avait échoué. Sans cela, elle effacerait la nouvelle session au lancement suivant.
    static func markDone(defaults: UserDefaults) {
        defaults.set(true, forKey: flagKey)
    }
}
