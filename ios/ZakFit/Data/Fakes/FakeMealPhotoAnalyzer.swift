import CoreGraphics
import Foundation
import Synchronization

#if DEBUG
// Faux analyseur de photo, pour les tests et les aperçus : réponse fixée, attente facultative, appels comptés.
final class FakeMealPhotoAnalyzer: MealPhotoAnalyzing {
    private struct State {
        var result: Result<MealPhotoAnalysis, MealPhotoAnalysisError>
        var delay: Duration
        var callCount = 0
        var lastImageSize: (width: Int, height: Int)?
    }

    let isAvailable: Bool
    private let state: Mutex<State>

    init(
        isAvailable: Bool = true,
        result: Result<MealPhotoAnalysis, MealPhotoAnalysisError> = .success(.sample),
        delay: Duration = .zero
    ) {
        self.isAvailable = isAvailable
        state = Mutex(State(result: result, delay: delay))
    }

    var callCount: Int { state.withLock { $0.callCount } }
    var lastImageSize: (width: Int, height: Int)? { state.withLock { $0.lastImageSize } }

    func setResult(_ result: Result<MealPhotoAnalysis, MealPhotoAnalysisError>, delay: Duration = .zero) {
        state.withLock {
            $0.result = result
            $0.delay = delay
        }
    }

    func analyze(_ image: CGImage) async throws -> MealPhotoAnalysis {
        let (result, delay) = state.withLock { state in
            state.callCount += 1
            state.lastImageSize = (image.width, image.height)
            return (state.result, state.delay)
        }
        if delay > .zero {
            try await Task.sleep(for: delay)
        }
        return try result.get()
    }
}

extension MealPhotoAnalysis {
    // Assiette d'exemple : deux aliments présents dans le faux catalogue, un absent (« brocoli »).
    static let sample = MealPhotoAnalysis(
        dish: "Poulet grillé, riz et brocolis",
        items: [
            Item(name: "poulet", estimatedG: 150),
            Item(name: "riz", estimatedG: 180),
            Item(name: "brocoli", estimatedG: 120),
        ]
    )
}
#endif
