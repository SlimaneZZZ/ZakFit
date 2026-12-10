import SwiftUI

// Macronutriments en points de couleur et texte (« Protéines 53 g »), jamais la couleur seule (Meal editor, Food detail).
struct MacroSummary: View {
    let totals: NutritionTotals

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: Spacing.sm) { items }
            VStack(alignment: .leading, spacing: Spacing.xxs) { items }
        }
        .font(AppFont.footnote)
        .foregroundStyle(.textSecondary)
        .monospacedDigit()
    }

    @ViewBuilder
    private var items: some View {
        MacroItem(color: .macroProtein, text: Text("Protéines \(NutritionFormat.grams(totals.proteinG)) g", comment: "Macronutriment, en grammes."))
        MacroItem(color: .macroCarbs, text: Text("Glucides \(NutritionFormat.grams(totals.carbsG)) g", comment: "Macronutriment, en grammes."))
        MacroItem(color: .macroFat, text: Text("Lipides \(NutritionFormat.grams(totals.fatG)) g", comment: "Macronutriment, en grammes."))
    }
}

private struct MacroItem: View {
    let color: Color
    let text: Text

    var body: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(color)
                .frame(width: 8, height: 8)
                .accessibilityHidden(true)
            text
                .fixedSize()
        }
    }
}

// Carte « Total du repas » ou « Pour 64 g » : énergie en grand, puis les macros (fond accent/soft).
struct NutritionTotalCard: View {
    let title: Text
    let totals: NutritionTotals

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            HStack(alignment: .firstTextBaseline, spacing: Spacing.xs) {
                title
                    .font(AppFont.headline)
                    .foregroundStyle(.textPrimary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                HStack(alignment: .firstTextBaseline, spacing: Spacing.xxs) {
                    Text(verbatim: NutritionFormat.kcal(totals.kcal))
                        .numberFont(.medium)
                        .foregroundStyle(.textPrimary)
                    Text("kcal")
                        .font(AppFont.footnote)
                        .foregroundStyle(.textSecondary)
                }
                .fixedSize()
            }
            MacroSummary(totals: totals)
        }
        .padding(Spacing.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.accentSoft, in: .rect(cornerRadius: Radius.card, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

// Carte « Pour 64 g » de la fiche (Food detail 24:506) : énergie en grand, puis une rangée par macronutriment,
// valeur à droite. Surface de carte, comme dans Figma (la carte « Total du repas » de l'éditeur est sur accent/soft).
struct NutritionDetailCard: View {
    let title: Text
    let totals: NutritionTotals

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {
            HStack(alignment: .firstTextBaseline, spacing: Spacing.xs) {
                title
                    .font(AppFont.headline)
                    .foregroundStyle(.textPrimary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                HStack(alignment: .firstTextBaseline, spacing: Spacing.xxs) {
                    Text(verbatim: NutritionFormat.kcal(totals.kcal))
                        .numberFont(.large)
                        .foregroundStyle(.textPrimary)
                    Text("kcal")
                        .font(AppFont.footnote)
                        .foregroundStyle(.textSecondary)
                }
                .fixedSize()
            }
            .accessibilityElement(children: .combine)
            MacroRow(color: .macroProtein, label: Text("Protéines"), grams: totals.proteinG)
            MacroRow(color: .macroCarbs, label: Text("Glucides"), grams: totals.carbsG)
            MacroRow(color: .macroFat, label: Text("Lipides"), grams: totals.fatG)
        }
        .card()
    }
}

private struct MacroRow: View {
    let color: Color
    let label: Text
    let grams: Decimal

    var body: some View {
        HStack(spacing: Spacing.xs) {
            Circle()
                .fill(color)
                .frame(width: 8, height: 8)
                .accessibilityHidden(true)
            label
                .font(AppFont.subheadline)
                .foregroundStyle(.textPrimary)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text("\(NutritionFormat.grams(grams)) g", comment: "Quantité en grammes.")
                .font(AppFont.subheadlineEmphasized)
                .foregroundStyle(.textPrimary)
                .monospacedDigit()
        }
        .accessibilityElement(children: .combine)
    }
}

extension MealType {
    // Bouton de la fiche ou de la quantité : « Ajouter au déjeuner ».
    var addTitle: LocalizedStringResource {
        switch self {
        case .breakfast:
            LocalizedStringResource("Ajouter au petit-déjeuner", comment: "Bouton : ajoute l'aliment au repas en cours.")
        case .lunch:
            LocalizedStringResource("Ajouter au déjeuner", comment: "Bouton : ajoute l'aliment au repas en cours.")
        case .dinner:
            LocalizedStringResource("Ajouter au dîner", comment: "Bouton : ajoute l'aliment au repas en cours.")
        case .snack:
            LocalizedStringResource("Ajouter à la collation", comment: "Bouton : ajoute l'aliment au repas en cours.")
        }
    }
}
