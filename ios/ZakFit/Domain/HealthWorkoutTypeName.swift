import HealthKit

// Noms texte des types de séance de Santé, et table inverse pour l'écriture (RG33).
// L'API reçoit le nom du cas Swift de HKWorkoutActivityType (`"running"`, `"golf"`…) : l'énum n'a pas de nom texte,
// d'où cette table. La traduction vers le Compendium se fait côté API (HealthWorkoutMapping, décision Q1).
enum HealthWorkoutTypeName {
    // Nom envoyé pour un type absent de la table (nouveau cas d'iOS, cas déprécié) : l'API l'écarte (skippedUnmapped).
    static let unknown = "unknown"

    // Nom du cas Swift. Les cas dépréciés (dance, danceInspiredTraining, mixedMetabolicCardioTraining) sont absents.
    static func name(for type: HKWorkoutActivityType) -> String {
        names[type] ?? unknown
    }

    // Type Santé d'une séance saisie dans ZakFit, d'après le code Compendium de son type (écriture, RG33).
    // Les 18 lignes de la table de l'API, plus les autres intensités du référentiel ; sinon `.other`.
    static func activityType(forCompendiumCode code: String) -> HKWorkoutActivityType {
        compendiumToHealth[code] ?? .other
    }

    static let compendiumToHealth: [String: HKWorkoutActivityType] = [
        "17152": .walking,                          // Marche lente
        "17190": .walking,                          // Marche modérée
        "17200": .walking,                          // Marche rapide
        "17080": .hiking,                           // Randonnée
        "12030": .running,                          // Course lente
        "12050": .running,                          // Course modérée
        "12070": .running,                          // Course rapide
        "01010": .cycling,                          // Vélo loisir
        "01040": .cycling,                          // Vélo soutenu
        "18240": .swimming,                         // Natation
        "02071": .rowing,                           // Rameur
        "02048": .elliptical,                       // Elliptique
        "02214": .highIntensityIntervalTraining,    // HIIT
        "15551": .jumpRope,                         // Corde à sauter
        "02054": .traditionalStrengthTraining,      // Musculation
        "02050": .traditionalStrengthTraining,      // Musculation intense
        "02035": .crossTraining,                    // Circuit training
        "02175": .yoga,                             // Yoga
        "02105": .pilates,                          // Pilates
        "15610": .soccer,                           // Football
        "15055": .basketball,                       // Basket
        "15675": .tennis,                           // Tennis
        "03025": .socialDance,                      // Danse
        "15110": .boxing,                           // Boxe (sac)
    ]

    private static let names: [HKWorkoutActivityType: String] = [
        .americanFootball: "americanFootball",
        .archery: "archery",
        .australianFootball: "australianFootball",
        .badminton: "badminton",
        .baseball: "baseball",
        .basketball: "basketball",
        .bowling: "bowling",
        .boxing: "boxing",
        .climbing: "climbing",
        .cricket: "cricket",
        .crossTraining: "crossTraining",
        .curling: "curling",
        .cycling: "cycling",
        .elliptical: "elliptical",
        .equestrianSports: "equestrianSports",
        .fencing: "fencing",
        .fishing: "fishing",
        .functionalStrengthTraining: "functionalStrengthTraining",
        .golf: "golf",
        .gymnastics: "gymnastics",
        .handball: "handball",
        .hiking: "hiking",
        .hockey: "hockey",
        .hunting: "hunting",
        .lacrosse: "lacrosse",
        .martialArts: "martialArts",
        .mindAndBody: "mindAndBody",
        .paddleSports: "paddleSports",
        .play: "play",
        .preparationAndRecovery: "preparationAndRecovery",
        .racquetball: "racquetball",
        .rowing: "rowing",
        .rugby: "rugby",
        .running: "running",
        .sailing: "sailing",
        .skatingSports: "skatingSports",
        .snowSports: "snowSports",
        .soccer: "soccer",
        .softball: "softball",
        .squash: "squash",
        .stairClimbing: "stairClimbing",
        .surfingSports: "surfingSports",
        .swimming: "swimming",
        .tableTennis: "tableTennis",
        .tennis: "tennis",
        .trackAndField: "trackAndField",
        .traditionalStrengthTraining: "traditionalStrengthTraining",
        .volleyball: "volleyball",
        .walking: "walking",
        .waterFitness: "waterFitness",
        .waterPolo: "waterPolo",
        .waterSports: "waterSports",
        .wrestling: "wrestling",
        .yoga: "yoga",
        .barre: "barre",
        .coreTraining: "coreTraining",
        .crossCountrySkiing: "crossCountrySkiing",
        .downhillSkiing: "downhillSkiing",
        .flexibility: "flexibility",
        .highIntensityIntervalTraining: "highIntensityIntervalTraining",
        .jumpRope: "jumpRope",
        .kickboxing: "kickboxing",
        .pilates: "pilates",
        .snowboarding: "snowboarding",
        .stairs: "stairs",
        .stepTraining: "stepTraining",
        .wheelchairWalkPace: "wheelchairWalkPace",
        .wheelchairRunPace: "wheelchairRunPace",
        .taiChi: "taiChi",
        .mixedCardio: "mixedCardio",
        .handCycling: "handCycling",
        .discSports: "discSports",
        .fitnessGaming: "fitnessGaming",
        .cardioDance: "cardioDance",
        .socialDance: "socialDance",
        .pickleball: "pickleball",
        .cooldown: "cooldown",
        .swimBikeRun: "swimBikeRun",
        .transition: "transition",
        .underwaterDiving: "underwaterDiving",
        .other: "other",
    ]
}
