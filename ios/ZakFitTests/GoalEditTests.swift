import Foundation
import Testing
@testable import ZakFit

// Relecture logique I1 : « Modifier l'objectif » n'écrit rien à l'ouverture, et « Annuler » rend l'objectif d'avant.
@MainActor
struct GoalEditTests {
    private func editor(_ context: ProfileTestContext, current: CalorieGoal?, finished: @escaping @MainActor (CalorieGoal?) -> Void = { _ in }) -> QuestionnaireViewModel {
        QuestionnaireViewModel(
            mode: .editGoal,
            environment: context.environment,
            consentActive: true,
            currentGoal: current,
            onFinish: finished
        )
    }

    // Objectif saisi à 1 800 avec l'accord santé : l'écran s'ouvre sur 1 800, l'objectif reste saisi.
    @Test func manualGoalOpensOnItsValueWithoutWriting() async throws {
        let context = ProfileTestContext(calorieGoal: .manual(kcal: 1800))
        let viewModel = editor(context, current: .manual(kcal: 1800))

        await viewModel.load()

        #expect(viewModel.showsManualGoal)
        #expect(viewModel.manualKcalText == "1800")
        #expect(try await context.calorieGoals.fetchCalorieGoal() == .manual(kcal: 1800))
    }

    // « Annuler » tout de suite : rien n'est rendu à Objectifs, rien n'a changé.
    @Test func cancelKeepsTheManualGoal() async throws {
        let context = ProfileTestContext(calorieGoal: .manual(kcal: 1800))
        var finishedWith: CalorieGoal?? = .none
        let viewModel = editor(context, current: .manual(kcal: 1800)) { finishedWith = .some($0) }
        await viewModel.load()

        await viewModel.cancel()

        #expect(finishedWith == .some(nil))
        #expect(try await context.calorieGoals.fetchCalorieGoal() == .manual(kcal: 1800))
    }

    // Retour à l'objectif calculé (il est enregistré pour l'afficher), puis « Annuler » : 1 800 est réécrit.
    @Test func cancelAfterLookingAtTheComputedGoalRestoresTheManualGoal() async throws {
        let context = ProfileTestContext(calorieGoal: .manual(kcal: 1800))
        var finishedWith: CalorieGoal?
        let viewModel = editor(context, current: .manual(kcal: 1800)) { finishedWith = $0 }
        await viewModel.load()

        await viewModel.goBack()
        #expect(!viewModel.showsManualGoal)
        #expect(viewModel.computedGoal.loadedValue == .sampleComputed)
        #expect(try await context.calorieGoals.fetchCalorieGoal() == .sampleComputed)

        await viewModel.cancel()

        #expect(finishedWith == .manual(kcal: 1800))
        #expect(try await context.calorieGoals.fetchCalorieGoal() == .manual(kcal: 1800))
    }

    // Objectif déjà calculé : l'écran s'ouvre sur le calcul, comme avant.
    @Test func computedGoalStillOpensOnTheComputation() async {
        let context = ProfileTestContext(calorieGoal: .sampleComputed)
        let viewModel = editor(context, current: .sampleComputed)

        await viewModel.load()

        #expect(!viewModel.showsManualGoal)
        #expect(viewModel.computedGoal.loadedValue == .sampleComputed)
    }
}
