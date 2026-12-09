import PhotosUI
import SwiftUI
import UIKit

// Feuille « Photo d'un plat » (Figma Photo meal — Proposal 26:542), ouverte depuis l'éditeur d'un nouveau repas :
// choix de la photo, analyse annulable, puis une ligne par aliment vu avec les premiers résultats de la recherche.
// Écart voulu avec la maquette : aucun aliment n'est présélectionné (décision du 09/12), l'utilisateur choisit.
struct MealPhotoView: View {
    let viewModel: MealPhotoViewModel
    // « Ajouter au déjeuner »… : le bouton nomme le repas en cours.
    let confirmTitle: LocalizedStringResource
    let onAdd: ([MealPhotoChoice]) -> Void
    @State private var pickerItem: PhotosPickerItem?
    @State private var showsCamera = false
    @FocusState private var focusedField: MealPhotoField?
    @Environment(\.dismiss) private var dismiss

    private var hasCamera: Bool { UIImagePickerController.isSourceTypeAvailable(.camera) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Spacing.md) {
                    switch viewModel.phase {
                    case .choosing, .loadingPhoto:
                        chooser
                    case .analyzing:
                        analyzing
                    case .proposal:
                        proposal
                    case .failed(let error):
                        failure(error)
                    }
                    PhotoPrivacyNote()
                }
                .padding(.horizontal, Spacing.screenMargin)
                .padding(.vertical, Spacing.md)
                .frame(maxWidth: 640)
                .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(.bgGrouped)
            .navigationTitle(Text("Photo d'un plat", comment: "Titre de la feuille d'analyse d'une photo de repas."))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Fermer", systemImage: "xmark") {
                        viewModel.cancelAnalysis()
                        dismiss()
                    }
                    .accessibilityIdentifier("photo.close")
                }
            }
        }
        // La photo choisie est lue en mémoire, jamais copiée sur disque (RG28). Le ViewModel garde la tâche de lecture :
        // une autre photo, « Fermer » ou un glissement l'annulent.
        .onChange(of: pickerItem) { _, item in
            guard let item else { return }
            pickerItem = nil
            viewModel.startAnalysis { try await item.loadTransferable(type: Data.self) }
        }
        .fullScreenCover(isPresented: $showsCamera) {
            CameraPicker { image in
                viewModel.startAnalysis { await MealPhotoImage.jpegDataOffMainThread(from: image) }
            }
            .ignoresSafeArea()
        }
        // Une proposition en cours n'est pas perdue par un glissement : « Fermer » reste possible.
        .interactiveDismissDisabled(viewModel.blocksInteractiveDismiss)
        // Feuille fermée, même par un glissement pendant la lecture de la photo : tout s'arrête.
        .onDisappear { viewModel.cancelAnalysis() }
    }

    // MARK: - Choix de la photo

    private var chooser: some View {
        VStack(alignment: .leading, spacing: Spacing.md) {
            PhotoHeader(image: nil, caption: Text("Prends ou choisis la photo de ton plat : les aliments vus te seront proposés.", comment: "Feuille photo : explication avant le choix de la photo."))
            if viewModel.phase == .loadingPhoto {
                HStack(spacing: Spacing.sm) {
                    ProgressView()
                    Text("Lecture de la photo…", comment: "Feuille photo : la photo choisie est lue en mémoire, avant l'analyse.")
                        .font(AppFont.body)
                        .foregroundStyle(.textPrimary)
                }
                .frame(maxWidth: .infinity, minHeight: Metrics.buttonHeight)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("photo.loading")
                Button(String(localized: "Annuler")) {
                    viewModel.cancelAnalysis()
                }
                .buttonStyle(.textAction)
                .frame(maxWidth: .infinity)
                .accessibilityIdentifier("photo.cancelLoading")
            } else {
                PhotosPicker(selection: $pickerItem, matching: .images, photoLibrary: .shared()) {
                    Label(String(localized: "Choisir une photo", comment: "Feuille photo : ouvre la photothèque."), systemImage: "photo.on.rectangle")
                }
                .buttonStyle(.primaryAction)
                .accessibilityIdentifier("photo.pick")
                if hasCamera {
                    Button {
                        showsCamera = true
                    } label: {
                        Label(String(localized: "Prendre une photo", comment: "Feuille photo : ouvre l'appareil photo."), systemImage: "camera")
                    }
                    .buttonStyle(.secondaryAction)
                    .accessibilityIdentifier("photo.camera")
                }
            }
        }
    }

    // MARK: - Analyse

    private var analyzing: some View {
        VStack(alignment: .leading, spacing: Spacing.md) {
            PhotoHeader(
                image: viewModel.analyzedImage,
                caption: Text("Ta photo, gardée sur l'appareil le temps de l'analyse", comment: "Feuille photo : légende de la photo pendant l'analyse.")
            )
            HStack(spacing: Spacing.sm) {
                ProgressView()
                Text("Analyse de la photo…", comment: "Feuille photo : analyse en cours (quelques secondes).")
                    .font(AppFont.body)
                    .foregroundStyle(.textPrimary)
            }
            .frame(maxWidth: .infinity)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("photo.analyzing")
            Button(String(localized: "Annuler l'analyse", comment: "Feuille photo : arrête l'analyse en cours et revient au choix de la photo.")) {
                viewModel.cancelAnalysis()
            }
            .buttonStyle(.textAction)
            .frame(maxWidth: .infinity)
            .accessibilityIdentifier("photo.cancelAnalysis")
        }
    }

    // MARK: - Échec

    private func failure(_ error: MealPhotoAnalysisError) -> some View {
        VStack(alignment: .leading, spacing: Spacing.md) {
            ErrorBanner(error.message)
                .accessibilityIdentifier("photo.error")
            if viewModel.canChooseAnotherPhoto {
                Button(String(localized: "Choisir une autre photo", comment: "Feuille photo, après un échec : revient au choix de la photo.")) {
                    viewModel.restart()
                }
                .buttonStyle(.primaryAction)
                .accessibilityIdentifier("photo.retry")
            }
            Button(String(localized: "Saisir à la main", comment: "Feuille photo, après un échec : ferme la feuille et revient à l'éditeur du repas.")) {
                dismiss()
            }
            .buttonStyle(.textAction)
            .frame(maxWidth: .infinity)
            .accessibilityIdentifier("photo.manual")
        }
    }

    // MARK: - Proposition

    private var proposal: some View {
        VStack(alignment: .leading, spacing: Spacing.md) {
            PhotoHeader(
                image: nil,
                caption: viewModel.dish.map { Text(verbatim: $0) }
                    ?? Text("Photo analysée, puis effacée de la mémoire", comment: "Feuille photo : légende après l'analyse, sans description du plat.")
            )
            HStack(alignment: .firstTextBaseline, spacing: Spacing.xs) {
                Image(systemName: "sparkles")
                    .foregroundStyle(.accentStrong)
                    .accessibilityHidden(true)
                Text("Proposition à vérifier", comment: "Feuille photo : titre de la liste des aliments vus.")
                    .font(AppFont.headline)
                    .foregroundStyle(.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: Spacing.xs)
                if viewModel.chosenKcal > 0 {
                    Text("≈ \(NutritionFormat.kcal(viewModel.chosenKcal)) kcal", comment: "Feuille photo : énergie des aliments choisis.")
                        .font(AppFont.subheadlineEmphasized)
                        .foregroundStyle(.textPrimary)
                        .monospacedDigit()
                        .accessibilityIdentifier("photo.total")
                }
            }
            Text("Choisis l'aliment de chaque ligne, ou cherche un autre nom. Ajuste les grammes, ou retire la ligne.", comment: "Feuille photo : consigne de la proposition.")
                .font(AppFont.footnote)
                .foregroundStyle(.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            if viewModel.lines.isEmpty {
                Text("Toutes les lignes sont retirées. Reprends une photo ou ferme pour saisir à la main.", comment: "Feuille photo : plus aucune ligne dans la proposition.")
                    .font(AppFont.body)
                    .foregroundStyle(.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .card()
            }
            ForEach(viewModel.lines) { line in
                ProposedLineCard(viewModel: viewModel, line: line, focusedField: $focusedField)
            }
            VStack(spacing: Spacing.xs) {
                Button {
                    focusedField = nil
                    onAdd(viewModel.choices)
                } label: {
                    Text(confirmTitle)
                }
                .buttonStyle(.primaryAction)
                .disabled(!viewModel.canConfirm)
                .accessibilityIdentifier("photo.confirm")
                Button(String(localized: "Reprendre une photo", comment: "Feuille photo : oublie la proposition et revient au choix de la photo.")) {
                    focusedField = nil
                    viewModel.restart()
                }
                .buttonStyle(.textAction)
                .accessibilityIdentifier("photo.restart")
            }
            .padding(.top, Spacing.xs)
        }
    }
}

// Champ qui a le clavier dans la proposition : les grammes ou la recherche d'une ligne.
private enum MealPhotoField: Hashable {
    case grams(UUID)
    case search(UUID)
}

// Carte d'une ligne proposée : le nom vu et ses grammes, la recherche d'un autre nom, puis les aliments à choisir.
private struct ProposedLineCard: View {
    let viewModel: MealPhotoViewModel
    let line: MealPhotoLine
    var focusedField: FocusState<MealPhotoField?>.Binding
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            Divider()
                .overlay(Color.borderSeparator)
            searchRow
            Divider()
                .overlay(Color.borderSeparator)
            candidates
        }
        .card(padding: 0)
        .accessibilityIdentifier("photo.line.\(line.seenName)")
    }

    private var header: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.xs))
            : AnyLayout(HStackLayout(alignment: .center, spacing: Spacing.sm))
        return layout {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: line.seenName)
                    .font(AppFont.headline)
                    .foregroundStyle(.textPrimary)
                Text("\(NutritionFormat.grams(line.estimatedG)) g estimés", comment: "Feuille photo : grammes estimés par l'analyse pour un aliment vu.")
                    .font(AppFont.footnote)
                    .foregroundStyle(.textSecondary)
                if line.chosenFoodID == nil {
                    Text("À choisir", comment: "Feuille photo : ligne dont l'aliment n'est pas encore choisi.")
                        .font(AppFont.captionEmphasized)
                        .foregroundStyle(.statusWarningText)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            HStack(spacing: Spacing.xs) {
                gramsField
                Button {
                    viewModel.removeLine(id: line.id)
                } label: {
                    Image(systemName: "minus.circle")
                        .font(.title3)
                        .foregroundStyle(.statusDangerText)
                        .frame(minWidth: Metrics.minTapTarget, minHeight: Metrics.minTapTarget)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("Retirer \(line.seenName)", comment: "Feuille photo : bouton qui retire une ligne de la proposition (VoiceOver)."))
                .accessibilityIdentifier("photo.remove.\(line.seenName)")
            }
        }
        .padding(.leading, Spacing.md)
        .padding(.trailing, Spacing.xs)
        .padding(.vertical, Spacing.xs)
    }

    private var gramsField: some View {
        HStack(alignment: .firstTextBaseline, spacing: Spacing.xxs) {
            TextField(
                String(localized: "Grammes"),
                text: Binding(
                    get: { line.gramsText },
                    set: { viewModel.setGramsText($0, forLine: line.id) }
                )
            )
            .keyboardType(.decimalPad)
            .focused(focusedField, equals: .grams(line.id))
            .multilineTextAlignment(.trailing)
            .font(AppFont.headline)
            .monospacedDigit()
            .frame(minWidth: 44)
            .fixedSize()
            .accessibilityLabel(Text("Grammes de \(line.seenName)", comment: "Feuille photo : champ des grammes d'une ligne (VoiceOver)."))
            .accessibilityIdentifier("photo.grams.\(line.seenName)")
            Text(verbatim: "g")
                .font(AppFont.headline)
                .foregroundStyle(.textSecondary)
                .accessibilityHidden(true)
        }
        .padding(.horizontal, Spacing.sm)
        .frame(minHeight: Metrics.minTapTarget)
        .background(.fillSecondary, in: .rect(cornerRadius: Radius.field, style: .continuous))
        .overlay {
            if !line.hasValidGrams {
                RoundedRectangle(cornerRadius: Radius.field, style: .continuous)
                    .strokeBorder(Color.statusDanger, lineWidth: 1)
            }
        }
    }

    // Recherche d'un autre nom pour la ligne, préremplie avec le nom vu : mêmes résultats que la recherche de l'app.
    private var searchRow: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.xs))
            : AnyLayout(HStackLayout(alignment: .center, spacing: Spacing.xs))
        return layout {
            HStack(spacing: Spacing.xs) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.textTertiary)
                    .accessibilityHidden(true)
                TextField(
                    String(localized: "Autre nom à chercher", comment: "Feuille photo : texte indicatif du champ de recherche d'une ligne."),
                    text: Binding(
                        get: { line.searchText },
                        set: { viewModel.setSearchText($0, forLine: line.id) }
                    )
                )
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.search)
                .onSubmit(search)
                .focused(focusedField, equals: .search(line.id))
                .font(AppFont.body)
                .accessibilityLabel(Text("Aliment à chercher pour \(line.seenName)", comment: "Feuille photo : champ de recherche d'une ligne (VoiceOver)."))
                .accessibilityIdentifier("photo.search.\(line.seenName)")
            }
            .frame(maxWidth: .infinity, minHeight: Metrics.minTapTarget, alignment: .leading)
            Button(String(localized: "Chercher", comment: "Feuille photo : lance la recherche du nom saisi pour une ligne."), action: search)
                .buttonStyle(.textAction)
                .frame(minWidth: Metrics.minTapTarget, minHeight: Metrics.minTapTarget)
                .disabled(line.validSearchText == nil)
                .accessibilityHint(Text("Remplace les aliments proposés par les résultats de cette recherche.", comment: "Feuille photo : aide VoiceOver du bouton Chercher d'une ligne."))
                .accessibilityIdentifier("photo.searchButton.\(line.seenName)")
        }
        .padding(.horizontal, Spacing.md)
        .padding(.vertical, Spacing.xxs)
    }

    private func search() {
        guard line.validSearchText != nil else { return }
        focusedField.wrappedValue = nil
        Task { await viewModel.searchAgain(forLine: line.id) }
    }

    @ViewBuilder
    private var candidates: some View {
        switch line.candidates {
        case .idle, .loading:
            HStack(spacing: Spacing.sm) {
                ProgressView()
                Text("Recherche des aliments…", comment: "Feuille photo : recherche des aliments de la base pour une ligne.")
                    .font(AppFont.footnote)
                    .foregroundStyle(.textSecondary)
            }
            .frame(maxWidth: .infinity, minHeight: Metrics.fieldHeight)
            .accessibilityElement(children: .combine)
        case .failed:
            HStack(spacing: Spacing.sm) {
                Text("Recherche impossible.", comment: "Feuille photo : la recherche des aliments d'une ligne a échoué.")
                    .font(AppFont.footnote)
                    .foregroundStyle(.statusDangerText)
                Spacer(minLength: Spacing.xs)
                Button(String(localized: "Réessayer")) {
                    Task { await viewModel.retryCandidates(forLine: line.id) }
                }
                .buttonStyle(.textAction)
                .accessibilityIdentifier("photo.retrySearch.\(line.seenName)")
            }
            .padding(.horizontal, Spacing.md)
            .frame(minHeight: Metrics.fieldHeight)
        case .loaded(let foods) where foods.isEmpty:
            Text("Aucun aliment trouvé pour « \(line.searchedText) ». Cherche un autre nom, ou retire la ligne.", comment: "Feuille photo : aucun résultat de recherche pour le nom cherché dans une ligne.")
                .font(AppFont.footnote)
                .foregroundStyle(.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, Spacing.md)
                .padding(.vertical, Spacing.sm)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityIdentifier("photo.noResult.\(line.seenName)")
        case .loaded(let foods):
            ForEach(Array(foods.enumerated()), id: \.element.id) { index, food in
                if index > 0 {
                    Divider()
                        .overlay(Color.borderSeparator)
                        .padding(.leading, Spacing.md)
                }
                candidateRow(food)
            }
        }
    }

    private func candidateRow(_ food: FoodSummary) -> some View {
        let isChosen = line.chosenFoodID == food.id
        let kcal = viewModel.candidateKcal(food, forLine: line)
        return Button {
            viewModel.choose(foodID: food.id, forLine: line.id)
        } label: {
            HStack(spacing: 0) {
                FoodRow(
                    name: food.name.localized,
                    detail: Text("\(NutritionFormat.kcal(food.per100g.kcal)) kcal pour 100 g", comment: "Feuille photo : énergie pour 100 g d'un aliment proposé."),
                    energy: Text("\(NutritionFormat.kcal(kcal)) kcal", comment: "Énergie, en kilocalories."),
                    ciqualCode: food.ciqualCode
                )
                Image(systemName: isChosen ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(isChosen ? AnyShapeStyle(.accentDefault) : AnyShapeStyle(.textTertiary))
                    .padding(.trailing, Spacing.md)
                    .accessibilityHidden(true)
            }
            .background(isChosen ? AnyShapeStyle(.accentSoft.opacity(0.5)) : AnyShapeStyle(.clear))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isChosen ? [.isSelected] : [])
        .accessibilityIdentifier("photo.candidate.\(line.seenName).\(food.id.uuidString)")
    }
}

