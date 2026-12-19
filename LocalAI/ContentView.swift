import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct ContentView: View {
    @EnvironmentObject private var store: ChatStore
    @AppStorage("appearance") private var appearance = "system"
    @AppStorage("appLanguage") private var language = "system"
    private var s: Strings { Strings(language: language) }

    var body: some View {
        TabView {
            ChatView()
                .tabItem { Label(s("chat"), systemImage: "bubble.left.and.bubble.right") }
            ModelView()
                .tabItem { Label(s("models"), systemImage: "cpu") }
            SettingsView()
                .tabItem { Label(s("settings"), systemImage: "gearshape") }
        }
        .preferredColorScheme(appearance == "light" ? .light : appearance == "dark" ? .dark : nil)
        .alert(s("error"), isPresented: errorBinding) {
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
    @State private var attachments: [ChatAttachment] = []
    @State private var showImporter = false
    @State private var isLoadingAttachment = false
    @State private var showHistory = false
    @AppStorage("appLanguage") private var language = "system"
    private var s: Strings { Strings(language: language) }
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
            .sheet(isPresented: $showHistory) {
                HistoryView()
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    HStack(spacing: 16) {
                        Button {
                            showHistory = true
                        } label: {
                            Image(systemName: "clock.arrow.circlepath")
                        }
                        Button {
                            store.newChat()
                        } label: {
                            Image(systemName: "square.and.pencil")
                        }
                        .disabled(store.isGenerating)
                    }
                }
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
            Text(store.isLoadingModel ? s("modelLoading") : store.loadedModelName ?? s("modelNotLoaded"))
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
                            Text(s("emptyChat"))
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
        VStack(spacing: 8) {
            if !attachments.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(attachments) { attachment in
                            HStack(spacing: 6) {
                                Image(systemName: "paperclip")
                                Text(attachment.name)
                                    .lineLimit(1)
                                Button {
                                    attachments.removeAll { $0.id == attachment.id }
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                }
                            }
                            .font(.caption)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(Color.secondary.opacity(0.16), in: Capsule())
                        }
                    }
                }
            }

            HStack(alignment: .bottom, spacing: 10) {
                Button {
                    showImporter = true
                } label: {
                    if isLoadingAttachment {
                        ProgressView()
                    } else {
                        Image(systemName: "paperclip")
                            .font(.system(size: 22))
                    }
                }
                .disabled(isLoadingAttachment || store.isGenerating)
                .padding(.bottom, 6)

                TextField(s("message"), text: $input, axis: .vertical)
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
                        send()
                    } label: {
                        Image(systemName: "arrow.up.circle.fill")
                            .font(.system(size: 32))
                    }
                    .disabled(!canSend)
                }
            }
        }
        .padding(12)
        .fileImporter(
            isPresented: $showImporter,
            allowedContentTypes: [.item],
            allowsMultipleSelection: true
        ) { result in
            if case .success(let urls) = result {
                loadAttachments(urls)
            }
        }
    }

    private var canSend: Bool {
        !isLoadingAttachment &&
            (!input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !attachments.isEmpty)
    }

    private func loadAttachments(_ urls: [URL]) {
        isLoadingAttachment = true
        Task {
            for url in urls {
                do {
                    attachments.append(try await AttachmentLoader.load(url: url))
                } catch {
                    store.errorMessage = "\(url.lastPathComponent): \(error.localizedDescription)"
                }
            }
            isLoadingAttachment = false
        }
    }

    private func send() {
        let displayText = input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? "添付ファイルの内容を読み取ってください。"
            : input
        var promptText = displayText
        for attachment in attachments {
            promptText += "\n\n[添付ファイル: \(attachment.name)]\n\(attachment.text)"
            if attachment.truncated {
                promptText += "\n[以下省略]"
            }
        }
        let names = attachments.map(\.name)
        input = ""
        attachments.removeAll()
        store.send(
            text: displayText,
            promptText: promptText,
            attachmentNames: names,
            systemPrompt: systemPrompt,
            temperature: temperature,
            maxTokens: maxTokens
        )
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
                        Text(Strings(language: UserDefaults.standard.string(forKey: "appLanguage") ?? "system")("generating"))
                    }
                } else {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(message.text)
                            .textSelection(.enabled)
                        if let names = message.attachmentNames {
                            ForEach(names, id: \.self) { name in
                                Label(name, systemImage: "paperclip")
                                    .font(.caption)
                                    .lineLimit(1)
                            }
                        }
                    }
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
                    Label(Strings(language: UserDefaults.standard.string(forKey: "appLanguage") ?? "system")("copy"), systemImage: "doc.on.doc")
                }
            }
            if message.role != "user" { Spacer(minLength: 42) }
        }
    }
}


struct HistoryView: View {
    @EnvironmentObject private var store: ChatStore
    @Environment(\.dismiss) private var dismiss
    @AppStorage("appLanguage") private var language = "system"
    private var s: Strings { Strings(language: language) }

    var body: some View {
        NavigationStack {
            List {
                ForEach(store.sessions) { session in
                    Button {
                        store.selectSession(session)
                        dismiss()
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(session.title)
                                    .lineLimit(1)
                                    .foregroundStyle(.primary)
                                Text(session.updatedAt.formatted(date: .abbreviated, time: .shortened))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            if session.id == store.currentSessionID {
                                Image(systemName: "checkmark")
                                    .foregroundStyle(Color.accentColor)
                            }
                        }
                    }
                    .swipeActions {
                        Button(s("delete"), role: .destructive) {
                            store.deleteSession(session)
                        }
                    }
                }
            }
            .navigationTitle(s("history"))
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        store.newChat()
                        dismiss()
                    } label: {
                        Label(s("newChat"), systemImage: "square.and.pencil")
                    }
                }
            }
        }
    }
}