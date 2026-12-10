import SwiftUI

// Choix de la feuille Date range : un jour (pousse Day detail) ou une plage (remplace la période de l'écran), U5.
enum DateRangeChoice: Equatable {
    case day(LocalDate)
    case range(from: LocalDate, to: LocalDate)
}

// Feuille History — Date range (Figma 39:1091) : « Une date » / « Une plage », calendrier qui commence le lundi,
// jours futurs désactivés, résumé « Du 1er au 7 novembre · 7 jours » et bouton « Afficher cette période ».
struct DateRangeSheet: View {
    enum Mode: Hashable {
        case date
        case range
    }

    let today: LocalDate
    let timeZone: TimeZone
    let onApply: (DateRangeChoice) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var mode: Mode = .range
    @State private var start: LocalDate?
    @State private var end: LocalDate?
    @State private var month: LocalDate

    init(today: LocalDate, timeZone: TimeZone, onApply: @escaping (DateRangeChoice) -> Void) {
        self.today = today
        self.timeZone = timeZone
        self.onApply = onApply
        _month = State(initialValue: today.firstOfMonth)
    }

    private var choice: DateRangeChoice? {
        guard let start else { return nil }
        switch mode {
        case .date:
            return .day(start)
        case .range:
            let last = end ?? start
            guard start.days(to: last) < HistoryWindow.maxRangeDays else { return nil }
            return .range(from: start, to: last)
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Spacing.md) {
                    Picker("Type de période", selection: $mode) {
                        Text("Une date").tag(Mode.date)
                        Text("Une plage").tag(Mode.range)
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("dateRange.mode")
                    .onChange(of: mode) {
                        end = nil
                    }

                    MonthCalendar(
                        month: $month,
                        today: today,
                        timeZone: timeZone,
                        start: start,
                        end: mode == .range ? end : nil,
                        select: select
                    )
                    .card()

                    summary
                        .font(AppFont.subheadline)
                        .foregroundStyle(.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("dateRange.summary")

                    Button {
                        if let choice { onApply(choice) }
                    } label: {
                        Text(mode == .date ? "Afficher ce jour" : "Afficher cette période")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.primaryAction)
                    .disabled(choice == nil)
                    .accessibilityIdentifier("dateRange.apply")
                }
                .padding(.horizontal, Spacing.screenMargin)
                .padding(.bottom, Spacing.lg)
                .frame(maxWidth: 640)
                .frame(maxWidth: .infinity)
            }
            .background(.bgGrouped)
            .navigationTitle("Choisir une période")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Fermer", systemImage: "xmark") { dismiss() }
                        .accessibilityIdentifier("dateRange.close")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Appliquer", systemImage: "checkmark") {
                        if let choice { onApply(choice) }
                    }
                    .tint(.accentDefault)
                    .disabled(choice == nil)
                    .accessibilityIdentifier("dateRange.confirm")
                }
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }

    // Premier toucher : début ; second : fin (ou nouveau début s'il est avant). Une date : un seul jour.
    private func select(_ day: LocalDate) {
        guard day <= today else { return }
        switch mode {
        case .date:
            start = day
            end = nil
        case .range:
            if let start, end == nil, day >= start {
                end = day
            } else {
                start = day
                end = nil
            }
        }
    }

    @ViewBuilder
    private var summary: some View {
        switch (mode, start) {
        case (.date, nil), (.range, nil):
            Text(mode == .date ? "Touche un jour." : "Touche le premier jour, puis le dernier.")
        case (.date, let day?):
            Text(verbatim: HistoryFormat.dayTitle(day, today: today, timeZone: timeZone))
        case (.range, let first?):
            let last = end ?? first
            let count = first.days(to: last) + 1
            let title = HistoryFormat.rangeTitle(from: first, to: last, today: today, timeZone: timeZone)
            if count > HistoryWindow.maxRangeDays {
                Text("\(title) · \(DayCountText.string(count)). Une plage compte 366 jours au plus.", comment: "Feuille Date range : plage trop longue (limite de l'API).")
                    .foregroundStyle(.statusDangerText)
            } else {
                Text(verbatim: "\(title) · \(DayCountText.string(count))")
            }
        }
    }
}

enum DayCountText {
    static func string(_ count: Int) -> String {
        count == 1
            ? String(localized: "1 jour", comment: "Nombre de jours d'une plage.")
            : String(localized: "\(count) jours", comment: "Nombre de jours d'une plage.")
    }
}

