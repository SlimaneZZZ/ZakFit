import Charts
import SwiftUI

// Une barre du graphique : un jour (semaine, mois, plage courte) ou une semaine (plage longue).
struct HistoryChartBar: Identifiable, Equatable {
    enum Style: Equatable {
        // Jour terminé ou semaine passée : barre orange.
        case done
        // Jour en cours : barre pâle (Figma : pointillés, fond pâle).
        case current
        // Jour futur ou sans repas : petit trait gris.
        case empty
    }

    let id: String
    // Sous la barre : « L », « 9 », « 3 nov. ».
    let axisLabel: String
    // Pour VoiceOver : « Mardi 25 novembre ».
    let spokenTitle: String
    let consumedKcal: Decimal
    let burnedKcal: Decimal?
    let targetKcal: Int?
    let style: Style
}

// Graphique « consommé contre brûlé » (D3) : barres du consommé, ligne pointillée par cible distincte (U2),
// points reliés des kcal brûlées. Les Decimal passent en Double pour Charts, comme dans WeightView.
struct HistoryChart: View {
    let bars: [HistoryChartBar]
    let targets: [Int]
    // Libellé de l'axe une barre sur `axisStride` (le mois en compte jusqu'à 31).
    let axisStride: Int

    private static func double(_ value: Decimal) -> Double {
        NSDecimalNumber(decimal: value).doubleValue
    }

    private var maxValue: Double {
        let consumed = bars.map { Self.double($0.consumedKcal) }
        let burned = bars.compactMap { $0.burnedKcal.map(Self.double) }
        let goals = targets.map(Double.init)
        return max((consumed + burned + goals).max() ?? 0, 500) * 1.1
    }

    // Hauteur du petit trait d'un jour vide.
    private var stubHeight: Double { maxValue * 0.015 }

    private var axisValues: [String] {
        bars.enumerated().filter { $0.offset % max(axisStride, 1) == 0 }.map(\.element.id)
    }

    private var labels: [String: String] {
        Dictionary(uniqueKeysWithValues: bars.map { ($0.id, $0.axisLabel) })
    }

    // Brûlé seulement sur les jours passés et aujourd'hui.
    private var burnedBars: [HistoryChartBar] {
        bars.filter { $0.burnedKcal != nil }
    }

