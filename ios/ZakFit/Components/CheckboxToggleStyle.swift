import SwiftUI

// Case à cocher du composant Figma 8:100 : rangée de 44, case de 24 au rayon 7.
struct CheckboxToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        CheckboxBody(configuration: configuration)
    }
}

extension ToggleStyle where Self == CheckboxToggleStyle {
    static var checkbox: CheckboxToggleStyle { CheckboxToggleStyle() }
}

private struct CheckboxBody: View {
    let configuration: ToggleStyleConfiguration
    @Environment(\.isEnabled) private var isEnabled
    @ScaledMetric(relativeTo: .body) private var boxSize: CGFloat = 24

    private var box: RoundedRectangle {
        RoundedRectangle(cornerRadius: Radius.checkbox, style: .continuous)
    }

    var body: some View {
        HStack(alignment: .top, spacing: Spacing.sm) {
            ZStack {
                box.fill(configuration.isOn ? Color.accentDefault : Color.clear)
                box.strokeBorder(Color.textTertiary, lineWidth: configuration.isOn ? 0 : 2)
                Image(systemName: "checkmark")
                    .font(.system(size: boxSize * 0.55, weight: .bold))
                    .foregroundStyle(.textOnAccent)
                    .opacity(configuration.isOn ? 1 : 0)
            }
            .frame(width: boxSize, height: boxSize)

            configuration.label
                .font(AppFont.body)
                .foregroundStyle(.textPrimary)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 10)
        .frame(minHeight: Metrics.minTapTarget)
        .contentShape(.rect)
        .onTapGesture { configuration.isOn.toggle() }
        .opacity(isEnabled ? 1 : 0.4)
        // VoiceOver annonce un vrai interrupteur (état et action) plutôt qu'une image.
        .accessibilityRepresentation {
            Toggle(isOn: configuration.$isOn) { configuration.label }
        }
    }
}

#if DEBUG
#Preview("Checkbox, light") {
    CheckboxPreview()
        .preferredColorScheme(.light)
}

#Preview("Checkbox, dark") {
    CheckboxPreview()
        .preferredColorScheme(.dark)
}

private struct CheckboxPreview: View {
    @State private var isAdult = true
    @State private var acceptsTerms = false

    var body: some View {
        VStack(spacing: 0) {
            Toggle(DemoText.key("J'ai 18 ans ou plus"), isOn: $isAdult)
            Toggle(DemoText.key("J'accepte les conditions d'utilisation"), isOn: $acceptsTerms)
        }
        .toggleStyle(.checkbox)
        .padding(Spacing.screenMargin)
        .frame(maxHeight: .infinity)
        .background(.bgGrouped)
    }
}
#endif
