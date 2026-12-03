import Foundation

// Listes de valeurs des colonnes ENUM des activités (01-schema.sql). Les valeurs brutes sont celles de la base.

/// RG31 : calories saisies, estimées par MET, ou non renseignées
enum KcalStatus: String, Codable, Sendable {
    case entered, estimated, unknown
}

/// RG33, RG39 : saisie dans ZakFit ou importée de Santé
enum DataSource: String, Codable, Sendable {
    case manual, health
}

/// RG29 : classe d'intensité du Compendium
enum Difficulty: String, Codable, Sendable {
    case easy, moderate, hard
}

/// RG32 : tris de la liste des séances
enum ActivitySort: String, Sendable {
    case dateDesc = "date_desc"
    case dateAsc = "date_asc"
    case type
    case duration
}
