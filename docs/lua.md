# Lua で TanuIME を設定する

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

- `history=false` はメモリ内の履歴も含めて参照と学習を停止します。保存済み履歴は消えません。`true` では[SaveHistory の設定](../README.md#候補の順序と履歴)に従います。`page_size` は 1〜9 です。
- `word` は同じ読みに複数登録でき、通常の辞書より優先します。`symbol` のキーは入力される文字です。
- 状態は `idle`（未入力）、`composing`（読み）、`converting`（候補）、`kana`（かな変換）。個別指定を全状態の `*` より優先します。英数モードとかな・英数キーは対象外です。
- キーは英字や記号、`<Space>`、`<Return>`、`<Esc>`、`<Backspace>`、`<Tab>`、`<Left>`、`<Right>`、`<Up>`、`<Down>`。修飾キーは Control、Option、Command、Shift の順に `<C-A-D-S-f>` のように書きます。OS が先に処理するキーには適用できません。
- 操作名は `commit`、`cancel`、`backspace`、`convert`、`next_candidate`、`prev_candidate`、`next_segment`、`prev_segment`、`expand_segment`、`shrink_segment`、`cursor_left`、`cursor_right`、`hiragana`、`katakana`、`half_space`、`pass`。`unmap` は `pass` と同じく未確定入力を確定し、キーをアプリに渡します。

## 辞書ファイルを読み込む

たとえば、次の内容を UTF-8 の `~/.config/tanuime/words.csv` に保存します。

```csv
たぬいめ,TanuIME
たぬ,狸
たぬ,🦝
```

`init.lua` に次の行を追加し、入力メニューで「設定を再読み込み」を選びます。

```lua
local ime = require("tanuime")
ime.import_dictionary("words.csv")
```

辞書は設定ファイルを基準にした相対パスで指定します。サブディレクトリも使えます。絶対パス、`..`、シンボリックリンクは使えません。辞書を更新したら設定を再読み込みしてください。

### 形式と文字コード

`ime.import_dictionary(path, options)` の第2引数は省略できます。`format` の既定値は `"auto"` で、最初のデータ行から形式を判定します。

| format | 読み込む内容 |
|---|---|
| `"tsv"` | タブ区切り。Google 日本語入力や Microsoft IME などのテキスト出力で、先頭の 2 列が読みと単語のもの。品詞やコメントは無視します。 |
| `"csv"` | カンマ区切り。先頭の 2 列が読みと単語。二重引用符で囲んだカンマと `""` による引用符に対応します。フィールド内改行は使えません。 |
| `"skk"` | `たぬ /狸;動物/タヌ/` のような送り仮名なしの候補。セミコロン以降を注釈として表示します。送り仮名ありの項目と Lisp 式は読み飛ばします。 |

空行と `!`、`#`、`;;` で始まる行は無視します。`encoding` の既定値は `"auto"` で、UTF-8（BOM の有無を問わず）と BOM 付き UTF-16 に対応します。Shift JIS や EUC-JP は明示してください。

```lua
ime.import_dictionary("dict/ime.txt", {format="tsv", encoding="shift_jis"})
ime.import_dictionary("dict/SKK-JISYO.L", {format="skk", encoding="euc-jp"})
```

複数の辞書と `ime.word` は登録順にまとめ、`source="user"` の候補として履歴とフィルターを適用します。辞書ファイル自体には書き込みません。辞書が開けない、形式が不正、読み込める単語がない場合は、再読み込み前の設定を維持します。入力メニューまたは [ターミナル](#ターミナルで設定を試す) でエラーを確認できます。

辞書は合計 32 ファイル、16 MiB、50 万候補までです。1 行は UTF-8 換算で 64 KiB、読みと単語はそれぞれ 4 KiB までです。辞書の内容は Lua の戻り値のサイズ制限には含まれません。

## 関数と動的候補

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

## 候補の絞り込みとアプリ別設定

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

## ローマ字入力の拡張

```lua
ime.romaji("zj", "↓")
ime.romaji("zk", "↑")
ime.romaji("zh", "←")
ime.romaji("zl", "→")
```

英小文字 1〜16 文字のキー列を AzooKey の標準ローマ字表に追加します。同じキー列は最後の登録が優先されます。標準のローマ字変換と同じく、すでにかなに変換された部分は後続の英字との照合対象から外れます。編集中に設定を再読み込みした場合、新しいローマ字表は次の入力から使われます。

## ターミナルで設定を試す

リポジトリのルートで `make app` を実行した後、次のコマンドで読みと候補を試せます。キーイベントや画面操作は再現しません。`--config` を省略すると標準設定を使います。

```sh
.build/TanuIME.app/Contents/MacOS/TanuIME --convert tanuime --config ~/.config/tanuime/init.lua
```

## 実行環境と制限

Lua 5.4.8（[公式ソース](https://www.lua.org/ftp/lua-5.4.8.tar.gz)、[ライセンス](../Scripts/Lua-LICENSE)）を静的に組み込みます。設定は UTF-8 で最大 256 KiB、Lua のメモリは 8 MiB です。辞書の読み込みを除き、Lua から外部ファイルにはアクセスできません。OS コマンド、debug、外部モジュールも利用できません。

コールバックには入力内容が渡るため、信頼できる設定だけを使用してください。Lua 命令 1,000 件ごとに実行量と経過時間を確認します（設定時 200 万命令・50 ms、呼び出し時 25 万命令・10 ms）。ネイティブ関数の実行中は、この命令数によるチェックは行われません。

Lua の文字列検索には実行期限のチェックを追加しています（`lstrlib.c`）。`table.move` は最大 65,536 要素です。設定登録と各コールバックの戻り値はそれぞれ合計 512 KiB までです。
