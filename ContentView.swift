import SwiftUI
import UIKit

struct ContentView: View {
    @EnvironmentObject private var store: ChatStore

    var body: some View {
        TabView {
            ChatView()
                .tabItem { Label("チャット", systemImage: "bubble.left.and.bubble.right") }
            ModelView()
                .tabItem { Label("モデル", systemImage: "cpu") }
            SettingsView()
                .tabItem { Label("設定", systemImage: "gearshape") }
        }
        .alert("エラー", isPresented: errorBinding) {
            Button("OK", role: .cancel) { store.errorMessage = nil }
        } message: {
            Text(store.errorMessage ?? "")
        }
    }

    private var errorBinding: Binding<Bool> {
        Binding(
            get: { store.errorMessage != nil },
            set: { if !$0 { store.errorMessage = nil } }
        )
    }
}

struct ChatView: View {
    @EnvironmentObject private var store: ChatStore
    @AppStorage("systemPrompt") private var systemPrompt = "あなたは親切なアシスタントです。日本語で簡潔に答えてください。"
    @AppStorage("temperature") private var temperature = 0.7
    @AppStorage("maxTokens") private var maxTokens = 512
    @State private var input = ""
    @FocusState private var inputFocused: Bool

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                statusBar
                Divider()
                messageList
                Divider()
                inputBar
            }
            .navigationTitle("LocalAI")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(role: .destructive) {
                        store.clearChat()
                    } label: {
                        Image(systemName: "trash")
                    }
                    .disabled(store.messages.isEmpty || store.isGenerating)
                }
            }
        }
    }

    private var statusBar: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(store.loadedModelName == nil ? Color.orange : Color.green)
                .frame(width: 9, height: 9)
            Text(store.isLoadingModel ? "モデル読込中…" : store.loadedModelName ?? "モデル未読込")
                .font(.caption)
                .lineLimit(1)
            Spacer()
            if store.isLoadingModel {
                ProgressView()
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
    }

    private var messageList: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 12) {
                    if store.messages.isEmpty {
                        VStack(spacing: 10) {
                            Image(systemName: "cpu")
                                .font(.system(size: 42))
                                .foregroundStyle(.secondary)
                            Text("「モデル」タブでモデルを取得して読み込むと、オフラインで会話できます。")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                        }
                        .padding(.top, 70)
                        .padding(.horizontal, 28)
                    }

                    ForEach(store.messages) { message in
                        MessageBubble(message: message, isGenerating: store.isGenerating)
                            .id(message.id)
                    }
                }
                .padding(14)
            }
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: store.messages.last?.text) { _ in
                if let last = store.messages.last {
                    proxy.scrollTo(last.id, anchor: .bottom)
                }
            }
            .onChange(of: store.messages.count) { _ in
                if let last = store.messages.last {
                    withAnimation { proxy.scrollTo(last.id, anchor: .bottom) }
                }
            }
        }
    }

    private var inputBar: some View {
        HStack(alignment: .bottom, spacing: 10) {
            TextField("メッセージ", text: $input, axis: .vertical)
                .lineLimit(1...5)
                .textFieldStyle(.roundedBorder)
                .focused($inputFocused)

            if store.isGenerating {
                Button {
                    store.stop()
                } label: {
                    Image(systemName: "stop.circle.fill")
                        .font(.system(size: 32))
                        .foregroundStyle(.red)
                }
            } else {
                Button {
                    let text = input
                    input = ""
                    store.send(
                        text: text,
                        systemPrompt: systemPrompt,
                        temperature: temperature,
                        maxTokens: maxTokens
                    )
                } label: {
                    Image(systemName: "arrow.up.circle.fill")
                        .font(.system(size: 32))
                }
                .disabled(input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(12)
    }
}

struct MessageBubble: View {
    var message: ChatMessage
    var isGenerating: Bool

    var body: some View {
        HStack {
            if message.role == "user" { Spacer(minLength: 42) }
            Group {
                if message.text.isEmpty {
                    HStack(spacing: 8) {
                        ProgressView()
                        Text("生成中…")
                    }
                } else {
                    Text(message.text)
                        .textSelection(.enabled)
                }
            }
            .padding(.horizontal, 13)
            .padding(.vertical, 10)
            .background(
                message.role == "user" ? Color.accentColor : Color.secondary.opacity(0.16),
                in: RoundedRectangle(cornerRadius: 17)
            )
            .foregroundStyle(message.role == "user" ? Color.white : Color.primary)
            .contextMenu {
                Button {
                    UIPasteboard.general.string = message.text
                } label: {
                    Label("コピー", systemImage: "doc.on.doc")
                }
            }
            if message.role != "user" { Spacer(minLength: 42) }
        }
    }
}