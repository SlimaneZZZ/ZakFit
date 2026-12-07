import SwiftUI

enum LabeledFieldKind {
    case text
    case secure
}

// Champ du composant Figma 6:40 : libellé toujours visible, contour gris, orange au focus,
// rouge de 2 avec un message d'aide en cas d'erreur (6:31). L'erreur l'emporte sur le focus.
struct LabeledField<FocusValue: Hashable>: View {
    private let title: LocalizedStringKey
    @Binding private var text: String
    private let prompt: LocalizedStringResource?
    private let systemImage: String?
    private let kind: LabeledFieldKind
    private let errorMessage: LocalizedStringResource?
    private let externalFocus: FocusState<FocusValue?>.Binding?
    private let focusValue: FocusValue

    // Sert quand l'écran ne fournit pas son propre état de focus.
    @FocusState private var ownFocus: FocusValue?
    @ScaledMetric(relativeTo: .body) private var iconWidth: CGFloat = 20

    // L'écran garde la main sur le focus (passage au champ suivant, validation à la sortie).
    init(
        _ title: LocalizedStringKey,
        text: Binding<String>,
        prompt: LocalizedStringResource? = nil,
        systemImage: String? = nil,
        kind: LabeledFieldKind = .text,
        errorMessage: LocalizedStringResource? = nil,
        focus: FocusState<FocusValue?>.Binding,
        equals value: FocusValue
    ) {
        self.init(
            title: title,
            text: text,
            prompt: prompt,
            systemImage: systemImage,
            kind: kind,
            errorMessage: errorMessage,
            externalFocus: focus,
            focusValue: value
        )
    }

    private init(
        title: LocalizedStringKey,
        text: Binding<String>,
        prompt: LocalizedStringResource?,
        systemImage: String?,
        kind: LabeledFieldKind,
        errorMessage: LocalizedStringResource?,
        externalFocus: FocusState<FocusValue?>.Binding?,
        focusValue: FocusValue
    ) {
        self.title = title
        _text = text
        self.prompt = prompt
        self.systemImage = systemImage
        self.kind = kind
        self.errorMessage = errorMessage
        self.externalFocus = externalFocus
        self.focusValue = focusValue
    }

    private var focus: FocusState<FocusValue?>.Binding {
        externalFocus ?? $ownFocus
    }

    private var isFocused: Bool {
        focus.wrappedValue == focusValue
    }

    private var hasError: Bool {
        errorMessage != nil
    }

    private var borderColor: Color {
        hasError ? .statusDanger : (isFocused ? .accentDefault : .borderSeparator)
    }

    private var borderWidth: CGFloat {
        hasError || isFocused ? 2 : 1
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.labelToField) {
            Text(title)
                .font(AppFont.footnote)
                .foregroundStyle(.textSecondary)
                .accessibilityHidden(true)

            HStack(spacing: 10) {
                if let systemImage {
                    Image(systemName: systemImage)
                        .font(AppFont.body)
                        .foregroundStyle(.iconSecondary)
                        .frame(width: iconWidth)
                        .accessibilityHidden(true)
                }
                input
                    .font(AppFont.body)
                    .foregroundStyle(.textPrimary)
                    .tint(.accentStrong)
                    .focused(focus, equals: focusValue)
                    .accessibilityLabel(Text(title))
                    .accessibilityHint(errorMessage.map { Text($0) } ?? Text(verbatim: ""))
            }
            .padding(.horizontal, Spacing.md)
            .padding(.vertical, Spacing.sm)
            .frame(minHeight: Metrics.fieldHeight)
            .background(.bgSurface, in: .rect(cornerRadius: Radius.field, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: Radius.field, style: .continuous)
                    .strokeBorder(borderColor, lineWidth: borderWidth)
            }
            .contentShape(.rect)
            .onTapGesture { focus.wrappedValue = focusValue }
            .animation(.easeOut(duration: 0.15), value: isFocused)

            if let errorMessage {
                // Lu par VoiceOver avec le champ (indice), d'où le masquage ici.
                Text(withoutLinks: errorMessage)
                    .font(AppFont.footnote)
                    .foregroundStyle(.statusDangerText)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityHidden(true)
            }
        }
    }

    @ViewBuilder
    private var input: some View {
        switch kind {
        case .text:
            TextField(text: $text, prompt: promptText) { Text(title) }
        case .secure:
            SecureField(text: $text, prompt: promptText) { Text(title) }
        }
    }

    private var promptText: Text? {
        prompt.map { Text(withoutLinks: $0).foregroundStyle(.textTertiary) }
    }
}

extension LabeledField where FocusValue == Bool {
    // Focus géré par le champ lui-même.
    init(
        _ title: LocalizedStringKey,
        text: Binding<String>,
        prompt: LocalizedStringResource? = nil,
        systemImage: String? = nil,
        kind: LabeledFieldKind = .text,
        errorMessage: LocalizedStringResource? = nil
    ) {
        self.init(
            title: title,
            text: text,
            prompt: prompt,
            systemImage: systemImage,
            kind: kind,
            errorMessage: errorMessage,
            externalFocus: nil,
            focusValue: true
        )
    }
}

#if DEBUG
#Preview("Fields, light") {
    LabeledFieldPreview()
        .preferredColorScheme(.light)
}

#Preview("Fields, dark") {
    LabeledFieldPreview()
        .preferredColorScheme(.dark)
}

private struct LabeledFieldPreview: View {
    @State private var empty = ""
    @State private var email = "zak@exemple"
    @State private var password = "motdepasse"

    var body: some View {
        VStack(spacing: Spacing.betweenFields) {
            LabeledField(
                DemoText.key("Adresse e-mail"),
                text: $empty,
                prompt: DemoText.resource("zak@exemple.fr"),
                systemImage: "envelope"
            )
            LabeledField(
                DemoText.key("Adresse e-mail"),
                text: $email,
                systemImage: "envelope",
                errorMessage: DemoText.resource("Format attendu : nom@domaine.fr")
            )
            LabeledField(
                DemoText.key("Mot de passe"),
                text: $password,
                systemImage: "lock",
                kind: .secure
            )
        }
        .padding(Spacing.screenMargin)
        .frame(maxHeight: .infinity)
        .background(.bgGrouped)
    }
}
#endif
