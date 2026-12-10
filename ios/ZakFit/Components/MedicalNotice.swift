import SwiftUI

// Mention RG50, sur le consentement et dans les réglages.
struct MedicalNotice: View {
    var body: some View {
        Label {
            Text("ZakFit ne remplace pas un avis médical. Les valeurs calculées sont des estimations.")
                .fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: "info.circle")
                .foregroundStyle(.iconSecondary)
        }
        .font(AppFont.footnote)
        .foregroundStyle(.textSecondary)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

#Preview("Medical notice, light") {
    MedicalNotice()
        .padding(Spacing.screenMargin)
        .background(.bgGrouped)
}

#Preview("Medical notice, dark") {
    MedicalNotice()
        .padding(Spacing.screenMargin)
        .background(.bgGrouped)
        .preferredColorScheme(.dark)
}
