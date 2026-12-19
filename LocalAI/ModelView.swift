import SwiftUI
import UniformTypeIdentifiers

struct ModelView: View {
    @EnvironmentObject private var store: ChatStore
    @AppStorage("contextSize") private var contextSize = 0
    @AppStorage("useGPU") private var useGPU = true
    @State private var customURL = ""
    @State private var showImporter = false

    var body: some View {
        NavigationStack {
            List {
                Section("この端末") {
                    LabeledContent("RAM", value: "約\(DeviceInfo.ramGB)GB")
                    LabeledContent("おすすめモデル", value: DeviceInfo.recommendedPreset.name)
                    LabeledContent("おすすめコンテキスト", value: "\(DeviceInfo.recommendedContext)")
                }

                Section("おすすめモデル") {
                    ForEach(Presets.models) { preset in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text(preset.name)
                                    .font(.subheadline.bold())
                                if preset.id == DeviceInfo.recommendedPreset.id {
                                    Text("おすすめ")
                                        .font(.caption.bold())
                                        .foregroundStyle(.green)
                                } else if DeviceInfo.ramGB < preset.minRAMGB {
                                    Text("RAM不足の可能性")
                                        .font(.caption.bold())
                                        .foregroundStyle(.orange)
                                }
                            }
                            Text("\(formatBytes(preset.size))・\(preset.note)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            presetAction(preset)
                        }
                        .padding(.vertical, 4)
                    }
                }

                Section("端末内のモデル") {
                    if store.models.isEmpty {
                        Text("まだモデルがありません")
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
                                Button("解放") { store.unload() }
                                    .buttonStyle(.bordered)
                            } else {
                                Button("読込") {
                                    store.load(model, contextSize: contextSize == 0 ? DeviceInfo.recommendedContext : contextSize, useGPU: useGPU)
                                }
                                .buttonStyle(.borderedProminent)
                                .disabled(store.isLoadingModel || store.isGenerating)
                            }
                        }
                        .swipeActions {
                            Button("削除", role: .destructive) {
                                store.delete(model)
                            }
                        }
                    }
                }

                Section("任意のGGUF") {
                    TextField("https://…/model.gguf", text: $customURL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                    Button("URLからダウンロード") {
                        downloadCustom()
                    }
                    .disabled(store.downloadingName != nil || customURL.isEmpty)
                    Button("ファイルから取り込む") {
                        showImporter = true
                    }
                    Text("任意のGGUFモデルを取り込めます。端末のRAMに合ったモデルを選んでください。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("モデル")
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
                Button("取消", role: .destructive) { store.cancelDownload() }
            }
        } else if store.isDownloaded(preset) {
            Label("取得済み", systemImage: "checkmark.circle.fill")
                .font(.caption)
                .foregroundStyle(.green)
        } else {
            Button("ダウンロード") { store.download(preset) }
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

struct SettingsView: View {
    @AppStorage("systemPrompt") private var systemPrompt = "あなたは親切なアシスタントです。日本語で簡潔に答えてください。"
    @AppStorage("temperature") private var temperature = 0.7
    @AppStorage("maxTokens") private var maxTokens = 512
    @AppStorage("contextSize") private var contextSize = 0
    @AppStorage("useGPU") private var useGPU = true

    var body: some View {
        NavigationStack {
            Form {
                Section("システムプロンプト") {
                    TextEditor(text: $systemPrompt)
                        .frame(minHeight: 110)
                }

                Section("生成") {
                    VStack(alignment: .leading) {
                        HStack {
                            Text("Temperature")
                            Spacer()
                            Text(String(format: "%.2f", temperature))
                                .foregroundStyle(.secondary)
                        }
                        Slider(value: $temperature, in: 0...1.5, step: 0.05)
                    }
                    Stepper("最大トークン: \(maxTokens)", value: $maxTokens, in: 64...2048, step: 64)
                }

                Section("モデル読込") {
                    Picker("コンテキスト", selection: $contextSize) {
                        Text("自動（\(DeviceInfo.recommendedContext)）").tag(0)
                        Text("1024").tag(1024)
                        Text("2048").tag(2048)
                        Text("4096").tag(4096)
                        Text("8192").tag(8192)
                    }
                    Toggle("Metal GPUを使う", isOn: $useGPU)
                    Text("変更は次にモデルを読み込むときに反映されます。自動では端末のRAMに合わせた値を使います。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Section {
                    Text("会話とモデルは端末内に保存されます。モデル取得後は通信なしで生成できます。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("設定")
        }
    }
}
