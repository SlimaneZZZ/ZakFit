import Charts
import SwiftUI

// Écran Poids (Figma 39:1016) : dernière pesée et écart, courbe sur 1 mois, 3 mois ou 1 an, liste
// (cœur pour une pesée venue de Santé) et « Ajouter la pesée du jour ».
struct WeightView: View {
    @State private var viewModel: WeightViewModel
    @State private var showsEntry = false
    // Visite sans compte : la pesée ouvre l'invitation à créer un compte.
    @Environment(\.writeAccess) private var writeAccess

    init(viewModel: WeightViewModel) {
        _viewModel = State(initialValue: viewModel)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.md) {
                content
            }
            .padding(.horizontal, Spacing.screenMargin)
            .padding(.bottom, Spacing.lg)
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
        }
        .background(.bgGrouped)
        .navigationTitle("Poids")
        .safeAreaBar(edge: .bottom) {
            if viewModel.consentActive {
                Button("Ajouter la pesée du jour") {
                    writeAccess.perform {
                        viewModel.prepareEntry()
                        showsEntry = true
                    }
                }
                .buttonStyle(.primaryAction)
                .padding(.horizontal, Spacing.screenMargin)
                .padding(.bottom, Spacing.xs)
                .frame(maxWidth: 640)
                .accessibilityIdentifier("weight.add")
            }
        }
        .task(id: viewModel.range) { await viewModel.load() }
        .refreshable { await viewModel.load() }
        .sheet(isPresented: $showsEntry) {
            WeighInEntrySheet(viewModel: viewModel)
        }
    }

    @ViewBuilder
    private var content: some View {
        switch viewModel.state {
        case .idle, .loading:
            ProgressView().frame(maxWidth: .infinity, minHeight: 200)
        case .failed(.conflict(reason: .healthConsentRequired)):
            ContentUnavailableView {
                Label { Text("Pesées indisponibles") } icon: { ScaledPictogramView(.scale, size: PictogramSize.emptyState, relativeTo: .largeTitle) }
            } description: {
                Text("Les pesées sont des données de santé : elles demandent ton accord, dans Réglages › Données de santé.")
            }
        case .failed(let error):
            ErrorBanner(error: error)
            Button("Réessayer") { Task { await viewModel.load() } }
                .buttonStyle(.secondaryAction)
        case .loaded(let weighIns):
            if let note = savedNote {
                note
            }
            WeightHeader(latest: viewModel.latest, change: viewModel.change, range: viewModel.range)
            Picker("Plage", selection: $viewModel.range) {
                ForEach(WeightRange.allCases) { range in
                    Text(range.title).tag(range)
                }
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("weight.range")
            if weighIns.isEmpty {
                Text("Aucune pesée sur cette période.")
                    .font(AppFont.body)
                    .foregroundStyle(.textSecondary)
                    .frame(maxWidth: .infinity, minHeight: 120)
                    .card()
            } else {
                WeightChart(weighIns: weighIns)
                    .frame(height: 180)
                    .card()
                VStack(spacing: 0) {
                    ForEach(weighIns) { weighIn in
                        WeighInRow(weighIn: weighIn)
                        if weighIn.id != weighIns.last?.id {
                            Divider().padding(.leading, Spacing.md)
                        }
                    }
                }
                .card(padding: 0)
            }
        }
    }

    private var savedNote: (some View)? {
        viewModel.savedWeighIn.map { _ in
            Label {
                Text(viewModel.healthWriteFailed
                    ? "Pesée enregistrée. Elle n'a pas pu être écrite dans Santé."
                    : "Pesée enregistrée.")
                    .fixedSize(horizontal: false, vertical: true)
            } icon: {
                Image(systemName: "checkmark.circle.fill")
            }
            .font(AppFont.footnote)
            .foregroundStyle(.statusSuccessText)
            .padding(Spacing.sm)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.statusSuccessSoft, in: .rect(cornerRadius: Radius.banner, style: .continuous))
            .accessibilityIdentifier("weight.saved")
        }
    }
}

private struct WeightHeader: View {
    let latest: WeighIn?
    let change: Decimal?
    let range: WeightRange

    var body: some View {
        if let latest {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: Spacing.xs) { parts(latest) }
                VStack(alignment: .leading, spacing: Spacing.xxs) { parts(latest) }
            }
            .accessibilityElement(children: .combine)
        }
    }

    @ViewBuilder
    private func parts(_ latest: WeighIn) -> some View {
        Text(verbatim: WeightInput.text(latest.weightKg))
            .numberFont(.large)
            .foregroundStyle(.textPrimary)
            .accessibilityIdentifier("weight.latest")
        Text("kg · \(latest.weighedOn.noon(in: .current).formatted(.dateTime.day().month(.abbreviated)))", comment: "Dernière pesée : unité et jour.")
            .font(AppFont.subheadline)
            .foregroundStyle(.textSecondary)
        if let change {
            Text("\(WeightFormat.signed(change)) en \(String(localized: range.title))", comment: "Écart de poids sur la plage, par exemple « −1,6 kg en 1 mois ».")
                .font(AppFont.subheadlineEmphasized)
                .foregroundStyle(change <= 0 ? Color.statusSuccessText : Color.textSecondary)
        }
    }
}

