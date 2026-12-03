import Foundation

extension Decimal {
    /// Arrondi au plus proche, 0,5 vers le haut (02-formules.md §5). Les valeurs arrondies ici sont positives :
    /// le mode `.plain` (moitié loin de zéro) donne donc bien « 0,5 vers le haut ».
    func rounded(scale: Int) -> Decimal {
        var value = self
        var result = Decimal()
        NSDecimalRound(&result, &value, scale, .plain)
        return result
    }
}
