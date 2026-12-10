import Foundation
import Observation

// Nouvel objectif d'activité (39:940), ou nouvelle valeur d'un objectif en cours (RG37 : nouvelle version).
@MainActor
@Observable
final class ActivityGoalEditorViewModel: Identifiable {
    let id = UUID()
    // Objectif modifié : seule la valeur change.
    let editedGoal: ActivityGoal?
    let categories: [ActivityGoalCategory]

    var metric: GoalMetric = .minutes {
        didSet {
            if !GoalPeriod.available(for: metric).contains(period) { period = .week }
        }
    }
    var period: GoalPeriod = .week
    var categoryID: UUID?
    var targetText = ""

    private(set) var isSaving = false
    private(set) var error: AppError?
    private(set) var targetError: LocalizedStringResource?
    private(set) var isSaved = false

    private let service: ActivityGoalService
    private let session: SessionStore

    init(
        goal: ActivityGoal?,
        categories: [ActivityGoalCategory],
        service: ActivityGoalService,
        session: SessionStore
    ) {
        editedGoal = goal
        self.categories = categories
        self.service = service
        self.session = session
        if let goal {
            metric = goal.metric
            period = goal.period
            categoryID = goal.categoryID
            targetText = String(goal.targetValue)
        }
    }

    var isEditing: Bool { editedGoal != nil }
    var availablePeriods: [GoalPeriod] { GoalPeriod.available(for: metric) }

    var unit: LocalizedStringResource {
        switch metric {
        case .sessions: LocalizedStringResource("séances", comment: "Unité d'un objectif d'activité en séances.")
        case .minutes: LocalizedStringResource("minutes", comment: "Unité d'un objectif d'activité en minutes.")
        case .kcal: LocalizedStringResource("kcal", comment: "Unité d'un objectif d'activité en kcal.")
        }
    }

    var canSave: Bool { !isSaving && !targetText.isEmpty }

    // Valeur entière strictement positive (RG37).
    func save() async {
        guard canSave else { return }
        error = nil
        targetError = nil
        guard let target = Int(targetText.trimmingCharacters(in: .whitespaces)), target > 0 else {
            targetError = LocalizedStringResource("Un nombre entier plus grand que 0.", comment: "Erreur : valeur d'un objectif d'activité (RG37).")
            return
        }
        isSaving = true
        defer { isSaving = false }
        do {
            if let editedGoal {
                _ = try await service.updateActivityGoal(id: editedGoal.id, targetValue: target)
            } else {
                _ = try await service.createActivityGoal(
                    ActivityGoalDraft(metric: metric, period: period, categoryID: categoryID, targetValue: target)
                )
            }
            isSaved = true
        } catch let error as AppError {
            if !session.handle(error) { self.error = error }
        } catch {}
    }
}
