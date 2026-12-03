/// RG33 : table fixe qui traduit un type de séance de Santé (nom du cas de `HKWorkoutActivityType`)
/// en code du Compendium du référentiel. Tout autre type est écarté (`skippedUnmapped`).
///
/// Proposition de 05-contrat-api.md §6, à valider par Slimane : c'est le seul endroit à changer.
enum HealthWorkoutMapping {
    static let compendiumCodes: [String: String] = [
        "walking": "17190",                         // Marche modérée
        "hiking": "17080",                          // Randonnée
        "running": "12050",                         // Course modérée
        "cycling": "01010",                         // Vélo loisir
        "swimming": "18240",                        // Natation
        "rowing": "02071",                          // Rameur
        "elliptical": "02048",                      // Elliptique
        "highIntensityIntervalTraining": "02214",   // HIIT
        "jumpRope": "15551",                        // Corde à sauter
        "traditionalStrengthTraining": "02054",     // Musculation
        "functionalStrengthTraining": "02054",      // Musculation
        "crossTraining": "02035",                   // Circuit training
        "yoga": "02175",                            // Yoga
        "pilates": "02105",                         // Pilates
        "soccer": "15610",                          // Football
        "basketball": "15055",                      // Basket
        "tennis": "15675",                          // Tennis
        "socialDance": "03025",                     // Danse
        "cardioDance": "03025",                     // Danse
        "boxing": "15110",                          // Boxe (sac)
    ]
}
