# TanuIME

macOS 14 以降、JIS キーボード向けのローマ字入力 IME。Swift 6.1 と InputMethodKit を使います。
[自作 IME に切り替えた](https://voluntas.ghost.io/jisaku-ime/) を参考に、変換には
[AzooKeyKanaKanjiConverter](https://github.com/azooKey/AzooKeyKanaKanjiConverter) 0.11.2 と付属辞書を使用しています。
初回の依存取得にはネット接続が必要です。変換は端末内で完結します。LLM 推論、JIS かな直接入力は未実装です。

## まずはターミナルで試す

Xcode 16.3 相当の Swift 開発環境で、このディレクトリから実行します。

```sh
make app
.build/TanuIME.app/Contents/MacOS/TanuIME --convert nihongo
make test
```

## macOS に追加する

1. `make install` でアドホック署名したアプリを `~/Library/Input Methods/TanuIME.app` にコピーします。
2. ログアウトして再ログインします。
3. システム設定 → キーボード → テキスト入力 → 編集 → ＋ で「日本語」から TanuIME を追加します。ひらがなと英数の両モードを有効にしてください。
4. 入力メニューで TanuIME を選び、テキストエディットで「かな」→ `nihongo` → Space → Return を試します。

外すときは入力ソースから削除し、ログアウトと再ログインのあと上記アプリをゴミ箱に移します。

## 操作

`nn` で「ん」を入力します。`hanni` は「はんい」、`hannni` は「はんに」です。「ん」の次にな行が続く場合は、`konnnichiha`（こんにちは）のように n を3回打ちます。

| キー | 操作 |
|---|---|
| かな / 英数 | 未確定文字を確定して日本語 / 英数に切り替え |
| Ctrl + K / Ctrl + J | 未確定の読みをカタカナ / ひらがなに変換。文節が分かれているときは選択中の文節だけが対象。Return で確定、Space で候補一覧に戻る |
| Space / ↓ / ↑ | 変換開始、次候補 / 前候補を選択 |
| 1〜9 または候補をクリック | 表示中の候補を選んで入力全体を確定 |
| Shift + 英字 | 未確定の文字を確定して半角の英大文字を直接入力。Shift を離すとローマ字入力に戻る |
| Shift + Space | 半角空白を挿入。変換中は先に確定 |
| ← / → | 入力中はカーソル移動、変換中は文節移動 |
| Shift + ← / → | 変換中の文節を読み一文字ずつ縮小 / 拡張 |
| Tab / Shift + Tab | 次 / 前の文節へ移動 |
| Return / Esc | 確定 / 読みに戻す。読みの状態で Esc を押すと取り消し |
| - / [ / ] / , / . / / | ー 「 」 、 。 ・ |
| 円記号キー / ろキー | ¥ / バックスラッシュ。Shift 併用で縦棒 / アンダースコア |

変換中は入力位置の近くに候補を最大 9 件ずつ表示します。Space または ↓ で最後の行を越えると次のページに移り、↑ で戻れます。右下の数字は現在の候補番号と総件数です。

Space を押すと、たとえば「はしをわたる」は「はしを｜わたる」に分かれます。← / → で文節を移動し、Space や ↑ / ↓ でその文節の候補を選び直せます。Return で全体を確定します。

候補一覧の上部に文節ごとの読みが表示されます。青い下線の部分が Shift + ← / → で調整する範囲です。入力欄でも対応する文節に太い下線を付けます（アプリの表示対応によります）。

例として `nihongo` → Space → Shift + ← で「にほん」と「ご」に分け、Tab で「ご」に移動できます。

## 候補の順序と履歴

入力と読みが一致する候補を先に、タイプミス補正による候補を後に表示します。たとえば「きゃっぷ」では「キャップ」「CAP」が「ギャップ」「GAP」より先に並びます。直近の選択は同じグループ内で優先します。

変換履歴はデフォルトで保存され、TanuIME や Mac を再起動しても引き継がれます。変換を確定すると、読みごとの直近の選択を最大 512 件、macOS のユーザー設定に平文で保存します。読みと同じ候補、33 文字以上の読み、Ctrl + K / J によるかな変換は記録しません。

保存を止めるには以下を実行し、TanuIME を再起動します。

```sh
defaults write local.inputmethod.TanuIME SaveHistory -bool false
```

オフにすると、再起動までの間だけメモリ内で学習し、保存済みの履歴は読み書きしません。保存済みの履歴も削除するには、オフにして再起動した後に `defaults delete local.inputmethod.TanuIME Choices` を実行します。

保存を再開するには `defaults write local.inputmethod.TanuIME SaveHistory -bool true` を実行し、TanuIME を再起動します。

## カスタマイズ

キー割り当て、ユーザー辞書、変換候補、ローマ字入力の設定方法は [Lua 設定ガイド](docs/lua.md) を参照してください。

## ライセンス

TanuIME は [MIT ライセンス](LICENSE) で公開しています。
同梱の Lua には [Lua のライセンス](Scripts/Lua-LICENSE) が適用されます。変換エンジンと辞書にはそれぞれのライセンスが適用されます。