    var body: some View {
        Chart {
            ForEach(bars) { bar in
                consumedMark(bar)
            }
            ForEach(targets, id: \.self) { target in
                RuleMark(y: .value("Objectif", target))
                    .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                    .foregroundStyle(Color.textSecondary)
                    .accessibilityHidden(true)
            }
            ForEach(burnedBars) { bar in
                LineMark(
                    x: .value("Jour", bar.id),
                    y: .value("Brûlé", Self.double(bar.burnedKcal ?? 0)),
                    series: .value("Série", "burned")
                )
                .foregroundStyle(Color.historyBurned)
                .lineStyle(StrokeStyle(lineWidth: 2))
                .accessibilityHidden(true)
                PointMark(
                    x: .value("Jour", bar.id),
                    y: .value("Brûlé", Self.double(bar.burnedKcal ?? 0))
                )
                .foregroundStyle(Color.historyBurned)
                .symbolSize(36)
                .accessibilityHidden(true)
            }
        }
        .chartXScale(domain: bars.map(\.id))
        .chartYScale(domain: 0...maxValue)
        .chartXAxis {
            AxisMarks(values: axisValues) { value in
                AxisValueLabel {
                    if let id = value.as(String.self) {
                        Text(verbatim: labels[id] ?? "")
                            .font(AppFont.caption)
                            .foregroundStyle(.textSecondary)
                    }
                }
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { _ in
                AxisGridLine()
                AxisValueLabel()
            }
        }
        .chartLegend(.hidden)
        .accessibilityIdentifier("history.chart")
    }

    @ChartContentBuilder
    private func consumedMark(_ bar: HistoryChartBar) -> some ChartContent {
        let value = Self.double(bar.consumedKcal)
        switch bar.style {
        case .done:
            BarMark(x: .value("Jour", bar.id), y: .value("Consommé", value), width: .ratio(0.6))
                .foregroundStyle(Color.accentDefault)
                .cornerRadius(4)
                .accessibilityLabel(Text(verbatim: bar.spokenTitle))
                .accessibilityValue(Text(verbatim: spokenValue(bar)))
        case .current:
            BarMark(x: .value("Jour", bar.id), y: .value("Consommé", max(value, stubHeight)), width: .ratio(0.6))
                .foregroundStyle(Color.accentDefault.opacity(0.35))
                .cornerRadius(4)
                .accessibilityLabel(Text(verbatim: bar.spokenTitle))
                .accessibilityValue(Text(verbatim: spokenValue(bar)))
        case .empty:
            BarMark(x: .value("Jour", bar.id), yStart: .value("Consommé", 0), yEnd: .value("Consommé", stubHeight), width: .ratio(0.6))
                .foregroundStyle(Color.fillSecondary)
                .cornerRadius(2)
                .accessibilityLabel(Text(verbatim: bar.spokenTitle))
                .accessibilityValue(Text(verbatim: spokenValue(bar)))
        }
    }

    // « 1 240 kcal consommées, 520 kcal brûlées, objectif 2 440 kcal », « en cours » pour aujourd'hui.
    private func spokenValue(_ bar: HistoryChartBar) -> String {
        var parts = [String(localized: "\(NutritionFormat.kcal(bar.consumedKcal)) kcal consommées", comment: "VoiceOver, barre de l'historique.")]
        if let burned = bar.burnedKcal {
            parts.append(String(localized: "\(NutritionFormat.kcal(burned)) kcal brûlées", comment: "VoiceOver, barre de l'historique."))
        }
        if let target = bar.targetKcal {
            parts.append(String(localized: "objectif \(NutritionFormat.kcal(Decimal(target))) kcal", comment: "VoiceOver, barre de l'historique : cible du jour."))
        }
        if bar.style == .current {
            parts.append(String(localized: "en cours", comment: "Jour d'aujourd'hui, pas encore terminé."))
        }
        return parts.joined(separator: ", ")
    }
}

// Légende sous le graphique : consommé, brûlé, objectif(s).
struct HistoryChartLegend: View {
    let targets: [Int]

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: Spacing.md) { items }
            VStack(alignment: .leading, spacing: Spacing.xxs) { items }
        }
        .font(AppFont.caption)
        .foregroundStyle(.textSecondary)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var items: some View {
        Label {
            Text("Consommé", comment: "Légende du graphique : kcal des repas.")
        } icon: {
            RoundedRectangle(cornerRadius: 2).fill(Color.accentDefault).frame(width: 10, height: 10)
        }
        Label {
            Text("Brûlé", comment: "Légende du graphique : kcal des séances (RG40).")
        } icon: {
            Circle().fill(Color.historyBurned).frame(width: 8, height: 8)
        }
        if !targets.isEmpty {
            Label {
                Text("Objectif \(targets.map { NutritionFormat.kcal(Decimal($0)) }.formatted(.list(type: .and, width: .narrow)))", comment: "Légende du graphique : cible(s) du jour, par exemple « Objectif 2 440 ».")
            } icon: {
                DashedLine().stroke(Color.textSecondary, style: StrokeStyle(lineWidth: 1.5, dash: [3, 2])).frame(width: 14, height: 2)
            }
        }
    }
}

private struct DashedLine: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.midY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        return path
    }
}

extension Color {
    // Série « Brûlé » du graphique et de sa légende (relecture H S2) : une couleur neutre de la palette, sans le sens
    // « protéines » du tableau de bord, distincte des barres (accent) et de la ligne d'objectif (texte secondaire).
    static let historyBurned = Color.textPrimary
}
