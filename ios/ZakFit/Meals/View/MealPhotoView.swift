import PhotosUI
import SwiftUI

// Feuille « Photo d'un plat » (Figma Photo meal — Proposal 26:542), ouverte depuis l'éditeur d'un nouveau repas :
// choix de la photo, analyse, puis une ligne par aliment vu avec les premiers résultats de la recherche.
// Écart voulu avec la maquette : aucun aliment n'est présélectionné (décision du 09/12), l'utilisateur choisit.
struct MealPhotoView: View {
    @Bindable var viewModel: MealPhotoViewModel
    // « Ajouter au déjeuner »… : le bouton nomme le repas en cours.
    let confirmTitle: LocalizedStringResource
    let onAdd: ([MealPhotoChoice]) -> Void
    @State private var pickerItem: PhotosPickerItem?
    // Photo prise avec l'appareil photo, gardée en mémoire le temps de l'analyse.
    @State private var cameraPhoto: UIImage?
    @State private var showsCamera = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: Spacing.md) {
                    switch viewModel.phase {
                    case .choosing:
                        chooser
                    case .analyzing:
                        analyzing
                    case .proposal:
                        proposal
                    case .failed:
                        failure
                    }
                    Label {
                        Text("Analyse faite sur l'appareil. La photo n'est jamais envoyée ni conservée, et rien n'est enregistré sans ta validation.", comment: "Feuille photo : note de confidentialité (RG28).")
                    } icon: {
                        Image(systemName: "checkmark.shield")
                    }
                    .font(AppFont.footnote)
                    .foregroundStyle(.textSecondary)
                }
                .padding(Spacing.screenMargin)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(.bgGrouped)
            .navigationTitle(Text("Photo d'un plat", comment: "Titre de la feuille d'analyse d'une photo de repas."))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Fermer", systemImage: "xmark") { dismiss() }
                        .accessibilityIdentifier("photo.close")
                }
            }
        }
        // La photo choisie est lue en mémoire, jamais copiée sur le disque (RG28). Une autre photo, « Annuler »
        // ou la fermeture de la feuille annulent la tâche en cours : SwiftUI s'en charge.
        .task(id: pickerItem) {
            guard let pickerItem else { return }
            await viewModel.analyze(pickerItem)
        }
        .task(id: cameraPhoto) {
            guard let cameraPhoto else { return }
            await viewModel.analyze(cameraPhoto)
        }
        .fullScreenCover(isPresented: $showsCamera) {
            CameraPicker { photo in
                cameraPhoto = photo
            }
            .ignoresSafeArea()
        }
        // Une proposition n'est pas perdue par un glissement : « Fermer » reste possible.
        .interactiveDismissDisabled(viewModel.phase != .choosing)
    }

    // Retour au choix de la photo : la tâche de l'ancienne photo est annulée.
    private func restart() {
        pickerItem = nil
        cameraPhoto = nil
        viewModel.restart()
    }

    private var chooser: some View {
        VStack(spacing: Spacing.md) {
            Image(systemName: "photo")
                .font(.largeTitle)
                .foregroundStyle(.accentStrong)
            Text("Prends ou choisis la photo de ton plat : les aliments vus te seront proposés.", comment: "Feuille photo : explication avant le choix de la photo.")
                .multilineTextAlignment(.center)
            PhotosPicker(selection: $pickerItem, matching: .images, photoLibrary: .shared()) {
                Label(String(localized: "Choisir une photo", comment: "Feuille photo : ouvre la photothèque."), systemImage: "photo.on.rectangle")
            }
            .buttonStyle(.primaryAction)
            .accessibilityIdentifier("photo.pick")
            // Le simulateur n'a pas d'appareil photo : le bouton n'apparaît que sur un vrai iPhone.
            if UIImagePickerController.isSourceTypeAvailable(.camera) {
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

    private var analyzing: some View {
        VStack(spacing: Spacing.md) {
            if let image = viewModel.image {
                Image(decorative: image, scale: 1)
                    .resizable()
                    .scaledToFit()
                    .frame(maxHeight: 220)
                    .clipShape(.rect(cornerRadius: Radius.card))
            }
            ProgressView {
                Text("Analyse de la photo…", comment: "Feuille photo : analyse en cours (quelques secondes).")
            }
            .accessibilityIdentifier("photo.analyzing")
            Button(String(localized: "Annuler l'analyse", comment: "Feuille photo : arrête l'analyse en cours et revient au choix de la photo."), action: restart)
                .buttonStyle(.textAction)
        }
    }

    private var failure: some View {
        VStack(spacing: Spacing.md) {
            ErrorBanner(LocalizedStringResource("L'analyse a échoué. Essaie une autre photo, ou ajoute les aliments à la main.", comment: "Feuille photo : échec inattendu de l'analyse."))
                .accessibilityIdentifier("photo.error")
            Button(String(localized: "Choisir une autre photo", comment: "Feuille photo, après un échec : revient au choix de la photo."), action: restart)
                .buttonStyle(.primaryAction)
            Button(String(localized: "Saisir à la main", comment: "Feuille photo, après un échec : ferme la feuille et revient à l'éditeur du repas.")) {
                dismiss()
            }
            .buttonStyle(.textAction)
        }
    }

    private var proposal: some View {
        VStack(alignment: .leading, spacing: Spacing.md) {
            if let dish = viewModel.dish {
                Text(verbatim: dish)
                    .font(AppFont.headline)
            }
            HStack {
                Text("Proposition à vérifier", comment: "Feuille photo : titre de la liste des aliments vus.")
                    .font(AppFont.headline)
                Spacer()
                if viewModel.chosenKcal > 0 {
                    Text("≈ \(NutritionFormat.kcal(viewModel.chosenKcal)) kcal", comment: "Feuille photo : énergie des aliments choisis.")
                }
            }
            Text("Choisis l'aliment de chaque ligne, ou cherche un autre nom. Ajuste les grammes, ou retire la ligne.", comment: "Feuille photo : consigne de la proposition.")
                .font(AppFont.footnote)
                .foregroundStyle(.textSecondary)
            ForEach($viewModel.lines) { $line in
                ProposedLineCard(line: $line, viewModel: viewModel)
            }
            Button {
                onAdd(viewModel.choices)
            } label: {
                Text(confirmTitle)
            }
            .buttonStyle(.primaryAction)
            .disabled(!viewModel.canConfirm)
            .accessibilityIdentifier("photo.confirm")
            Button(String(localized: "Reprendre une photo", comment: "Feuille photo : oublie la proposition et revient au choix de la photo."), action: restart)
                .buttonStyle(.textAction)
                .frame(maxWidth: .infinity)
        }
    }
}

// Carte d'une ligne proposée : le nom vu et ses grammes, la recherche d'un autre nom, puis les aliments à choisir.
private struct ProposedLineCard: View {
    @Binding var line: MealPhotoLine
    let viewModel: MealPhotoViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {
            HStack {
                VStack(alignment: .leading) {
                    Text(verbatim: line.seenName)
                        .font(AppFont.headline)
                    Text("\(NutritionFormat.grams(line.estimatedG)) g estimés", comment: "Feuille photo : grammes estimés par l'analyse pour un aliment vu.")
                        .font(AppFont.footnote)
                        .foregroundStyle(.textSecondary)
                }
                Spacer()
                TextField(String(localized: "Grammes"), text: $line.gramsText)
                    .keyboardType(.decimalPad)
                    .multilineTextAlignment(.trailing)
                    .frame(width: 70)
                    .foregroundStyle(line.hasValidGrams ? .textPrimary : .statusDangerText)
                    .accessibilityLabel(Text("Grammes de \(line.seenName)", comment: "Feuille photo : champ des grammes d'une ligne (VoiceOver)."))
                Text(verbatim: "g")
                Button {
                    viewModel.removeLine(id: line.id)
                } label: {
                    Image(systemName: "minus.circle").foregroundStyle(.statusDangerText)
                }
                .accessibilityLabel(Text("Retirer \(line.seenName)", comment: "Feuille photo : bouton qui retire une ligne de la proposition (VoiceOver)."))
            }
            HStack {
                TextField(String(localized: "Autre nom à chercher", comment: "Feuille photo : texte indicatif du champ de recherche d'une ligne."), text: $line.searchText)
                    .autocorrectionDisabled()
                    .onSubmit(search)
                Button(String(localized: "Chercher", comment: "Feuille photo : lance la recherche du nom saisi pour une ligne."), action: search)
                    .buttonStyle(.textAction)
            }
            candidates
        }
        .card()
        .accessibilityIdentifier("photo.line.\(line.seenName)")
    }

    private func search() {
        Task { await viewModel.searchAgain(forLine: line.id) }
    }

    @ViewBuilder
    private var candidates: some View {
        switch line.candidates {
        case .idle, .loading:
            ProgressView()
        case .failed:
            Text("Recherche impossible.", comment: "Feuille photo : la recherche des aliments d'une ligne a échoué.")
                .foregroundStyle(.statusDangerText)
        case .loaded(let foods) where foods.isEmpty:
            Text("Aucun aliment trouvé pour « \(line.searchedText) ». Cherche un autre nom, ou retire la ligne.", comment: "Feuille photo : aucun résultat de recherche pour le nom cherché dans une ligne.")
                .font(AppFont.footnote)
                .foregroundStyle(.textSecondary)
        case .loaded(let foods):
            ForEach(foods) { food in
                // Énergie pour les grammes de la ligne s'ils sont valables, sinon pour 100 g.
                let kcal = line.hasValidGrams ? food.per100g.line(grams: line.grams ?? 100).kcal : food.per100g.kcal
                Button {
                    line.chosenFoodID = food.id
                } label: {
                    HStack {
                        FoodRow(
                            name: food.name.localized,
                            detail: Text("\(NutritionFormat.kcal(food.per100g.kcal)) kcal pour 100 g", comment: "Feuille photo : énergie pour 100 g d'un aliment proposé."),
                            energy: Text("\(NutritionFormat.kcal(kcal)) kcal", comment: "Énergie, en kilocalories."),
                            ciqualCode: food.ciqualCode
                        )
                        Image(systemName: line.chosenFoodID == food.id ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(.accentDefault)
                    }
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(line.chosenFoodID == food.id ? [.isSelected] : [])
                .accessibilityIdentifier("photo.candidate.\(line.seenName).\(food.id.uuidString)")
            }
        }
    }
}

#if DEBUG
#Preview("Photo meal") {
    MealPhotoView(
        viewModel: MealPhotoViewModel(foodService: FoodService(apiClient: .preview), session: .preview()),
        confirmTitle: MealType.lunch.addTitle,
        onAdd: { _ in }
    )
}
#endif
