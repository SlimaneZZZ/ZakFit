import Testing
import UIKit
@testable import ZakFit

// Chaque pictogramme maison a son image dans le catalogue Pictograms de l'app.
struct PictogramTests {
    @Test(arguments: Pictogram.allCases)
    func imageIsInBundle(_ pictogram: Pictogram) {
        #expect(UIImage(named: pictogram.assetName) != nil, "Image manquante : \(pictogram.assetName)")
    }

    @Test func assetNamesFollowTheCatalogConvention() {
        #expect(Pictogram.notificationsOff.assetName == "picto-notifications-off")
        #expect(Pictogram.allCases.count == 16)
        #expect(Set(Pictogram.allCases.map(\.assetName)).count == Pictogram.allCases.count)
    }
}
