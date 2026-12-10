import SwiftUI

// Feuille « Exporter en CSV » (UC27, US25), ouverte depuis l'Historique : deux dates, le contenu, puis le bouton
// « Préparer le fichier ». Une fois le fichier reçu, « Partager le fichier » ouvre la feuille de partage d'iOS.
struct ExportSheet: View {
    @State private var viewModel: ExportViewModel
    @Environment(\.dismiss) private var dismiss

    init(viewModel: ExportViewModel) {
        _viewModel = State(initialValue: viewModel)
    }

    var body: some View {
        @Bindable var viewModel = viewModel
        NavigationStack {
            Form {
                Section {
                    DatePicker("Du", selection: $viewModel.from, in: ...viewModel.today, displayedComponents: .date)
                        .accessibilityIdentifier("export.from")
                    DatePicker("Au", selection: $viewModel.to, in: ...viewModel.today, displayedComponents: .date)
                        .accessibilityIdentifier("export.to")
                } header: {
                    Text("Période")
                } footer: {
                    if let problem = viewModel.periodProblem {
                        Text(problem)
                            .foregroundStyle(.statusDangerText)
                            .accessibilityIdentifier("export.periodProblem")
                    }
                }

                Section {
                    Picker("Contenu", selection: $viewModel.content) {
                        ForEach(ExportContent.allCases) { content in
                            Text(content.title).tag(content)
                        }
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                    .accessibilityIdentifier("export.content")
                } header: {
                    Text("Contenu")
                } footer: {
                    Text("Un fichier CSV, une ligne par aliment et par séance, à ouvrir dans un tableur.")
                }

                Section {
                    if let error = viewModel.appError {
                        ErrorBanner(error: error)
                    }
                    if let fileURL = viewModel.fileURL {
                        ShareLink(item: fileURL) {
                            Label("Partager le fichier", systemImage: "square.and.arrow.up")
                        }
                        .accessibilityIdentifier("export.share")
                    } else {
                        Button {
                            Task { await viewModel.export() }
                        } label: {
                            HStack {
                                Label("Préparer le fichier", systemImage: "doc.text")
                                if viewModel.isLoading {
                                    Spacer()
                                    ProgressView()
                                }
                            }
                        }
                        .disabled(!viewModel.canExport)
                        .accessibilityIdentifier("export.prepare")
                    }
                }
            }
            // Une autre période ou un autre contenu : il faut préparer un nouveau fichier.
            .onChange(of: viewModel.from) { viewModel.choiceChanged() }
            .onChange(of: viewModel.to) { viewModel.choiceChanged() }
            .onChange(of: viewModel.content) { viewModel.choiceChanged() }
            .tint(.accentDefault)
            .navigationTitle("Exporter en CSV")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Fermer", systemImage: "xmark") { dismiss() }
                        .accessibilityIdentifier("export.close")
                }
            }
        }
    }
}
