import Foundation
import llama

enum LlamaError: LocalizedError {
    case modelNotLoaded
    case loadFailed
    case contextFailed
    case promptTooLong
    case decodeFailed

    var errorDescription: String? {
        switch self {
        case .modelNotLoaded: return "モデルが読み込まれていません"
        case .loadFailed: return "モデルを読み込めませんでした。ファイル形式と空きメモリを確認してください"
        case .contextFailed: return "推論コンテキストを作成できませんでした"
        case .promptTooLong: return "会話が長すぎます。履歴を消去してください"
        case .decodeFailed: return "生成中にエラーが発生しました"
        }
    }
}

final class StopFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false

    func reset() {
        lock.lock()
        value = false
        lock.unlock()
    }

    func stop() {
        lock.lock()
        value = true
        lock.unlock()
    }

    var isStopped: Bool {
        lock.lock()
        defer { lock.unlock() }
        return value
    }
}

actor LlamaEngine {
    private var model: OpaquePointer?
    private var context: OpaquePointer?
    private var vocab: OpaquePointer?
    private var batch: OpaquePointer?
    private var backendReady = false

    func load(path: String, contextSize: Int, useGPU: Bool) throws {
        unload()
        if !backendReady {
            llama_backend_init()
            backendReady = true
        }

        var modelParams = llama_model_default_params()
        modelParams.n_gpu_layers = useGPU ? 99 : 0
        guard let loadedModel = llama_model_load_from_file(path, modelParams) else {
            throw LlamaError.loadFailed
        }

        var contextParams = llama_context_default_params()
        contextParams.n_ctx = UInt32(contextSize)
        contextParams.n_batch = 512
        contextParams.n_ubatch = 512
        let threads = Int32(max(2, min(4, ProcessInfo.processInfo.processorCount - 2)))
        contextParams.n_threads = threads
        contextParams.n_threads_batch = threads

        guard let loadedContext = llama_init_from_model(loadedModel, contextParams) else {
            llama_model_free(loadedModel)
            throw LlamaError.contextFailed
        }

        model = loadedModel
        context = loadedContext
        vocab = llama_model_get_vocab(loadedModel)
        batch = llama_batch_ext_init(loadedContext)
    }

    func unload() {
        if let batch { llama_batch_ext_free(batch) }
        if let context { llama_free(context) }
        if let model { llama_model_free(model) }
        batch = nil
        context = nil
        model = nil
        vocab = nil
    }

    func generate(
        messages: [ChatMessage],
        temperature: Double,
        maxTokens: Int,
        stopFlag: StopFlag,
        onToken: @escaping @Sendable (String) -> Void
    ) throws -> String {
        guard let model, let context, let vocab, let batch else {
            throw LlamaError.modelNotLoaded
        }

        var history = messages
        var prompt = try makePrompt(model: model, messages: history)
        var tokens = tokenize(vocab: vocab, text: prompt)
        let limit = Int(llama_n_ctx(context)) - maxTokens - 16
        guard limit > 64 else { throw LlamaError.promptTooLong }

        while tokens.count > limit {
            if history.count > 2, let index = history.firstIndex(where: { $0.role != "system" }) {
                history.remove(at: index)
                if index < history.count, history[index].role == "assistant" {
                    history.remove(at: index)
                }
            } else if let index = history.indices
                .filter({ history[$0].role != "system" })
                .max(by: { history[$0].text.count < history[$1].text.count }),
                history[index].text.count > 200 {
                let ratio = Double(limit) / Double(tokens.count)
                let keep = max(200, Int(Double(history[index].text.count) * ratio * 0.9))
                guard keep < history[index].text.count else { throw LlamaError.promptTooLong }
                history[index].text = String(history[index].text.prefix(keep)) + "\n[コンテキスト上限のため以下省略]"
            } else {
                throw LlamaError.promptTooLong
            }
            prompt = try makePrompt(model: model, messages: history)
            tokens = tokenize(vocab: vocab, text: prompt)
        }
        guard !tokens.isEmpty else { throw LlamaError.promptTooLong }

        llama_memory_clear(llama_get_memory(context), true)
        try decodePrompt(context: context, batch: batch, tokens: tokens)

        let sampler = makeSampler(vocab: vocab, temperature: temperature)
        defer { llama_sampler_free(sampler) }

        var position = Int32(tokens.count)
        var pending = Data()
        var result = ""

        for _ in 0..<maxTokens {
            if stopFlag.isStopped { break }
            let token = llama_sampler_sample(sampler, context, -1)
            if llama_vocab_is_eog(vocab, token) { break }

            pending.append(piece(vocab: vocab, token: token))
            if let text = String(bytes: pending, encoding: .utf8) {
                pending.removeAll()
                result += text
                onToken(text)
            }

            if position >= Int32(llama_n_ctx(context)) { break }
            llama_batch_ext_clear(batch)
            try add(batch: batch, token: token, position: position, logits: true)
            guard llama_process(context, LLAMA_PROCESS_TYPE_DECODE, batch) == 0 else {
                throw LlamaError.decodeFailed
            }
            position += 1
        }

        if !pending.isEmpty {
            let text = String(decoding: pending, as: UTF8.self)
            result += text
            onToken(text)
        }
        return result
    }

    private func makeSampler(vocab: OpaquePointer, temperature: Double) -> UnsafeMutablePointer<llama_sampler> {
        let sampler = llama_sampler_chain_init(llama_sampler_chain_default_params())!
        if temperature <= 0.01 {
            llama_sampler_chain_add(sampler, llama_sampler_init_greedy())
        } else {
            llama_sampler_chain_add(sampler, llama_sampler_init_penalties(llama_vocab_n_tokens(vocab), 64, 1.1, 0, 0))
            llama_sampler_chain_add(sampler, llama_sampler_init_top_k(40))
            llama_sampler_chain_add(sampler, llama_sampler_init_top_p(0.95, 1))
            llama_sampler_chain_add(sampler, llama_sampler_init_temp(Float(temperature)))
            llama_sampler_chain_add(sampler, llama_sampler_init_dist(UInt32.random(in: 0...UInt32.max)))
        }
        return sampler
    }

    private func makePrompt(model: OpaquePointer, messages: [ChatMessage]) throws -> String {
        let template = llama_model_chat_template(model, nil)
        var roles: [UnsafeMutablePointer<CChar>] = []
        var contents: [UnsafeMutablePointer<CChar>] = []
        defer {
            roles.forEach { free($0) }
            contents.forEach { free($0) }
        }

        var chat: [llama_chat_message] = []
        for message in messages {
            let role = strdup(message.role)!
            let content = strdup(message.text)!
            roles.append(role)
            contents.append(content)
            chat.append(llama_chat_message(role: role, content: content))
        }

        let estimated = messages.reduce(1024) { $0 + $1.text.utf8.count * 2 + 128 }
        var buffer = [CChar](repeating: 0, count: estimated)
        var length = llama_chat_apply_template(template, chat, chat.count, true, &buffer, Int32(buffer.count))
        if length > buffer.count {
            buffer = [CChar](repeating: 0, count: Int(length) + 1)
            length = llama_chat_apply_template(template, chat, chat.count, true, &buffer, Int32(buffer.count))
        }
        if length > 0 {
            return String(bytes: buffer.prefix(Int(length)).map { UInt8(bitPattern: $0) }, encoding: .utf8) ?? ""
        }

        return messages.map { "<|im_start|>\($0.role)\n\($0.text)<|im_end|>" }.joined(separator: "\n")
            + "\n<|im_start|>assistant\n"
    }

    private func tokenize(vocab: OpaquePointer, text: String) -> [llama_token] {
        let capacity = text.utf8.count + 16
        var tokens = [llama_token](repeating: 0, count: capacity)
        let count = llama_tokenize(vocab, text, Int32(text.utf8.count), &tokens, Int32(capacity), true, true)
        guard count > 0 else { return [] }
        return Array(tokens.prefix(Int(count)))
    }

    private func decodePrompt(context: OpaquePointer, batch: OpaquePointer, tokens: [llama_token]) throws {
        var start = 0
        while start < tokens.count {
            let end = min(start + 512, tokens.count)
            llama_batch_ext_clear(batch)
            for index in start..<end {
                try add(batch: batch, token: tokens[index], position: Int32(index), logits: index == tokens.count - 1)
            }
            guard llama_process(context, LLAMA_PROCESS_TYPE_DECODE, batch) == 0 else {
                throw LlamaError.decodeFailed
            }
            start = end
        }
    }

    private func add(batch: OpaquePointer, token: llama_token, position: Int32, logits: Bool) throws {
        let index = llama_batch_ext_add_token(batch, 0, token)
        guard index >= 0 else { throw LlamaError.decodeFailed }
        var pos = position
        _ = llama_batch_ext_set_pos(batch, index, &pos)
        _ = llama_batch_ext_set_output_logits(batch, index, logits)
    }

    private func piece(vocab: OpaquePointer, token: llama_token) -> Data {
        var buffer = [CChar](repeating: 0, count: 256)
        let count = llama_token_to_piece(vocab, token, &buffer, Int32(buffer.count), 0, false)
        guard count > 0 else { return Data() }
        return Data(buffer.prefix(Int(count)).map { UInt8(bitPattern: $0) })
    }
}