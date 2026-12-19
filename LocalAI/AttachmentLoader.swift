import AVFoundation
import Compression
import CryptoKit
import Foundation
import PDFKit
import Speech
import SQLite3
import UIKit
import UniformTypeIdentifiers
import Vision

struct ChatAttachment: Identifiable {
    var id = UUID()
    var name: String
    var text: String
    var truncated: Bool
}

enum AttachmentError: LocalizedError {
    case unsupported
    case empty
    case tooLarge

    var errorDescription: String? {
        switch self {
        case .unsupported: return "対応していないファイル形式です"
        case .empty: return "ファイルから読み取れる内容がありませんでした"
        case .tooLarge: return "ファイルが大きすぎます"
        }
    }
}

enum AttachmentLoader {
    private static var maxCharacters: Int {
        switch DeviceInfo.ramGB {
        case ..<5: return 8000
        case 5..<8: return 12000
        default: return 20000
        }
    }

    private static var maxFileSize: Int {
        switch DeviceInfo.ramGB {
        case ..<5: return 20_000_000
        case 5..<8: return 50_000_000
        default: return 100_000_000
        }
    }

    private static let textExtensions: Set<String> = [
        "txt", "md", "markdown", "json", "jsonl", "csv", "tsv", "log", "xml", "html", "htm", "css",
        "swift", "py", "js", "mjs", "ts", "tsx", "jsx", "java", "kt", "kts", "c", "h", "cpp", "hpp",
        "cs", "go", "rs", "rb", "php", "sh", "bash", "zsh", "sql", "yaml", "yml", "toml", "ini",
        "cfg", "conf", "env", "gradle", "properties", "srt", "vtt", "ass", "ssa", "svg", "plist"
    ]
    private static let zipExtensions: Set<String> = [
        "zip", "ipa", "apk", "jar", "war", "docx", "xlsx", "pptx", "odt", "ods", "odp", "epub"
    ]
    private static let audioExtensions: Set<String> = ["mp3", "m4a", "aac", "wav", "aiff", "caf", "flac", "ogg", "opus"]
    private static let videoExtensions: Set<String> = ["mp4", "mov", "m4v", "avi", "mkv", "webm"]

    static func load(url: URL) async throws -> ChatAttachment {
        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }

        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        guard size <= maxFileSize else { throw AttachmentError.tooLarge }

