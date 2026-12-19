import Foundation

struct Strings {
    var language: String

    var resolved: String {
        if language == "system" {
            return Locale.preferredLanguages.first?.hasPrefix("ja") == true ? "ja" : "en"
        }
        return language
    }

    func callAsFunction(_ key: String) -> String {
        Self.table[key]?[resolved] ?? Self.table[key]?["ja"] ?? key
    }

    private static let table: [String: [String: String]] = [
        "chat": ["ja": "チャット", "en": "Chat"],
        "models": ["ja": "モデル", "en": "Models"],
        "settings": ["ja": "設定", "en": "Settings"],
        "error": ["ja": "エラー", "en": "Error"],
        "message": ["ja": "メッセージ", "en": "Message"],
        "history": ["ja": "チャット履歴", "en": "Chat History"],
        "newChat": ["ja": "新しいチャット", "en": "New Chat"],
        "delete": ["ja": "削除", "en": "Delete"],
        "copy": ["ja": "コピー", "en": "Copy"],
        "generating": ["ja": "生成中…", "en": "Generating…"],
        "modelNotLoaded": ["ja": "モデル未読込", "en": "No model loaded"],
        "modelLoading": ["ja": "モデル読込中…", "en": "Loading model…"],
        "emptyChat": ["ja": "「モデル」タブでモデルを取得して読み込むと、オフラインで会話できます。",
                      "en": "Download and load a model in the Models tab to chat offline."],
        "appearance": ["ja": "外観", "en": "Appearance"],
        "system": ["ja": "システムに従う", "en": "System"],
        "light": ["ja": "ライト", "en": "Light"],
        "dark": ["ja": "ダーク", "en": "Dark"],
        "language": ["ja": "言語", "en": "Language"],
        "appIcon": ["ja": "アプリアイコン", "en": "App Icon"],
        "defaultIcon": ["ja": "標準", "en": "Default"],
        "cache": ["ja": "キャッシュ", "en": "Cache"],
        "clearCache": ["ja": "キャッシュを削除", "en": "Clear Cache"],
        "clearAllCache": ["ja": "全てのキャッシュを削除", "en": "Clear All Cache"],
        "chatHistoryCache": ["ja": "チャット履歴", "en": "Chat History"],
        "appCache": ["ja": "アプリキャッシュ", "en": "App Cache"],
        "temporaryCache": ["ja": "一時ファイル", "en": "Temporary Files"],
        "total": ["ja": "合計", "en": "Total"],
        "cacheNote": ["ja": "種別ごとに個別削除も、全てまとめての削除もできます。モデルと設定は残ります。",
                      "en": "Delete each category separately or all at once. Models and settings are kept."],
        "repository": ["ja": "配布リポジトリ", "en": "Repository"],
        "openRepository": ["ja": "GitHubリポジトリを開く", "en": "Open GitHub Repository"],
        "repositoryURL": ["ja": "リポジトリURL", "en": "Repository URL"],
        "license": ["ja": "ライセンス", "en": "License"],
        "systemPrompt": ["ja": "システムプロンプト", "en": "System Prompt"],
        "generation": ["ja": "生成", "en": "Generation"],
        "maxTokens": ["ja": "最大トークン", "en": "Max Tokens"],
        "modelLoadingSection": ["ja": "モデル読込", "en": "Model Loading"],
        "context": ["ja": "コンテキスト", "en": "Context"],
        "auto": ["ja": "自動", "en": "Auto"],
        "useGPU": ["ja": "Metal GPUを使う", "en": "Use Metal GPU"],
        "thisDevice": ["ja": "この端末", "en": "This Device"],
        "recommendedModel": ["ja": "おすすめモデル", "en": "Recommended Model"],
        "recommendedContext": ["ja": "おすすめコンテキスト", "en": "Recommended Context"],
        "recommendedModels": ["ja": "おすすめモデル", "en": "Recommended Models"],
        "recommended": ["ja": "おすすめ", "en": "Recommended"],
        "lowRAM": ["ja": "RAM不足の可能性", "en": "May exceed RAM"],
        "download": ["ja": "ダウンロード", "en": "Download"],
        "downloaded": ["ja": "取得済み", "en": "Downloaded"],
        "cancel": ["ja": "取消", "en": "Cancel"],
        "localModels": ["ja": "端末内のモデル", "en": "Models on Device"],
        "noModels": ["ja": "まだモデルがありません", "en": "No models yet"],
        "load": ["ja": "読込", "en": "Load"],
        "unload": ["ja": "解放", "en": "Unload"],
        "customGGUF": ["ja": "任意のGGUF", "en": "Custom GGUF"],
        "downloadFromURL": ["ja": "URLからダウンロード", "en": "Download from URL"],
        "importFile": ["ja": "ファイルから取り込む", "en": "Import from File"]
    ]
}

enum AppInfo {
    static let licenseText = """
    LocalAI License

    Copyright (c) 2026 LocalAI contributors
    All rights reserved.

    You may download, build, install, and use the Software for personal use.
    You may also modify the source code for personal use.

    Redistribution of the Software, in whole or in part, is prohibited without
    prior permission from the copyright holder. This includes distributing,
    republishing, mirroring, or otherwise providing the source code, IPA files,
    or modified versions to any third party, whether for commercial or
    non-commercial purposes and whether free of charge or for a fee.

    THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
    IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
    FITNESS FOR A PARTICULAR PURPOSE, AND NONINFRINGEMENT. IN NO EVENT SHALL THE
    COPYRIGHT HOLDER BE LIABLE FOR ANY CLAIM, DAMAGES, OR OTHER LIABILITY
    ARISING FROM, OUT OF, OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER
    DEALINGS IN THE SOFTWARE.

    llama.cpp and each AI model are subject to their own licenses.
    """
}