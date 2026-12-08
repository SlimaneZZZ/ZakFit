import Vapor

/// Taille maximale du corps des 3 routes d'import de Santé (séances, pesées, énergie active).
/// La limite par défaut de Vapor (16 Ko) refusait en 413 un lot bien en dessous des 500 éléments permis
/// (relecture du lot C du jalon 3, C1, 08/12) : 500 séances font environ 86 Ko.
enum HealthImportBody {
    static let maxSize: ByteCount = "256kb"
}