        let ext = url.pathExtension.lowercased()
        let text: String
        if audioExtensions.contains(ext) {
            text = try await audioText(url: url)
        } else if videoExtensions.contains(ext) {
            let frames = try await Task.detached(priority: .userInitiated) { videoFrameText(url: url) }.value
            let transcript = (try? await transcribe(url: url)) ?? ""
            text = [mediaMetadata(url: url), transcript.isEmpty ? "" : "音声文字起こし:\n\(transcript)", frames]
                .filter { !$0.isEmpty }.joined(separator: "\n\n")
        } else {
            text = try await Task.detached(priority: .userInitiated) {
                try loadSync(url: url)
            }.value
        }

        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw AttachmentError.empty }
        return ChatAttachment(
            name: url.lastPathComponent,
            text: String(trimmed.prefix(maxCharacters)),
            truncated: trimmed.count > maxCharacters
        )
    }

    private static func loadSync(url: URL) throws -> String {
        let ext = url.pathExtension.lowercased()
        if ext == "pdf" { return try pdfText(url: url) }
        if UTType(filenameExtension: ext)?.conforms(to: .image) == true { return try imageText(url: url) }
        if zipExtensions.contains(ext) { return try zipText(url: url, ext: ext) }
        if ext == "rtf" { return try rtfText(url: url) }
        if ["sqlite", "sqlite3", "db"].contains(ext) { return try sqliteText(url: url) }
        if ext == "plist" { return try plistText(data: Data(contentsOf: url)) }
        if textExtensions.contains(ext) { return try fileText(url: url) }

        let data = try Data(contentsOf: url)
        if data.starts(with: [0x50, 0x4B, 0x03, 0x04]) { return try zipText(url: url, ext: "zip") }
        if data.starts(with: Array("%PDF".utf8)) { return try pdfText(url: url) }
        if let text = decodeText(data), isMostlyText(text) { return text }
        return binaryText(url: url, data: data)
    }

    private static func decodeText(_ data: Data) -> String? {
        for encoding in [String.Encoding.utf8, .utf16, .shiftJIS] {
            if let text = String(data: data, encoding: encoding) { return text }
        }
        return nil
    }

    private static func isMostlyText(_ text: String) -> Bool {
        let sample = Array(text.prefix(4000))
        guard !sample.isEmpty else { return false }
        let controls = sample.filter { $0.unicodeScalars.first.map { $0.value < 32 && ![9, 10, 13].contains($0.value) } ?? false }
        return Double(controls.count) / Double(sample.count) < 0.02
    }

    private static func fileText(url: URL) throws -> String {
        let data = try Data(contentsOf: url)
        guard let text = decodeText(data) else { return binaryText(url: url, data: data) }
        return text
    }

    private static func pdfText(url: URL) throws -> String {
        guard let document = PDFDocument(url: url) else { throw AttachmentError.unsupported }
        var pages: [String] = []
        for index in 0..<min(document.pageCount, 100) {
            if let text = document.page(at: index)?.string { pages.append(text) }
        }
        if pages.joined().trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return "PDF（\(document.pageCount)ページ）からテキストを抽出できませんでした。画像PDFの可能性があります。"
        }
        return pages.joined(separator: "\n\n")
    }

    private static func imageText(url: URL) throws -> String {
        guard let image = UIImage(contentsOfFile: url.path), let cgImage = image.cgImage else {
            let data = try Data(contentsOf: url)
            return binaryText(url: url, data: data)
        }
        let ocr = ocrText(cgImage: cgImage)
        let info = "画像: \(cgImage.width)x\(cgImage.height)"
        return ocr.isEmpty ? "\(info)\nOCRで読み取れる文字はありませんでした。" : "\(info)\nOCR:\n\(ocr)"
    }

    private static func ocrText(cgImage: CGImage) -> String {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = ["ja-JP", "en-US"]
        request.usesLanguageCorrection = true
        try? VNImageRequestHandler(cgImage: cgImage, options: [:]).perform([request])
        return (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n")
    }

    private static func rtfText(url: URL) throws -> String {
        let data = try Data(contentsOf: url)
        let attributed = try NSAttributedString(
            data: data,
            options: [.documentType: NSAttributedString.DocumentType.rtf],
            documentAttributes: nil
        )
        return attributed.string
    }

    private static func plistText(data: Data) throws -> String {
        let object = try PropertyListSerialization.propertyList(from: data, options: [], format: nil)
        if JSONSerialization.isValidJSONObject(object),
           let json = try? JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys]),
           let text = String(data: json, encoding: .utf8) {
            return text
        }
        return String(describing: object)
    }
}

private struct ZipEntry {
    var name: String
    var method: UInt16
    var encrypted: Bool
    var compressedSize: Int
    var uncompressedSize: Int
    var localOffset: Int
}

extension AttachmentLoader {
    private static func u16(_ data: Data, _ offset: Int) -> Int {
        Int(data[offset]) | Int(data[offset + 1]) << 8
    }

    private static func u32(_ data: Data, _ offset: Int) -> Int {
        Int(data[offset]) | Int(data[offset + 1]) << 8 | Int(data[offset + 2]) << 16 | Int(data[offset + 3]) << 24
    }

    private static func zipEntries(data: Data) throws -> [ZipEntry] {
        guard data.count > 22 else { throw AttachmentError.unsupported }
        var eocd: Int?
        let start = max(0, data.count - 65_557)
        for index in stride(from: data.count - 22, through: start, by: -1) {
            if data[index] == 0x50, data[index + 1] == 0x4B, data[index + 2] == 0x05, data[index + 3] == 0x06 {
                eocd = index
                break
            }
        }
        guard let eocd else { throw AttachmentError.unsupported }
        let count = u16(data, eocd + 10)
        var offset = u32(data, eocd + 16)
        var entries: [ZipEntry] = []
        for _ in 0..<count {
            guard offset + 46 <= data.count, u32(data, offset) == 0x02014B50 else { break }
            let nameLength = u16(data, offset + 28)
            let extraLength = u16(data, offset + 30)
            let commentLength = u16(data, offset + 32)
            let nameData = data.subdata(in: (offset + 46)..<min(data.count, offset + 46 + nameLength))
            entries.append(ZipEntry(
                name: String(data: nameData, encoding: .utf8) ?? String(data: nameData, encoding: .shiftJIS) ?? "?",
                method: UInt16(u16(data, offset + 10)),
                encrypted: u16(data, offset + 8) & 1 == 1,
                compressedSize: u32(data, offset + 20),
                uncompressedSize: u32(data, offset + 24),
                localOffset: u32(data, offset + 42)
            ))
            offset += 46 + nameLength + extraLength + commentLength
        }
        return entries
    }

