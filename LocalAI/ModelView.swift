import SwiftUI
import UniformTypeIdentifiers

struct ModelView: View {
    @EnvironmentObject private var store: ChatStore
    @AppStorage("contextSize") private var contextSize = 0
    @AppStorage("useGPU") private var useGPU = true
    @AppStorage("appLanguage") private var language = "system"
    private var s: Strings { Strings(language: language) }
    @State private var customURL = ""
    @State private var showImporter = false

    var body: some View {
        NavigationStack {
            List {
                Section(s("thisDevice")) {
                    HStack {
                        LabeledContent("RAM", value: "約\(DeviceInfo.ramGB)GB")
                        InfoButton(term: "RAM")
                    }
                    LabeledContent(s("recommendedModel"), value: DeviceInfo.recommendedPreset.name)
                    LabeledContent(s("recommendedContext"), value: "\(DeviceInfo.recommendedContext)")
                }

                Section(s("recommendedModels")) {
                    ForEach(Presets.models) { preset in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text(preset.name)
                                    .font(.subheadline.bold())
                                if preset.id == DeviceInfo.recommendedPreset.id {
                                    Text(s("recommended"))
                                        .font(.caption.bold())
                                        .foregroundStyle(.green)
                                } else if DeviceInfo.ramGB < preset.minRAMGB {
                                    Text(s("lowRAM"))
                                        .font(.caption.bold())
                                        .foregroundStyle(.orange)
                                }
                            }
                            HStack { Text("\(formatBytes(preset.size))・\(preset.note)"); InfoButton(term: "Q4_K_M") }
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            presetAction(preset)
                        }
                        .padding(.vertical, 4)
                    }
                }

                Section(s("localModels")) {
                    if store.models.isEmpty {
                        Text(s("noModels"))
                            .foregroundStyle(.secondary)
                    }
                    ForEach(store.models) { model in
                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(model.name)
                                    .font(.subheadline)
                                    .lineLimit(2)
                                Text(formatBytes(model.size))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            if store.loadedModelName == model.name {
                                Button(s("unload")) { store.unload() }
                                    .buttonStyle(.bordered)
                            } else {
                                Button(s("load")) {
                                    store.load(model, contextSize: contextSize == 0 ? DeviceInfo.recommendedContext : contextSize, useGPU: useGPU)
                                }
                                .buttonStyle(.borderedProminent)
                                .disabled(store.isLoadingModel || store.isGenerating)
                            }
                        }
                        .swipeActions {
                            Button(s("delete"), role: .destructive) {
                                store.delete(model)
                            }
                        }
                    }
                }

                Section(s("customGGUF")) {
                    TextField("https://…/model.gguf", text: $customURL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                    Button(s("downloadFromURL")) {
                        downloadCustom()
                    }
                    .disabled(store.downloadingName != nil || customURL.isEmpty)
                    Button(s("importFile")) {
                        showImporter = true
                    }
                    Text("任意のGGUFモデルを取り込めます。端末のRAMに合ったモデルを選んでください。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle(s("models"))
            .refreshable { store.refreshModels() }
            .fileImporter(
                isPresented: $showImporter,
                allowedContentTypes: [UTType(filenameExtension: "gguf") ?? .data, .data],
                allowsMultipleSelection: false
            ) { result in
                if case .success(let urls) = result, let url = urls.first {
                    store.importModel(from: url)
                }
            }
        }
    }

    @ViewBuilder
    private func presetAction(_ preset: PresetModel) -> some View {
        if store.downloadingName == preset.fileName {
            HStack {
                ProgressView(value: store.downloadProgress)
                Text("\(Int(store.downloadProgress * 100))%")
                    .font(.caption.monospacedDigit())
                Button(s("cancel"), role: .destructive) { store.cancelDownload() }
            }
        } else if store.isDownloaded(preset) {
            Label(s("downloaded"), systemImage: "checkmark.circle.fill")
                .font(.caption)
                .foregroundStyle(.green)
        } else {
            Button(s("download")) { store.download(preset) }
                .buttonStyle(.bordered)
                .disabled(store.downloadingName != nil)
        }
    }

    private func downloadCustom() {
        guard let url = URL(string: customURL.trimmingCharacters(in: .whitespacesAndNewlines)),
              url.scheme == "https" || url.scheme == "http",
              url.pathExtension.lowercased() == "gguf" else {
            store.errorMessage = "GGUFファイルのURLを入力してください"
            return
        }
        store.download(url: url, fileName: url.lastPathComponent)
    }
}