// Zone de la photo : l'image pendant l'analyse, sinon l'icône et la légende de la maquette.
private struct PhotoHeader: View {
    let image: CGImage?
    let caption: Text

    var body: some View {
        VStack(spacing: Spacing.xs) {
            if let image {
                Image(decorative: image, scale: 1)
                    .resizable()
                    .scaledToFit()
                    .frame(maxHeight: 220)
                    .clipShape(.rect(cornerRadius: Radius.banner, style: .continuous))
            } else {
                Image(systemName: "photo")
                    .font(.title)
                    .foregroundStyle(.accentStrong)
                    .accessibilityHidden(true)
            }
            caption
                .font(AppFont.footnote)
                .foregroundStyle(.accentStrong)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(Spacing.md)
        .frame(maxWidth: .infinity, minHeight: 150)
        .background(
            LinearGradient(colors: [.accentSoft, .primaryGradientTop.opacity(0.55)], startPoint: .topLeading, endPoint: .bottomTrailing),
            in: .rect(cornerRadius: Radius.card, style: .continuous)
        )
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("photo.header")
    }
}

// Note de confidentialité de la maquette (RG28).
private struct PhotoPrivacyNote: View {
    var body: some View {
        Label {
            Text("Analyse faite sur l'appareil. La photo n'est jamais envoyée ni conservée, et rien n'est enregistré sans ta validation.", comment: "Feuille photo : note de confidentialité (RG28).")
                .fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: "checkmark.shield")
                .accessibilityHidden(true)
        }
        .font(AppFont.footnote)
        .foregroundStyle(.textSecondary)
        .accessibilityIdentifier("photo.privacy")
    }
}