    private static func extract(_ entry: ZipEntry, from data: Data) -> Data? {
        guard !entry.encrypted, entry.uncompressedSize <= 20_000_000 else { return nil }
        if entry.uncompressedSize == 0 { return Data() }
        let offset = entry.localOffset
        guard offset + 30 <= data.count, u32(data, offset) == 0x04034B50 else { return nil }
        let start = offset + 30 + u16(data, offset + 26) + u16(data, offset + 28)
        let end = min(data.count, start + entry.compressedSize)
        guard start < end else { return entry.uncompressedSize == 0 ? Data() : nil }
        let compressed = data.subdata(in: start..<end)
        if entry.method == 0 { return compressed }
        guard entry.method == 8 else { return nil }
        var output = Data(count: entry.uncompressedSize)
        let written = output.withUnsafeMutableBytes { dst in
            compressed.withUnsafeBytes { src in
                compression_decode_buffer(
                    dst.bindMemory(to: UInt8.self).baseAddress!, entry.uncompressedSize,
                    src.bindMemory(to: UInt8.self).baseAddress!, compressed.count,
                    nil, COMPRESSION_ZLIB
                )
            }
        }
        guard written == entry.uncompressedSize else { return nil }
        return output
    }

    private static func xmlText(_ data: Data) -> String {
        guard var text = decodeText(data) else { return "" }
        for tag in ["</w:p>", "</a:p>", "</p>", "</div>", "</tr>", "<br/>", "<br />"] {
            text = text.replacingOccurrences(of: tag, with: "\n")
        }
        text = text.replacingOccurrences(of: "</w:tc>|</td>", with: "\t", options: .regularExpression)
        text = text.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        let entities = ["&amp;": "&", "&lt;": "<", "&gt;": ">", "&quot;": "\"", "&apos;": "'", "&nbsp;": " "]
        for (entity, value) in entities { text = text.replacingOccurrences(of: entity, with: value) }
        return text.replacingOccurrences(of: "\n{3,}", with: "\n\n", options: .regularExpression)
    }

    private static func zipText(url: URL, ext: String) throws -> String {
        let data = try Data(contentsOf: url)
        let entries = try zipEntries(data: data)
        let files = entries.filter { !$0.name.hasSuffix("/") }
        var sections: [String] = []
        let listing = files.prefix(300).map { "\($0.name) (\($0.uncompressedSize) bytes)" }.joined(separator: "\n")
        sections.append("アーカイブ内容（\(files.count)ファイル）:\n\(listing)")

        func entryText(_ entry: ZipEntry) -> String? {
            guard let extracted = extract(entry, from: data) else { return nil }
            let name = entry.name.lowercased()
            if name.hasSuffix(".plist"), let text = try? plistText(data: extracted) { return text }
            if [".xml", ".html", ".htm", ".xhtml"].contains(where: name.hasSuffix) { return xmlText(extracted) }
            if let text = decodeText(extracted), isMostlyText(text) { return text }
            return nil
        }

        let preferred: [ZipEntry]
        switch ext {
        case "docx": preferred = files.filter { $0.name == "word/document.xml" }
        case "xlsx": preferred = files.filter { $0.name == "xl/sharedStrings.xml" || $0.name.hasPrefix("xl/worksheets/") }
        case "pptx": preferred = files.filter { $0.name.hasPrefix("ppt/slides/slide") }.sorted { $0.name < $1.name }
        case "epub": preferred = files.filter { [".xhtml", ".html", ".htm"].contains(where: $0.name.lowercased().hasSuffix) }.sorted { $0.name < $1.name }
        case "ipa": preferred = files.filter {
            $0.name.hasSuffix(".app/Info.plist") || $0.name.hasSuffix("embedded.mobileprovision")
        }
        default: preferred = files.filter { entry in
            let name = entry.name.lowercased()
            let entryExt = (name as NSString).pathExtension
            return textExtensions.contains(entryExt) || name.hasSuffix(".plist")
        }
        }

        var total = 0
        for entry in preferred.prefix(100) {
            guard total < maxCharacters * 2 else { break }
            if entry.name.hasSuffix("embedded.mobileprovision"),
               let extracted = extract(entry, from: data) {
                let text = binaryText(url: URL(fileURLWithPath: entry.name), data: extracted)
                sections.append("--- \(entry.name) ---\n\(text)")
                total += text.count
            } else if let text = entryText(entry), !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                sections.append("--- \(entry.name) ---\n\(text)")
                total += text.count
            }
        }