private struct WeightChart: View {
    let weighIns: [WeighIn]

    // Les poids passent en Double pour Charts ; l'axe va d'un kilo sous le minimum à un kilo au-dessus du maximum.
    private func kilograms(_ weighIn: WeighIn) -> Double {
        NSDecimalNumber(decimal: weighIn.weightKg).doubleValue
    }

    private var domain: ClosedRange<Double> {
        let values = weighIns.map(kilograms)
        guard let low = values.min(), let high = values.max() else { return 0...1 }
        return (low - 1).rounded(.down)...(high + 1).rounded(.up)
    }

    var body: some View {
        Chart(weighIns) { weighIn in
            let day = weighIn.weighedOn.noon(in: .current)
            LineMark(x: .value("Jour", day), y: .value("Poids", kilograms(weighIn)))
                .foregroundStyle(Color.accentDefault)
                .interpolationMethod(.monotone)
            PointMark(x: .value("Jour", day), y: .value("Poids", kilograms(weighIn)))
                .foregroundStyle(Color.accentDefault)
        }
        .chartYScale(domain: domain)
        .accessibilityLabel(Text("Courbe des pesées"))
    }
}

private struct WeighInRow: View {
    let weighIn: WeighIn

    var body: some View {
        HStack(spacing: Spacing.xs) {
            Text(weighIn.weighedOn.noon(in: .current), format: .dateTime.weekday(.wide).day().month(.wide))
                .foregroundStyle(.textPrimary)
                .frame(maxWidth: .infinity, alignment: .leading)
            if weighIn.source == .health {
                Image(systemName: "heart")
                    .foregroundStyle(.statusDanger)
                    .accessibilityLabel(Text("Venue de Santé"))
            }
            Text("\(WeightInput.text(weighIn.weightKg)) kg", comment: "Poids d'une pesée.")
                .fontWeight(.semibold)
                .foregroundStyle(.textPrimary)
                .monospacedDigit()
        }
        .font(AppFont.body)
        .padding(.horizontal, Spacing.md)
        .frame(minHeight: Metrics.minTapTarget + 8)
        .accessibilityElement(children: .combine)
    }
}

// Saisie de la pesée du jour : le poids, puis la confirmation si une pesée existe déjà aujourd'hui.
private struct WeighInEntrySheet: View {
    @Bindable var viewModel: WeightViewModel
    @Environment(\.dismiss) private var dismiss
    @FocusState private var focused: Bool?

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: Spacing.md) {
                LabeledField(
                    "Poids du jour (kg)",
                    text: $viewModel.entryText,
                    prompt: LocalizedStringResource(stringLiteral: viewModel.entryPrompt),
                    errorMessage: viewModel.entryError,
                    focus: $focused,
                    equals: true
                )
                .keyboardType(.decimalPad)
                .accessibilityIdentifier("weight.entry")
                if viewModel.consentActive {
                    Text("Elle est aussi écrite dans l'app Santé si tu l'as autorisé.")
                        .font(AppFont.footnote)
                        .foregroundStyle(.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let error = viewModel.saveError {
                    ErrorBanner(error: error)
                }
                Spacer(minLength: 0)
            }
            .padding(Spacing.screenMargin)
            .background(.bgGrouped)
            .navigationTitle("Pesée du jour")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Annuler", systemImage: "xmark") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Enregistrer", systemImage: "checkmark") {
                        Task { await viewModel.submitEntry() }
                    }
                    .disabled(viewModel.entryText.isEmpty || viewModel.isSaving)
                    .accessibilityIdentifier("weight.save")
                }
            }
            .alert(
                Text("Remplacer la pesée du jour ?"),
                isPresented: Binding(get: { viewModel.needsReplaceConfirmation }, set: { if !$0 { viewModel.cancelReplace() } })
            ) {
                Button("Annuler", role: .cancel) { viewModel.cancelReplace() }
                Button("Remplacer") { Task { await viewModel.confirmReplace() } }
                    .accessibilityIdentifier("weight.confirmReplace")
            } message: {
                Text("Tu as déjà une pesée aujourd'hui. Une seule pesée compte par jour.")
            }
            .onChange(of: viewModel.savedWeighIn) { _, saved in
                if saved != nil { dismiss() }
            }
            .onAppear { focused = true }
        }
        .presentationDetents([.medium, .large])
    }
}

enum WeightFormat {
    // « −1,6 kg », « +0,4 kg ».
    static func signed(_ value: Decimal) -> String {
        let magnitude = WeightInput.text(abs(value))
        if value < 0 { return "−\(magnitude) kg" }
        if value > 0 { return "+\(magnitude) kg" }
        return "0 kg"
    }
}

#if DEBUG
#Preview("Weight") {
    let profile = UserProfile.sample.replacing(healthConsentActive: true)
    let environment = AppEnvironment.preview(profile: profile, signedIn: true, sessionState: .signedIn(profile))
    NavigationStack {
        WeightView(viewModel: WeightViewModel(environment: environment))
    }
}
#endif