// Appareil photo, quand l'appareil en a un (pas le simulateur). La photo est rendue en mémoire, jamais enregistrée.
private struct CameraPicker: UIViewControllerRepresentable {
    let onPick: (UIImage) -> Void
    @Environment(\.dismiss) private var dismiss

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator {
        Coordinator(onPick: onPick, dismiss: { dismiss() })
    }

    @MainActor
    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        private let onPick: (UIImage) -> Void
        private let dismiss: () -> Void

        init(onPick: @escaping (UIImage) -> Void, dismiss: @escaping () -> Void) {
            self.onPick = onPick
            self.dismiss = dismiss
        }

        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            // L'encodage en JPEG se fait ensuite, hors du thread principal (MealPhotoImage).
            if let image = info[.originalImage] as? UIImage {
                onPick(image)
            }
            dismiss()
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            dismiss()
        }
    }
}

extension MealPhotoAnalysisError {
    var message: LocalizedStringResource {
        switch self {
        case .unavailable:
            LocalizedStringResource("L'analyse de photo n'est pas disponible sur cet appareil pour le moment. Ajoute les aliments à la main.", comment: "Feuille photo : modèle indisponible.")
        case .refused:
            LocalizedStringResource("Cette photo n'a pas pu être analysée. Essaie une autre photo, ou ajoute les aliments à la main.", comment: "Feuille photo : le modèle a refusé d'analyser la photo.")
        case .timedOut:
            LocalizedStringResource("L'analyse a pris trop de temps. Essaie une autre photo, ou ajoute les aliments à la main.", comment: "Feuille photo : délai de l'analyse dépassé.")
        case .busy:
            LocalizedStringResource("L'analyse est occupée pour le moment. Réessaie dans un instant, ou ajoute les aliments à la main.", comment: "Feuille photo : le modèle reçoit trop de demandes, ou une autre demande est en cours.")
        case .tooComplex:
            LocalizedStringResource("Cette photo demande trop de travail à l'analyse. Essaie une photo plus simple, avec moins d'éléments, ou ajoute les aliments à la main.", comment: "Feuille photo : la demande dépasse ce que le modèle peut traiter en une fois.")
        case .nothingSeen:
            LocalizedStringResource("Aucun aliment reconnu sur cette photo. Essaie une photo plus nette, ou ajoute les aliments à la main.", comment: "Feuille photo : l'analyse n'a vu aucun aliment.")
        case .unreadableImage:
            LocalizedStringResource("Cette image n'a pas pu être lue. Choisis une autre photo.", comment: "Feuille photo : le fichier choisi n'est pas une image lisible.")
        case .failed:
            LocalizedStringResource("L'analyse a échoué. Essaie une autre photo, ou ajoute les aliments à la main.", comment: "Feuille photo : échec inattendu de l'analyse.")
        }
    }
}

#if DEBUG
#Preview("Photo meal") {
    MealPhotoView(
        viewModel: MealPhotoViewModel(
            analyzer: FakeMealPhotoAnalyzer(),
            foodRepository: FakeFoodRepository(),
            session: AppEnvironment.preview(signedIn: true).session
        ),
        confirmTitle: MealType.lunch.addTitle,
        onAdd: { _ in }
    )
}
#endif