// Calendrier d'un mois, du lundi au dimanche : bornes pleines en orange, fond pâle entre les deux,
// aujourd'hui en orange, jours futurs grisés et désactivés.
private struct MonthCalendar: View {
    @Binding var month: LocalDate
    let today: LocalDate
    let timeZone: TimeZone
    let start: LocalDate?
    let end: LocalDate?
    let select: (LocalDate) -> Void

    private var columns: [GridItem] { Array(repeating: GridItem(.flexible(), spacing: 0), count: 7) }

    // Initiales du lundi au dimanche, dans la langue de l'appareil.
    private var weekdaySymbols: [String] {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = .autoupdatingCurrent
        let symbols = calendar.veryShortStandaloneWeekdaySymbols
        return Array(symbols[1...]) + [symbols[0]]
    }

    // Cases vides avant le 1er, puis les jours du mois.
    private var cells: [LocalDate?] {
        let leading = month.days(to: month.isoWeekMonday) * -1
        let count = month.days(to: month.lastOfMonth) + 1
        return Array(repeating: nil, count: leading) + (0..<count).map { month.adding(days: $0) }
    }

    private var canShowNextMonth: Bool { month.lastOfMonth < today }

    var body: some View {
        VStack(spacing: Spacing.xs) {
            HStack {
                Text(verbatim: HistoryFormat.monthTitle(month, timeZone: timeZone))
                    .font(AppFont.headline)
                    .foregroundStyle(.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("dateRange.month")
                Spacer()
                Button {
                    month = month.adding(days: -1).firstOfMonth
                } label: {
                    Image(systemName: "chevron.left")
                        .frame(width: Metrics.minTapTarget, height: Metrics.minTapTarget)
                        .contentShape(.rect)
                }
                .foregroundStyle(.accentDefault)
                .accessibilityLabel(Text("Mois précédent"))
                .accessibilityIdentifier("dateRange.previousMonth")
                Button {
                    month = month.lastOfMonth.adding(days: 1)
                } label: {
                    Image(systemName: "chevron.right")
                        .frame(width: Metrics.minTapTarget, height: Metrics.minTapTarget)
                        .contentShape(.rect)
                }
                .foregroundStyle(canShowNextMonth ? Color.accentDefault : Color.textTertiary)
                .disabled(!canShowNextMonth)
                .accessibilityLabel(Text("Mois suivant"))
                .accessibilityIdentifier("dateRange.nextMonth")
            }
            .font(.body.weight(.semibold))
            .buttonStyle(.plain)

            LazyVGrid(columns: columns, spacing: 2) {
                ForEach(Array(weekdaySymbols.enumerated()), id: \.offset) { _, symbol in
                    Text(verbatim: symbol)
                        .font(AppFont.captionEmphasized)
                        .foregroundStyle(.textSecondary)
                        .frame(maxWidth: .infinity)
                        .accessibilityHidden(true)
                }
                ForEach(Array(cells.enumerated()), id: \.offset) { _, day in
                    if let day {
                        DayCell(
                            day: day,
                            today: today,
                            timeZone: timeZone,
                            isBound: day == start || day == end,
                            isInside: isInside(day),
                            select: select
                        )
                    } else {
                        Color.clear.frame(height: Metrics.minTapTarget)
                    }
                }
            }
        }
    }

    private func isInside(_ day: LocalDate) -> Bool {
        guard let start, let end else { return false }
        return start < day && day < end
    }
}

private struct DayCell: View {
    let day: LocalDate
    let today: LocalDate
    let timeZone: TimeZone
    let isBound: Bool
    let isInside: Bool
    let select: (LocalDate) -> Void

    private var isFuture: Bool { day > today }

    var body: some View {
        Button {
            select(day)
        } label: {
            Text(verbatim: HistoryFormat.dayNumber(day, timeZone: timeZone))
                .font(isBound || day == today ? AppFont.subheadlineEmphasized : AppFont.subheadline)
                .monospacedDigit()
                .foregroundStyle(foreground)
                .frame(maxWidth: .infinity, minHeight: Metrics.minTapTarget)
                .background {
                    if isBound {
                        Circle().fill(Color.accentDefault).frame(width: 38, height: 38)
                    } else if isInside {
                        Rectangle().fill(Color.accentSoft)
                    }
                }
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(isFuture)
        .accessibilityLabel(Text(verbatim: HistoryFormat.dayTitle(day, today: today, timeZone: timeZone)))
        .accessibilityAddTraits(isBound ? .isSelected : [])
        .accessibilityIdentifier("dateRange.day.\(day.description)")
    }

    private var foreground: Color {
        if isBound { return .textOnAccent }
        if isFuture { return .textTertiary }
        if day == today { return .accentDefault }
        return .textPrimary
    }
}
