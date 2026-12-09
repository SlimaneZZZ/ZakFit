import SwiftUI

// Rappels (Figma 39:1233). Figma montre « Repas manquant » et « Objectif de la semaine » : l'écran suit
// les 4 types de l'API, avec des libellés adaptés (décision Q3). Aperçu de la notification en bas.
struct RemindersView: View {
    @State private var viewModel: RemindersViewModel

    init(viewModel: RemindersViewModel) {
        _viewModel = State(initialValue: viewModel)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.md) {
                switch viewModel.state {
                case .idle, .loading:
                    ProgressView().frame(maxWidth: .infinity, minHeight: 200)
                case .failed(let error):
                    ErrorBanner(error: error)
                    Button("Réessayer") { Task { await viewModel.load() } }
                        .buttonStyle(.secondaryAction)
                case .loaded(let settings):
                    if let error = viewModel.error {
                        ErrorBanner(error: error)
                    }
                    if viewModel.notificationsDenied {
                        Label {
                            Text("Les notifications sont refusées : autorise-les pour ZakFit dans Réglages, puis Notifications, pour recevoir tes rappels.")
                        } icon: {
                            ScaledPictogramView(.notificationsOff, size: 22, relativeTo: .footnote)
                        }
                            .font(AppFont.footnote)
                            .foregroundStyle(.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("reminders.notificationsDenied")
                    }
                    VStack(spacing: 0) {
                        ForEach(settings) { setting in
                            Toggle(isOn: Binding(
                                get: { setting.isEnabled },
                                set: { value in Task { await viewModel.setEnabled(value, for: setting.kind) } }
                            )) {
                                Label {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(setting.kind.title)
                                            .font(AppFont.body)
                                            .foregroundStyle(.textPrimary)
                                        Text(setting.kind.detail)
                                            .font(AppFont.footnote)
                                            .foregroundStyle(.textSecondary)
                                    }
                                    .fixedSize(horizontal: false, vertical: true)
                                } icon: {
                                    Image(systemName: setting.kind.systemImage)
                                        .foregroundStyle(.accentStrong)
                                }
                            }
                            .tint(.accentDefault)
                            .disabled(viewModel.savingKind != nil)
                            .padding(.horizontal, Spacing.md)
                            .padding(.vertical, Spacing.sm)
                            .frame(minHeight: Metrics.minTapTarget)
                            .accessibilityIdentifier("reminders.\(setting.kind.rawValue)")
                            if setting.id != settings.last?.id {
                                Divider().padding(.leading, Spacing.md)
                            }
                        }
                    }
                    .card(padding: 0)

                    DatePicker(
                        selection: Binding(
                            get: { viewModel.timeAsDate },
                            set: { value in Task { await viewModel.setTime(value) } }
                        ),
                        displayedComponents: .hourAndMinute
                    ) {
                        Text("Heure des rappels")
                            .font(AppFont.body)
                            .foregroundStyle(.textPrimary)
                    }
                    .tint(.accentDefault)
                    .disabled(viewModel.savingKind != nil)
                    .card(padding: Spacing.sm)
                    .accessibilityIdentifier("reminders.time")

                    // Échec partiel du changement d'heure : l'écran ne laisse pas croire que tout a suivi.
                    if viewModel.hasPendingTimeChange {
                        VStack(alignment: .leading, spacing: Spacing.sm) {
                            Label("Certains rappels sont restés à l'ancienne heure.", systemImage: "exclamationmark.triangle")
                                .font(AppFont.footnote)
                                .foregroundStyle(.textSecondary)
                                .fixedSize(horizontal: false, vertical: true)
                            Button("Réessayer") { Task { await viewModel.retryTimeChange() } }
                                .buttonStyle(.secondaryAction)
                                .disabled(viewModel.savingKind != nil)
                                .accessibilityIdentifier("reminders.retryTime")
                        }
                    }

                    Text("Les rappels sont des notifications de l'iPhone : rien n'est envoyé par le serveur.")
                        .font(AppFont.footnote)
                        .foregroundStyle(.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)

                    if let preview = settings.first(where: \.isEnabled) {
                        NotificationPreview(kind: preview.kind, time: preview.time)
                    }
                }
            }
            .padding(.horizontal, Spacing.screenMargin)
            .padding(.bottom, Spacing.lg)
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
        }
        .background(.bgGrouped)
        .navigationTitle("Rappels")
        .task { await viewModel.load() }
    }
}

// Aperçu d'une notification, comme sur l'écran verrouillé.
private struct NotificationPreview: View {
    let kind: ReminderKind
    let time: ReminderTime
    @Environment(\.locale) private var locale

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            Text("Aperçu")
                .font(AppFont.footnote)
                .foregroundStyle(.textSecondary)
            HStack(alignment: .top, spacing: Spacing.sm) {
                Image("Logo")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 36, height: 36)
                    .clipShape(.rect(cornerRadius: 8, style: .continuous))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    HStack {
                        Text(verbatim: "ZakFit").font(AppFont.subheadlineEmphasized)
                        Spacer()
                        Text(verbatim: RemindersViewModel.displayText(time, locale: locale)).font(AppFont.caption).foregroundStyle(.textSecondary)
                    }
                    Text(kind.notificationBody)
                        .font(AppFont.subheadline)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .foregroundStyle(.textPrimary)
            }
            .padding(Spacing.sm)
            .glassEffect(.regular, in: .rect(cornerRadius: Radius.card, style: .continuous))
        }
        .accessibilityElement(children: .combine)
    }
}

#if DEBUG
#Preview("Reminders") {
    let environment = AppEnvironment.preview(signedIn: true, sessionState: .signedIn(.sample))
    NavigationStack {
        RemindersView(viewModel: RemindersViewModel(
            repository: environment.reminderSettingsRepository,
            scheduler: environment.notificationScheduler,
            session: environment.session
        ))
    }
}
#endif
