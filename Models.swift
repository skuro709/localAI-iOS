import Foundation

struct ChatMessage: Identifiable, Codable, Equatable {
    var id = UUID()
    var role: String
    var text: String
}

struct LocalModel: Identifiable, Equatable {
    var url: URL
    var size: Int64
    var id: String { url.lastPathComponent }
    var name: String { url.lastPathComponent }
}

struct PresetModel: Identifiable {
    var name: String
    var fileName: String
    var size: Int64
    var note: String
    var url: URL
    var id: String { fileName }
}

enum Presets {
    static let models: [PresetModel] = [
        PresetModel(
            name: "Qwen2.5 1.5B Instruct Q4_K_M",
            fileName: "qwen2.5-1.5b-instruct-q4_k_m.gguf",
            size: 1_117_320_736,
            note: "おすすめ。日本語と速度のバランス型",
            url: URL(string: "https://huggingface.co/Qwen/Qwen2.5-1.5B-Instruct-GGUF/resolve/main/qwen2.5-1.5b-instruct-q4_k_m.gguf")!
        ),
        PresetModel(
            name: "Llama 3.2 1B Instruct Q4_K_M",
            fileName: "Llama-3.2-1B-Instruct-Q4_K_M.gguf",
            size: 807_694_464,
            note: "軽量。英語中心",
            url: URL(string: "https://huggingface.co/bartowski/Llama-3.2-1B-Instruct-GGUF/resolve/main/Llama-3.2-1B-Instruct-Q4_K_M.gguf")!
        ),
        PresetModel(
            name: "Qwen2.5 3B Instruct Q4_K_M",
            fileName: "qwen2.5-3b-instruct-q4_k_m.gguf",
            size: 2_104_932_768,
            note: "高品質。RAM 4GB機では落ちる場合あり",
            url: URL(string: "https://huggingface.co/Qwen/Qwen2.5-3B-Instruct-GGUF/resolve/main/qwen2.5-3b-instruct-q4_k_m.gguf")!
        )
    ]
}

func formatBytes(_ bytes: Int64) -> String {
    ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
}