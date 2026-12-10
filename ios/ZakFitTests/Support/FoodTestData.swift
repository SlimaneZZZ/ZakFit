import Foundation
@testable import ZakFit

enum FoodTestData {
    // Égalité de valeur de deux Decimal. Sur le simulateur, `==` a répondu faux pour 99 + 70 face à 169
    // (représentations différentes de la même valeur) : la différence nulle ne dépend pas de la représentation.
    static func same(_ lhs: Decimal, _ rhs: Decimal) -> Bool {
        (lhs - rhs).isZero
    }
}
