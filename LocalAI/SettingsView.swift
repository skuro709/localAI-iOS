import SwiftUI
import UIKit

struct SettingsView: View {
    @EnvironmentObject private var store: ChatStore
    @AppStorage("systemPrompt") private var systemPrompt = "あなたは親切なアシスタントです。日本語で簡潔に答えてください。"
    @AppStorage("temperature") private var temperature = 0.7
    @AppStorage("maxTokens") private var maxTokens = 512
    @AppStorage("contextSize") private var contextSize = 0
    @AppStorage("useGPU") private var useGPU = true
    @AppStorage("appearance") private var appearance = "system"
    @AppStorage("appLanguage") private var language = "system"
    @AppStorage("repositoryURL") private var repositoryURL = "https://github.com/skuro709/local-ai"
    @State private var showClearCache = false
    @State private var cacheSizes: [ChatStore.CacheKind: Int64] = [:]
    @State private var pendingCacheKind: ChatStore.CacheKind?
    @State private var iconName = UIApplication.shared.alternateIconName ?? "default"

    private var s: Strings { Strings(language: language) }

    var body: some View {
        NavigationStack {
            Form {
                Section(s("appearance")) {
                    Picker(s("appearance"), selection: $appearance) {
                        Text(s("system")).tag("system")
                        Text(s("light")).tag("light")
                        Text(s("dark")).tag("dark")
                    }
                    Picker(s("language"), selection: $language) {
                        Text(s("system")).tag("system")
                        Text("日本語").tag("ja")
                        Text("English").tag("en")
                    }
                }

                Section {
                    Picker(s("appIcon"), selection: $iconName) {
                        Text(s("defaultIcon")).tag("default")
                        Text("Dark").tag("AppIconDark")
                        Text("Green").tag("AppIconGreen")
                        Text("Purple").tag("AppIconPurple")
                    }
                    .onChange(of: iconName) { value in
                        UIApplication.shared.setAlternateIconName(value == "default" ? nil : value) { error in
                            if let error { store.errorMessage = error.localizedDescription }
                        }
                    }
                } header: {
                    Text(s("appIcon"))
                }

                Section {
                    HStack {
                        Text(s("systemPrompt"))
                        InfoButton(term: "システムプロンプト")
                    }
                    TextEditor(text: $systemPrompt)
                        .frame(minHeight: 110)
                }

                Section(s("generation")) {
                    VStack(alignment: .leading) {
                        HStack {
                            Text("Temperature")
                            InfoButton(term: "Temperature")
                            Spacer()
                            Text(String(format: "%.2f", temperature))
                                .foregroundStyle(.secondary)
                        }
                        Slider(value: $temperature, in: 0...1.5, step: 0.05)
                    }
                    HStack {
                        Stepper("\(s("maxTokens")): \(maxTokens)", value: $maxTokens, in: 64...2048, step: 64)
                        InfoButton(term: "トークン")
                    }
                }

                Section(s("modelLoadingSection")) {
                    HStack {
                        Picker(s("context"), selection: $contextSize) {
                            Text("\(s("auto"))（\(DeviceInfo.recommendedContext)）").tag(0)
                            Text("1024").tag(1024)
                            Text("2048").tag(2048)
                            Text("4096").tag(4096)
                            Text("8192").tag(8192)
                        }
                        InfoButton(term: "コンテキスト")
                    }
                    HStack {
                        Toggle(s("useGPU"), isOn: $useGPU)
                        InfoButton(term: "Metal GPU")
                    }
                }

                Section {
                    NavigationLink {
                        HelpView()
                    } label: {
                        Label(s.resolved == "en" ? "Help & Glossary" : "使い方・用語集", systemImage: "questionmark.circle")
                    }
                }

                Section(s("cache")) {
                    ForEach(ChatStore.CacheKind.allCases) { kind in
                        HStack {
                            LabeledContent(cacheLabel(kind), value: formatBytes(cacheSizes[kind] ?? 0))
                            Button(s("delete"), role: .destructive) {
                                pendingCacheKind = kind
                            }
                            .disabled((cacheSizes[kind] ?? 0) == 0)
                        }
                    }
                    LabeledContent(s("total"), value: formatBytes(cacheSizes.values.reduce(0, +)))
                    Button(s("clearAllCache"), role: .destructive) {
                        showClearCache = true
                    }
                    HStack(alignment: .top) {
                        Text(s("cacheNote"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        InfoButton(term: "キャッシュ")
                    }
                }

                Section(s("repository")) {
                    TextField("https://github.com/owner/repository", text: $repositoryURL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                    if let url = URL(string: repositoryURL), url.scheme == "https" {
                        Link(destination: url) {
                            HStack(spacing: 12) {
                                Image(systemName: "chevron.left.forwardslash.chevron.right")
                                    .font(.title2)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(s("openRepository")).bold()
                                    Text(repositoryURL)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                                Spacer()
                                Image(systemName: "arrow.up.right")
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.vertical, 6)
                        }
                    }
                }

                Section(s("license")) {
                    NavigationLink {
                        ScrollView {
                            Text(AppInfo.licenseText)
                                .font(.footnote)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding()
                        }
                        .navigationTitle(s("license"))
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "doc.text")
                                .font(.title2)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(s("license")).bold()
                                Text("LocalAI License")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .padding(.vertical, 6)
                    }
                }
            }
            .navigationTitle(s("settings"))
            .onAppear { refreshCacheSizes() }
            .confirmationDialog(s("clearAllCache"), isPresented: $showClearCache, titleVisibility: .visible) {
                Button(s("delete"), role: .destructive) {
                    store.clearCache()
                    refreshCacheSizes()
                }
                Button(s("cancel"), role: .cancel) {}
            } message: {
                Text(s("cacheNote"))
            }
            .confirmationDialog(
                pendingCacheKind.map(cacheLabel) ?? "",
                isPresented: Binding(
                    get: { pendingCacheKind != nil },
                    set: { if !$0 { pendingCacheKind = nil } }
                ),
                titleVisibility: .visible
            ) {
                Button(s("delete"), role: .destructive) {
                    if let kind = pendingCacheKind { store.clearCache(kind) }
                    pendingCacheKind = nil
                    refreshCacheSizes()
                }
                Button(s("cancel"), role: .cancel) { pendingCacheKind = nil }
            }
        }
    }
}


extension SettingsView {
    func cacheLabel(_ kind: ChatStore.CacheKind) -> String {
        switch kind {
        case .chatHistory: return s("chatHistoryCache")
        case .appCache: return s("appCache")
        case .temporary: return s("temporaryCache")
        }
    }

    func refreshCacheSizes() {
        cacheSizes = Dictionary(uniqueKeysWithValues: ChatStore.CacheKind.allCases.map { ($0, store.cacheSize(of: $0)) })
    }
}