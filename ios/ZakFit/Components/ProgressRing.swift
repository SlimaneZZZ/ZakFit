import SwiftUI

// Anneau de progression des composants Calorie Ring (7:72) et Macro Ring (8:122) de Figma.
// `progress` est borné entre 0 et 1 : un dépassement remplit l'anneau, le texte dit le reste.
// Le contenu du centre est libre (chiffres, libellés).
struct ProgressRing<Center: View>: View {
    let progress: Double
    var tint: Color = .accentDefault
    var lineWidth: CGFloat = 12
    @ViewBuilder var center: () -> Center

    private var clamped: Double { min(max(progress, 0), 1) }

    var body: some View {
        ZStack {
            Circle()
                .stroke(.fillSecondary, lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: clamped)
                .stroke(tint, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.smooth, value: clamped)
            center()
                .padding(lineWidth)
        }
        .padding(lineWidth / 2)
    }
}

extension ProgressRing where Center == EmptyView {
    init(progress: Double, tint: Color = .accentDefault, lineWidth: CGFloat = 12) {
        self.init(progress: progress, tint: tint, lineWidth: lineWidth) { EmptyView() }
    }
}

#Preview("Rings") {
    HStack(spacing: Spacing.lg) {
        ProgressRing(progress: 0.51, lineWidth: 14) {
            VStack {
                Text("1 240").font(.title.bold())
                Text("sur 2 440 kcal").font(.caption).foregroundStyle(.textSecondary)
            }
        }
        .frame(width: 160, height: 160)
        ProgressRing(progress: 0.67, tint: .macroProtein, lineWidth: 8) {
            Text("67 %").font(.caption.bold())
        }
        .frame(width: 72, height: 72)
        ProgressRing(progress: 1.2, tint: .statusDanger, lineWidth: 8)
            .frame(width: 72, height: 72)
    }
    .padding()
}
