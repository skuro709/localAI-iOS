import SwiftUI

struct GlossaryItem: Identifiable {
    var id: String { term }
    var term: String
    var body: String
}

enum Glossary {
    static func items(language: String) -> [GlossaryItem] {
        if Strings(language: language).resolved == "en" {
            return [
                .init(term: "Model", body: "The AI's brain file. Larger models are usually smarter but need more memory and storage."),
                .init(term: "GGUF", body: "A file format for running AI models on your own device. This app loads GGUF files."),
                .init(term: "1B / 3B / 7B", body: "The model's size. B means billions of parameters. Bigger is not always better on a phone with limited memory."),
                .init(term: "Q4_K_M", body: "A compression level. It makes the model much smaller with a small quality loss, so it can run on a phone."),
                .init(term: "RAM", body: "Your device's working memory. If a model is too large for the RAM, the app may close while loading or generating."),
                .init(term: "Context", body: "How much conversation the AI can remember at once. Larger values remember more but use more memory."),
                .init(term: "Token", body: "A small piece of text the AI reads and writes. Max tokens limits how long one reply can be."),
                .init(term: "Temperature", body: "How adventurous replies are. Low values are steady and predictable; high values are varied but may go off track."),
                .init(term: "System Prompt", body: "Standing instructions given to the AI before the conversation, such as its role and tone."),
                .init(term: "Metal GPU", body: "Uses the device's graphics chip to generate text faster. Turn it off if the app becomes unstable."),
                .init(term: "Offline", body: "After downloading a model, replies are generated on the device without sending your chat to a server."),
                .init(term: "Cache", body: "Saved chat history and temporary files. Clearing it does not delete models or settings."),
                .init(term: "Attachment / OCR", body: "Attached files are converted to text for the AI. For images, OCR reads the letters shown in the picture.")
            ]
        }
        return [
            .init(term: "モデル", body: "AIの頭脳にあたるファイルです。大きいほど賢い傾向がありますが、メモリと容量を多く使います。"),
            .init(term: "GGUF", body: "AIモデルを自分の端末で動かすためのファイル形式です。このアプリはGGUFファイルを読み込みます。"),
            .init(term: "1B / 3B / 7B", body: "モデルの大きさです。Bは10億単位のパラメータ数を表します。端末のメモリが少ない場合、大きいほど良いとは限りません。"),
            .init(term: "Q4_K_M", body: "モデルの圧縮の度合いです。品質を少し落とす代わりに容量を大幅に減らし、スマホで動かせるようにします。"),
            .init(term: "RAM", body: "端末の作業用メモリです。モデルがRAMに対して大きすぎると、読込中や生成中にアプリが終了する場合があります。"),
            .init(term: "コンテキスト", body: "AIが一度に覚えていられる会話の量です。大きいほど長く覚えますが、メモリを多く使います。"),
            .init(term: "トークン", body: "AIが文章を読み書きするときの小さな単位です。最大トークンは、1回の返答の長さの上限です。"),
            .init(term: "Temperature", body: "返答の冒険度です。低いと安定して無難な返答になり、高いと多様になりますが、話がずれる場合もあります。"),
            .init(term: "システムプロンプト", body: "会話の前にAIへ渡す常時の指示です。役割や話し方などを指定できます。"),
            .init(term: "Metal GPU", body: "端末のグラフィックスチップを使って生成を速くします。動作が不安定な場合はオフにしてください。"),
            .init(term: "オフライン", body: "モデルをダウンロードした後は、会話をサーバーへ送らず端末内だけで返答を生成します。"),
            .init(term: "キャッシュ", body: "保存されたチャット履歴と一時ファイルです。削除してもモデルと設定は残ります。"),
            .init(term: "添付 / OCR", body: "添付ファイルはテキストへ変換してAIへ渡します。画像の場合はOCRで、写っている文字を読み取ります。")
        ]
    }

    static func item(term: String, language: String) -> GlossaryItem {
        items(language: language).first { $0.term == term }
            ?? GlossaryItem(term: term, body: term)
    }
}

struct InfoButton: View {
    var term: String
    @AppStorage("appLanguage") private var language = "system"
    @State private var show = false

    var body: some View {
        Button {
            show = true
        } label: {
            Image(systemName: "info.circle")
                .foregroundStyle(.secondary)
        }
        .buttonStyle(.plain)
        .sheet(isPresented: $show) {
            let item = Glossary.item(term: term, language: language)
            NavigationStack {
                ScrollView {
                    Text(item.body)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding()
                }
                .navigationTitle(item.term)
                .navigationBarTitleDisplayMode(.inline)
            }
            .presentationDetents([.medium])
        }
    }
}

struct HelpView: View {
    @AppStorage("appLanguage") private var language = "system"

    private var isEnglish: Bool { Strings(language: language).resolved == "en" }

    var body: some View {
        List {
            Section(isEnglish ? "How to Use" : "使い方") {
                if isEnglish {
                    Text("1. Open the Models tab and download the recommended model.")
                    Text("2. Tap Load next to the downloaded model.")
                    Text("3. Open the Chat tab and send a message. After loading, it works offline.")
                    Text("4. Use the paperclip to attach files. The app converts them to text for the AI.")
                    Text("5. Use the history button in Chat to reopen or delete past conversations.")
                } else {
                    Text("1.「モデル」タブで、おすすめモデルをダウンロードします。")
                    Text("2. ダウンロードしたモデルの「読込」を押します。")
                    Text("3.「チャット」タブでメッセージを送ります。読込後はオフラインで使えます。")
                    Text("4. クリップボタンからファイルを添付できます。内容はテキストへ変換してAIへ渡します。")
                    Text("5. チャット画面の履歴ボタンから、過去の会話を開いたり削除したりできます。")
                }
            }
            Section(isEnglish ? "Glossary" : "用語集") {
                ForEach(Glossary.items(language: language)) { item in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(item.term).font(.subheadline.bold())
                        Text(item.body).font(.subheadline).foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 2)
                }
            }
        }
        .navigationTitle(isEnglish ? "Help" : "ヘルプ")
    }
}