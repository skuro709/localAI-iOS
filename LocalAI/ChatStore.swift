import Foundation

@MainActor
final class ChatStore: ObservableObject {
    @Published var messages: [ChatMessage] = []
    @Published var sessions: [ChatSession] = []
    @Published var currentSessionID: UUID?
    @Published var models: [LocalModel] = []
    @Published var loadedModelName: String?
    @Published var isLoadingModel = false
    @Published var isGenerating = false
    @Published var downloadingName: String?
    @Published var downloadProgress = 0.0
    @Published var errorMessage: String?

    private let engine = LlamaEngine()
    private let stopFlag = StopFlag()
    private var downloader: ModelDownloader?

    private var documentsURL: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }

    var modelsURL: URL {
        documentsURL.appendingPathComponent("Models", isDirectory: true)
    }

    private var chatURL: URL {
        documentsURL.appendingPathComponent("chat.json")
    }

    private var sessionsURL: URL {
        documentsURL.appendingPathComponent("sessions.json")
    }

    init() {
        try? FileManager.default.createDirectory(at: modelsURL, withIntermediateDirectories: true)
        refreshModels()
        loadChat()
    }

    func refreshModels() {
        let urls = (try? FileManager.default.contentsOfDirectory(
            at: modelsURL,
            includingPropertiesForKeys: [.fileSizeKey]
        )) ?? []
        models = urls
            .filter { $0.pathExtension.lowercased() == "gguf" }
            .map { url in
                let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
                return LocalModel(url: url, size: Int64(size))
            }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    func isDownloaded(_ preset: PresetModel) -> Bool {
        models.contains { $0.name == preset.fileName }
    }

    func download(_ preset: PresetModel) {
        download(url: preset.url, fileName: preset.fileName)
    }

    func download(url: URL, fileName: String) {
        guard downloadingName == nil else { return }
        downloadingName = fileName
        downloadProgress = 0
        let destination = modelsURL.appendingPathComponent(fileName)
        let downloader = ModelDownloader(destination: destination) { [weak self] progress in
            Task { @MainActor in self?.downloadProgress = progress }
        }
        self.downloader = downloader

        Task {
            do {
                try await downloader.download(from: url)
                refreshModels()
            } catch {
                if (error as NSError).code != NSURLErrorCancelled {
                    errorMessage = "ダウンロードに失敗しました: \(error.localizedDescription)"
                }
            }
            downloadingName = nil
            downloadProgress = 0
            self.downloader = nil
        }
    }

    func cancelDownload() {
        downloader?.cancel()
    }

    func importModel(from url: URL) {
        guard url.pathExtension.lowercased() == "gguf" else {
            errorMessage = "GGUFファイルを選んでください"
            return
        }
        let destination = modelsURL.appendingPathComponent(url.lastPathComponent)
        Task.detached(priority: .userInitiated) { [weak self] in
            let accessing = url.startAccessingSecurityScopedResource()
            defer { if accessing { url.stopAccessingSecurityScopedResource() } }
            do {
                if FileManager.default.fileExists(atPath: destination.path) {
                    try FileManager.default.removeItem(at: destination)
                }
                try FileManager.default.copyItem(at: url, to: destination)
                await self?.refreshModels()
            } catch {
                await MainActor.run {
                    self?.errorMessage = "取り込みに失敗しました: \(error.localizedDescription)"
                }
            }
        }
    }

    func load(_ model: LocalModel, contextSize: Int, useGPU: Bool) {
        guard !isGenerating, !isLoadingModel else { return }
        isLoadingModel = true
        Task {
            do {
                try await engine.load(path: model.url.path, contextSize: contextSize, useGPU: useGPU)
                loadedModelName = model.name
            } catch {
                loadedModelName = nil
                errorMessage = error.localizedDescription
            }
            isLoadingModel = false
        }
    }

    func unload() {
        guard !isGenerating else { return }
        Task {
            await engine.unload()
            loadedModelName = nil
        }
    }

    func delete(_ model: LocalModel) {
        Task {
            if loadedModelName == model.name {
                await engine.unload()
                loadedModelName = nil
            }
            try? FileManager.default.removeItem(at: model.url)
            refreshModels()
        }
    }

    func send(
        text: String,
        promptText: String? = nil,
        attachmentNames: [String] = [],
        systemPrompt: String,
        temperature: Double,
        maxTokens: Int
    ) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !isGenerating else { return }
        guard loadedModelName != nil else {
            errorMessage = "先に「モデル」タブでモデルを読み込んでください"
            return
        }

        messages.append(ChatMessage(
            role: "user",
            text: trimmed,
            promptText: promptText,
            attachmentNames: attachmentNames.isEmpty ? nil : attachmentNames
        ))
        let assistant = ChatMessage(role: "assistant", text: "")
        messages.append(assistant)
        saveChat()

        var history: [ChatMessage] = []
        let system = systemPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
        if !system.isEmpty {
            history.append(ChatMessage(role: "system", text: system))
        }
        history.append(contentsOf: messages.dropLast().map {
            ChatMessage(role: $0.role, text: $0.promptText ?? $0.text)
        })

        isGenerating = true
        stopFlag.reset()
        let assistantID = assistant.id
        let stopFlag = stopFlag

        Task {
            do {
                let result = try await engine.generate(
                    messages: history,
                    temperature: temperature,
                    maxTokens: maxTokens,
                    stopFlag: stopFlag
                ) { [weak self] token in
                    Task { @MainActor in
                        guard let self,
                              let index = self.messages.firstIndex(where: { $0.id == assistantID }) else { return }
                        self.messages[index].text += token
                    }
                }
                if let index = messages.firstIndex(where: { $0.id == assistantID }),
                   messages[index].text.isEmpty {
                    messages[index].text = result.isEmpty ? "（応答なし）" : result
                }
            } catch {
                if let index = messages.firstIndex(where: { $0.id == assistantID }),
                   messages[index].text.isEmpty {
                    messages[index].text = "（生成エラー）"
                }
                errorMessage = error.localizedDescription
            }
            isGenerating = false
            saveChat()
        }
    }

    func stop() {
        stopFlag.stop()
    }

    func clearChat() {
        guard !isGenerating else { return }
        if let id = currentSessionID {
            sessions.removeAll { $0.id == id }
        }
        currentSessionID = nil
        messages = []
        pruneEmptySessions()
        saveSessions()
    }

    func newChat() {
        guard !isGenerating else { return }
        saveChat()
        currentSessionID = nil
        messages = []
    }

    func selectSession(_ session: ChatSession) {
        guard !isGenerating, !session.messages.isEmpty else { return }
        saveChat()
        currentSessionID = session.id
        messages = sessions.first { $0.id == session.id }?.messages ?? session.messages
    }

    func deleteSession(_ session: ChatSession) {
        guard !isGenerating else { return }
        sessions.removeAll { $0.id == session.id }
        if currentSessionID == session.id {
            currentSessionID = nil
            messages = []
        }
        pruneEmptySessions()
        saveSessions()
    }

    private func pruneEmptySessions() {
        sessions.removeAll { $0.messages.isEmpty }
        if let id = currentSessionID, !sessions.contains(where: { $0.id == id }) {
            currentSessionID = nil
            if messages.isEmpty { messages = [] }
        }
    }

    enum CacheKind: String, CaseIterable, Identifiable {
        case chatHistory
        case appCache
        case temporary
        var id: String { rawValue }
    }

    private func size(of url: URL) -> Int64 {
        var total: Int64 = 0
        if let enumerator = FileManager.default.enumerator(at: url, includingPropertiesForKeys: [.fileSizeKey]) {
            for case let file as URL in enumerator {
                total += Int64((try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
            }
        } else {
            total += Int64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        }
        return total
    }

    func cacheSize(of kind: CacheKind) -> Int64 {
        switch kind {
        case .chatHistory: return sessions.isEmpty ? 0 : size(of: sessionsURL) + size(of: chatURL)
        case .appCache: return size(of: FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0])
        case .temporary: return size(of: FileManager.default.temporaryDirectory)
        }
    }

    var cacheSize: Int64 {
        CacheKind.allCases.reduce(0) { $0 + cacheSize(of: $1) }
    }

    func clearCache(_ kind: CacheKind) {
        guard !isGenerating else { return }
        if kind != .chatHistory, downloadingName != nil {
            errorMessage = "モデルをダウンロード中はこのキャッシュを削除できません"
            return
        }
        switch kind {
        case .chatHistory:
            sessions = []
            currentSessionID = nil
            messages = []
            try? FileManager.default.removeItem(at: chatURL)
            try? FileManager.default.removeItem(at: sessionsURL)
        case .appCache:
            clearContents(of: FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0])
        case .temporary:
            clearContents(of: FileManager.default.temporaryDirectory)
        }
    }

    func clearCache() {
        for kind in CacheKind.allCases { clearCache(kind) }
    }

    private func clearContents(of directory: URL) {
        for url in (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? [] {
            try? FileManager.default.removeItem(at: url)
        }
    }

    private func loadChat() {
        if let data = try? Data(contentsOf: sessionsURL),
           let decoded = try? JSONDecoder().decode([ChatSession].self, from: data) {
            sessions = decoded.filter { !$0.messages.isEmpty }.sorted { $0.updatedAt > $1.updatedAt }
            currentSessionID = sessions.first?.id
            messages = sessions.first?.messages ?? []
            saveSessions()
            try? FileManager.default.removeItem(at: chatURL)
            return
        }
        if let data = try? Data(contentsOf: chatURL),
           let decoded = try? JSONDecoder().decode([ChatMessage].self, from: data),
           !decoded.isEmpty {
            var initial = ChatSession(title: "新しいチャット", messages: decoded)
            if let first = decoded.first(where: { $0.role == "user" }) {
                initial.title = String(first.text.prefix(40))
            }
            sessions = [initial]
            currentSessionID = initial.id
            messages = decoded
        } else {
            sessions = []
            currentSessionID = nil
            messages = []
        }
        saveSessions()
        try? FileManager.default.removeItem(at: chatURL)
    }

    private func saveChat() {
        pruneEmptySessions()
        guard !messages.isEmpty else {
            saveSessions()
            return
        }
        if let id = currentSessionID,
           let index = sessions.firstIndex(where: { $0.id == id }) {
            sessions[index].messages = messages
            sessions[index].updatedAt = Date()
            if let first = messages.first(where: { $0.role == "user" }) {
                sessions[index].title = String(first.text.prefix(40))
            }
        } else {
            var session = ChatSession(title: "新しいチャット", messages: messages)
            if let first = messages.first(where: { $0.role == "user" }) {
                session.title = String(first.text.prefix(40))
            }
            sessions.insert(session, at: 0)
            currentSessionID = session.id
        }
        sessions.sort { $0.updatedAt > $1.updatedAt }
        saveSessions()
    }

    private func saveSessions() {
        sessions.removeAll { $0.messages.isEmpty }
        guard let data = try? JSONEncoder().encode(sessions) else { return }
        try? data.write(to: sessionsURL, options: .atomic)
    }
}

