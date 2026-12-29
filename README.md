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

## Lua で設定する

入力メニューの「設定ファイルを開く」で `~/.config/tanuime/init.lua` を作成・編集し、「設定を再読み込み」を選びます。失敗すると警告音が鳴り、前回の設定を維持します。「Lua を一時的に無効化」で標準設定に戻せます。

```lua
local ime = require("tanuime")
ime.setup{history = true, page_size = 9}
ime.symbol(",", "，")
ime.symbol(".", "．")
ime.word("たぬいめ", "TanuIME")
ime.map("composing", "<C-f>", "cursor_right")
ime.map("converting", "<C-n>", "next_candidate")
ime.unmap("composing", "<C-k>")
```

- `history=false` はメモリ内の履歴も含めて参照と学習を停止します。保存済み履歴は消えません。`true` では上記の SaveHistory 設定に従います。`page_size` は 1〜9 です。
- `word` は同じ読みに複数登録でき、通常の辞書より優先します。`symbol` のキーは入力される文字です。
- 状態は `idle`（未入力）、`composing`（読み）、`converting`（候補）、`kana`（かな変換）。個別指定を全状態の `*` より優先します。英数モードとかな・英数キーは対象外です。
- キーは英字や記号、`<Space>`、`<Return>`、`<Esc>`、`<Backspace>`、`<Tab>`、`<Left>`、`<Right>`、`<Up>`、`<Down>`。修飾キーは Control、Option、Command、Shift の順に `<C-A-D-S-f>` のように書きます。OS が先に処理するキーには適用できません。
- 操作名は `commit`、`cancel`、`backspace`、`convert`、`next_candidate`、`prev_candidate`、`next_segment`、`prev_segment`、`expand_segment`、`shrink_segment`、`cursor_left`、`cursor_right`、`hiragana`、`katakana`、`half_space`、`pass`。`unmap` は `pass` と同じく未確定入力を確定し、キーをアプリに渡します。

Lua 5.4.8（[公式ソース](https://www.lua.org/ftp/lua-5.4.8.tar.gz)、[ライセンス](Scripts/Lua-LICENSE)）を静的に組み込みます。設定は UTF-8 で最大 256 KiB、Lua のメモリは 8 MiB です。外部ファイルや OS コマンド、debug、外部モジュールは利用できません。

### 関数と動的候補

```lua
ime.map("idle", "<C-d>", function(ctx)
  return ime.commit(ime.date("%Y-%m-%d"))
end)
ime.map("composing", "<C-e>", function(ctx)
  return ime.insert("😊")
end)
ime.candidates(function(ctx)
  if ctx.reading == "いま" then
    return {ime.date("%H:%M"), {text=ime.date("%H:%M:%S"), learn=false}}
  end
end)
```

キー関数は操作名、`ime.insert(text)`（読みへ挿入）、`ime.commit(text)`（入力全体を置換して確定）のいずれかを返します。`nil` やエラー時は標準操作に戻ります。`ime.date` はローカル時刻を strftime 形式で返します。`ime.notify(message)` は短い通知を画面に表示します。

`ctx` は state、reading（対象の読み）、full_reading、text、segments（reading と text の配列）、segment_count、segment_index、candidate_count、candidate_index を含みます。番号は 1 始まりで、対象がなければ nil です。候補生成は文節ごとに行い、動的候補をユーザー辞書より先に表示します。動的候補は `learn=true` の場合だけ学習します。

コールバックには入力内容が渡るため、信頼できる設定だけを使用してください。Lua 命令 1,000 件ごとに実行量と経過時間を確認します（設定時 200 万命令・50 ms、呼び出し時 25 万命令・10 ms）。ネイティブ関数の実行中はチェックされません。

### 候補の絞り込みとアプリ別設定

```lua
ime.candidates(function(ctx)
  if ctx.reading == "きょう" then
    return {{text=ime.date("%Y-%m-%d"), annotation="今日"}}
  end
end)
ime.filter(function(ctx, candidates)
  if ctx.app ~= "com.apple.TextEdit" then return end
  local out = {}
  for _, c in ipairs(candidates) do
    if c.source ~= "correction" then table.insert(out, c) end
  end
  return out
end)
```

`ctx.app` は最前面のアプリのバンドル ID です。候補には text、source（lua / user / dictionary / kana / correction）、annotation（任意の注釈）、learn（学習対象）、learned（直近の選択）が含まれます。フィルターは渡された候補を並べ替えたり抜き出したりして配列で返します。新しい候補は `ime.candidates` で追加してください。登録順に適用し、最後に重複を除きます。空になった場合は元の読みを表示します。

### ローマ字入力の拡張

```lua
ime.romaji("zj", "↓")
ime.romaji("zk", "↑")
ime.romaji("zh", "←")
ime.romaji("zl", "→")
```

英小文字 1〜16 文字のキー列を AzooKey の標準ローマ字表に追加します。同じキー列は最後の登録が優先されます。標準のローマ字変換と同じく、すでにかなに変換された部分は後続の英字との照合対象から外れます。編集中に設定を再読み込みした場合、新しいローマ字表は次の入力から使われます。

設定を切り替える前に、次のコマンドで読みと候補を試せます。キーイベントや画面操作は再現しません。`--config` を省略すると標準設定を使います。

```sh
.build/TanuIME.app/Contents/MacOS/TanuIME --convert tanuime --config ~/.config/tanuime/init.lua
```

Lua の文字列検索には実行期限のチェックを追加しています（`lstrlib.c`）。`table.move` は最大 65,536 要素です。設定登録と各コールバックの戻り値はそれぞれ合計 512 KiB までです。