        if ext == "ipa" {
            let binaries = files.filter {
                $0.name.contains(".app/") && ($0.name.hasSuffix(".dylib") || $0.name.contains(".framework/"))
            }
            if !binaries.isEmpty {
                sections.append("同梱バイナリ:\n" + binaries.prefix(100).map(\.name).joined(separator: "\n"))
            }
        }
        return sections.joined(separator: "\n\n")
    }

    private static func binaryText(url: URL, data: Data) -> String {
        let hash = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        var sections = [
            "バイナリファイル: \(url.lastPathComponent)",
            "種類: \(binaryKind(data))",
            "サイズ: \(data.count) bytes",
            "SHA-256: \(hash)"
        ]
        let strings = extractStrings(data)
        let keywords = ["http", "https", "keychain", "token", "password", "backup", "upload", "download",
                        "api", "auth", "session", "uuid", "device", "file", "data", "user", "login"]
        let interesting = strings.filter { value in
            let lower = value.lowercased()
            return keywords.contains(where: lower.contains)
        }
        if !interesting.isEmpty {
            sections.append("注目文字列:\n" + Array(Set(interesting)).sorted().prefix(300).joined(separator: "\n"))
        }
        sections.append("文字列（先頭）:\n" + strings.prefix(500).joined(separator: "\n"))
        return sections.joined(separator: "\n\n")
    }

    private static func binaryKind(_ data: Data) -> String {
        let head = [UInt8](data.prefix(4))
        if [[0xCF, 0xFA, 0xED, 0xFE], [0xFE, 0xED, 0xFA, 0xCF],
            [0xCA, 0xFE, 0xBA, 0xBE], [0xBE, 0xBA, 0xFE, 0xCA]].contains(head) {
            return "Mach-O（dylib・実行ファイルなど）"
        }
        if head == [0x7F, 0x45, 0x4C, 0x46] { return "ELF" }
        if head.starts(with: [0x4D, 0x5A]) { return "PE（Windows実行ファイル・DLLなど）" }
        if head.starts(with: [0x1F, 0x8B]) { return "gzip" }
        if head == [0x37, 0x7A, 0xBC, 0xAF] { return "7z" }
        if head == [0x52, 0x61, 0x72, 0x21] { return "RAR" }
        if data.starts(with: Array("SQLite format 3".utf8)) { return "SQLite" }
        return "不明なバイナリ"
    }

    private static func extractStrings(_ data: Data) -> [String] {
        var result: [String] = []
        var current: [UInt8] = []
        for byte in data {
            if (32...126).contains(byte) {
                current.append(byte)
            } else {
                if current.count >= 4 { result.append(String(bytes: current, encoding: .ascii) ?? "") }
                current.removeAll(keepingCapacity: true)
                if result.count >= 20_000 { break }
            }
        }
        if current.count >= 4 { result.append(String(bytes: current, encoding: .ascii) ?? "") }

        var utf16: [UInt16] = []
        let bytes = [UInt8](data.prefix(5_000_000))
        var index = 0
        while index + 1 < bytes.count, result.count < 25_000 {
            let value = UInt16(bytes[index]) | UInt16(bytes[index + 1]) << 8
            if (0x3040...0x30FF).contains(value) || (0x4E00...0x9FFF).contains(value) || (32...126).contains(value) {
                utf16.append(value)
            } else {
                if utf16.count >= 4 { result.append(String(utf16CodeUnits: utf16, count: utf16.count)) }
                utf16.removeAll(keepingCapacity: true)
            }
            index += 2
        }
        return result.filter { !$0.isEmpty }
    }

    private static func sqliteText(url: URL) throws -> String {
        var db: OpaquePointer?
        guard sqlite3_open_v2(url.path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else {
            throw AttachmentError.unsupported
        }
        defer { sqlite3_close(db) }

        func query(_ sql: String) -> [[String]] {
            var statement: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else { return [] }
            defer { sqlite3_finalize(statement) }
            var rows: [[String]] = []
            while sqlite3_step(statement) == SQLITE_ROW, rows.count < 100 {
                var row: [String] = []
                for column in 0..<sqlite3_column_count(statement) {
                    if let text = sqlite3_column_text(statement, column) {
                        row.append(String(cString: text))
                    } else {
                        row.append("NULL")
                    }
                }
                rows.append(row)
            }
            return rows
        }

        let tables = query("SELECT name, sql FROM sqlite_master WHERE type IN ('table','view') ORDER BY name")
        var sections = ["SQLiteデータベース（\(tables.count)テーブル）"]
        for table in tables.prefix(50) {
            guard let name = table.first else { continue }
            let quoted = "\"" + name.replacingOccurrences(of: "\"", with: "\"\"") + "\""
            sections.append("テーブル: \(name)\n\(table.count > 1 ? table[1] : "")")
            let rows = query("SELECT * FROM \(quoted) LIMIT 5")
            if !rows.isEmpty {
                sections.append(rows.map { $0.joined(separator: " | ") }.joined(separator: "\n"))
            }
        }
        return sections.joined(separator: "\n\n")
    }
}