final class ModelDownloader: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private let destination: URL
    private let onProgress: @Sendable (Double) -> Void
    private var continuation: CheckedContinuation<Void, Error>?
    private var session: URLSession?
    private var task: URLSessionDownloadTask?
    private var downloadError: Error?

    init(destination: URL, onProgress: @escaping @Sendable (Double) -> Void) {
        self.destination = destination
        self.onProgress = onProgress
    }

    func download(from url: URL) async throws {
        try await withCheckedThrowingContinuation { continuation in
            self.continuation = continuation
            let configuration = URLSessionConfiguration.default
            configuration.timeoutIntervalForRequest = 60
            configuration.timeoutIntervalForResource = 3600
            session = URLSession(configuration: configuration, delegate: self, delegateQueue: nil)
            task = session?.downloadTask(with: url)
            task?.resume()
        }
    }

    func cancel() {
        task?.cancel()
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        guard totalBytesExpectedToWrite > 0 else { return }
        onProgress(Double(totalBytesWritten) / Double(totalBytesExpectedToWrite))
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didFinishDownloadingTo location: URL
    ) {
        if let response = downloadTask.response as? HTTPURLResponse,
           !(200..<300).contains(response.statusCode) {
            downloadError = NSError(
                domain: "LocalAI",
                code: response.statusCode,
                userInfo: [NSLocalizedDescriptionKey: "HTTP \(response.statusCode)"]
            )
            return
        }
        do {
            if FileManager.default.fileExists(atPath: destination.path) {
                try FileManager.default.removeItem(at: destination)
            }
            try FileManager.default.moveItem(at: location, to: destination)
        } catch {
            downloadError = error
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        session.finishTasksAndInvalidate()
        if let error {
            continuation?.resume(throwing: error)
        } else if let downloadError {
            continuation?.resume(throwing: downloadError)
        } else {
            continuation?.resume()
        }
        continuation = nil
    }
}