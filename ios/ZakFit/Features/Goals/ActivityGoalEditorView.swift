import SwiftUI

// Nouvel objectif d'activité (Figma 39:940) : métrique, période (« Par séance » pour les kcal, décision Q7),
// catégorie facultative et valeur visée. En modification, seule la valeur change (RG37).
struct ActivityGoalEditorView: View {
    @State private var viewModel: ActivityGoalEditorViewModel
    @Environment(\.dismiss) private var dismiss
    @FocusState private var targetFocused: Bool?

    init(viewModel: ActivityGoalEditorViewModel) {
        _viewModel = State(initialValue: viewModel)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Spacing.lg) {
                    if let error = viewModel.error {
                        ErrorBanner(error: error)
                    }
                    VStack(alignment: .leading, spacing: Spacing.xs) {
                        Text("Mesure")
                            .font(AppFont.headline)
                            .foregroundStyle(.textPrimary)
                        Picker("Mesure", selection: $viewModel.metric) {
                            ForEach(GoalMetric.allCases) { metric in
                                Text(metric.title).tag(metric)
                            }
                        }
                        .pickerStyle(.segmented)
                        .accessibilityIdentifier("activityGoal.metric")

                        Picker("Période", selection: $viewModel.period) {
                            ForEach(viewModel.availablePeriods) { period in
                                Text(period.title).tag(period)
                            }
                        }
                        .pickerStyle(.segmented)
                        .accessibilityIdentifier("activityGoal.period")
                    }
                    .disabled(viewModel.isEditing)

                    Picker(selection: $viewModel.categoryID) {
                        Text("Toutes les activités").tag(UUID?.none)
                        ForEach(viewModel.categories) { category in
                            Text(verbatim: category.name.localized).tag(Optional(category.id))
                        }
                    } label: {
                        Text("Catégorie")
                            .font(AppFont.body)
                            .foregroundStyle(.textPrimary)
                    }
                    .pickerStyle(.navigationLink)
                    .frame(minHeight: Metrics.minTapTarget)
                    .card(padding: Spacing.sm)
                    .disabled(viewModel.isEditing)
                    .accessibilityIdentifier("activityGoal.category")

                    VStack(alignment: .leading, spacing: Spacing.xxs) {
                        LabeledField(
                            "Valeur visée",
                            text: $viewModel.targetText,
                            prompt: LocalizedStringResource("150", comment: "Exemple de valeur visée d'un objectif d'activité."),
                            errorMessage: viewModel.targetError,
                            focus: $targetFocused,
                            equals: true
                        )
                        .keyboardType(.numberPad)
                        .accessibilityIdentifier("activityGoal.target")
                        Text(viewModel.unit)
                            .font(AppFont.footnote)
                            .foregroundStyle(.textSecondary)
                    }

                    if viewModel.isEditing {
                        Text("La nouvelle valeur vaut à partir d'aujourd'hui. Les jours passés gardent l'ancienne.")
                            .font(AppFont.footnote)
                            .foregroundStyle(.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(Spacing.screenMargin)
                .frame(maxWidth: 640)
                .frame(maxWidth: .infinity)
            }
            .background(.bgGrouped)
            .navigationTitle(viewModel.isEditing ? Text("Modifier l'objectif") : Text("Nouvel objectif"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Annuler", systemImage: "xmark") { dismiss() }
                        .accessibilityIdentifier("activityGoal.cancel")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Enregistrer", systemImage: "checkmark") {
                        Task { await viewModel.save() }
                    }
                    .disabled(!viewModel.canSave)
                    .accessibilityIdentifier("activityGoal.save")
                }
            }
            .onChange(of: viewModel.isSaved) { _, saved in
                if saved { dismiss() }
            }
        }
    }
}

#if DEBUG
#Preview("Activity goal editor") {
    let environment = AppEnvironment.preview(signedIn: true, sessionState: .signedIn(.sample))
    ActivityGoalEditorView(viewModel: ActivityGoalEditorViewModel(
        goal: nil,
        categories: ActivityGoalCategory.samples,
        repository: environment.activityGoalRepository,
        session: environment.session
    ) {})
}
#endif
