import Foundation

struct ChatSession: Identifiable, Codable {
    var id = UUID()
    var title: String
    var createdAt = Date()
    var updatedAt = Date()
    var messages: [ChatMessage] = []
}

struct ChatMessage: Identifiable, Codable, Equatable {
    var id = UUID()
    var role: String
    var text: String
    var promptText: String?
    var attachmentNames: [String]?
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
    var minRAMGB: Int
    var note: String
    var url: URL
    var id: String { fileName }
}

enum DeviceInfo {
    static var ramGB: Int {
        Int((Double(ProcessInfo.processInfo.physicalMemory) / 1_000_000_000).rounded())
    }

    static var recommendedContext: Int {
        switch ramGB {
        case ..<5: return 2048
        case 5..<8: return 4096
        default: return 8192
        }
    }

    static var recommendedPreset: PresetModel {
        let eligible = Presets.models.filter { ramGB >= $0.minRAMGB }
        let maxRAM = eligible.map(\.minRAMGB).max() ?? 0
        return eligible.first { $0.minRAMGB == maxRAM } ?? Presets.models[0]
    }
}

enum Presets {
    static let models: [PresetModel] = [
        PresetModel(
            name: "Qwen2.5 1.5B Instruct Q4_K_M",
            fileName: "qwen2.5-1.5b-instruct-q4_k_m.gguf",
            size: 1_117_320_736,
            minRAMGB: 4,
            note: "RAM 4GB向け。日本語と速度のバランス型",
            url: URL(string: "https://huggingface.co/Qwen/Qwen2.5-1.5B-Instruct-GGUF/resolve/main/qwen2.5-1.5b-instruct-q4_k_m.gguf")!
        ),
        PresetModel(
            name: "Llama 3.2 1B Instruct Q4_K_M",
            fileName: "Llama-3.2-1B-Instruct-Q4_K_M.gguf",
            size: 807_694_464,
            minRAMGB: 4,
            note: "軽量。英語中心",
            url: URL(string: "https://huggingface.co/bartowski/Llama-3.2-1B-Instruct-GGUF/resolve/main/Llama-3.2-1B-Instruct-Q4_K_M.gguf")!
        ),
        PresetModel(
            name: "Qwen2.5 3B Instruct Q4_K_M",
            fileName: "qwen2.5-3b-instruct-q4_k_m.gguf",
            size: 2_104_932_768,
            minRAMGB: 6,
            note: "RAM 6GB向け。高品質",
            url: URL(string: "https://huggingface.co/Qwen/Qwen2.5-3B-Instruct-GGUF/resolve/main/qwen2.5-3b-instruct-q4_k_m.gguf")!
        ),
        PresetModel(
            name: "Qwen2.5 7B Instruct Q4_K_M",
            fileName: "Qwen2.5-7B-Instruct-Q4_K_M.gguf",
            size: 4_683_074_240,
            minRAMGB: 8,
            note: "RAM 8GB向け。高性能",
            url: URL(string: "https://huggingface.co/bartowski/Qwen2.5-7B-Instruct-GGUF/resolve/main/Qwen2.5-7B-Instruct-Q4_K_M.gguf")!
        )
    ]
}

func formatBytes(_ bytes: Int64) -> String {
    if bytes == 0 { return "0 KB" }
    return ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
}