extension AttachmentLoader {
    private static func mediaMetadata(url: URL) -> String {
        let asset = AVURLAsset(url: url)
        let seconds = asset.duration.seconds
        var lines = ["メディアファイル: \(url.lastPathComponent)"]
        if seconds.isFinite, seconds > 0 { lines.append("長さ: \(Int(seconds))秒") }
        for item in asset.commonMetadata {
            if let key = item.commonKey?.rawValue, let value = item.stringValue {
                lines.append("\(key): \(value)")
            }
        }
        return lines.joined(separator: "\n")
    }

    private static func audioText(url: URL) async throws -> String {
        let transcript = (try? await transcribe(url: url)) ?? ""
        if transcript.isEmpty {
            return mediaMetadata(url: url) + "\n端末内音声認識で文字起こしできませんでした。"
        }
        return mediaMetadata(url: url) + "\n\n文字起こし:\n" + transcript
    }

    private static func transcribe(url: URL) async throws -> String {
        let status = await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { continuation.resume(returning: $0) }
        }
        guard status == .authorized,
              let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "ja-JP")),
              recognizer.isAvailable, recognizer.supportsOnDeviceRecognition else {
            throw AttachmentError.unsupported
        }
        let request = SFSpeechURLRecognitionRequest(url: url)
        request.requiresOnDeviceRecognition = true
        request.shouldReportPartialResults = false

        return try await withCheckedThrowingContinuation { continuation in
            var resumed = false
            var task: SFSpeechRecognitionTask?
            task = recognizer.recognitionTask(with: request) { result, error in
                guard !resumed else { return }
                if let result, result.isFinal {
                    resumed = true
                    continuation.resume(returning: result.bestTranscription.formattedString)
                } else if let error {
                    resumed = true
                    continuation.resume(throwing: error)
                }
                _ = task
            }
        }
    }

    private static func videoFrameText(url: URL) -> String {
        let asset = AVURLAsset(url: url)
        let duration = asset.duration.seconds
        guard duration.isFinite, duration > 0 else { return "" }
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 1280, height: 1280)
        var sections: [String] = []
        for ratio in [0.0, 0.25, 0.5, 0.75] {
            let time = CMTime(seconds: duration * ratio, preferredTimescale: 600)
            guard let image = try? generator.copyCGImage(at: time, actualTime: nil) else { continue }
            let ocr = ocrText(cgImage: image)
            if !ocr.isEmpty { sections.append("\(Int(duration * ratio))秒付近の文字:\n\(ocr)") }
        }
        return sections.isEmpty ? "" : "映像フレームOCR:\n" + sections.joined(separator: "\n\n")
    }
}