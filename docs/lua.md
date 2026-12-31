# Lua で TanuIME を設定する

入力メニューの「設定ファイルを開く」で `~/.config/tanuime/init.lua` を作成・編集し、「設定を再読み込み」を選びます。失敗すると警告音が鳴り、前回の設定を維持します。「Lua を一時的に無効化」で標準設定に戻せます。ただし、履歴の参照や保存が意図せず再開されないように、`history`、`save_history`、`history_limit` は維持されます。

```lua
local ime = require("tanuime")
ime.setup{history = true, save_history = true, history_limit = 512, page_size = 9, preview = true}
ime.symbol(",", "，")
ime.symbol(".", "．")
ime.word("たぬいめ", "TanuIME")
ime.map("composing", "<C-f>", "cursor_right")
ime.map("converting", "<C-n>", "next_candidate")
ime.unmap("composing", "<C-k>")
```

- `preview=false` で入力中の先頭候補のプレビューをオフにします。既定値は `true` です。オフの間はプレビュー用の候補生成とフィルターを呼び出しません。Space での変換は通常どおり使えます。
- `history`、`save_history`、`history_limit` は「[変換履歴](#変換履歴)」を参照してください。
- `page_size` は 1〜9 です。
- `word` は同じ読みに複数登録でき、通常の辞書より優先します。`symbol` のキーは入力される文字です。
- 状態は `idle`（未入力）、`composing`（読み）、`converting`（候補）、`kana`（かな変換）。個別指定を全状態の `*` より優先します。英数モードとかな・英数キーは対象外です。
- キーは英字や記号、`<Space>`、`<Return>`、`<Esc>`、`<Backspace>`、`<Tab>`、`<Left>`、`<Right>`、`<Up>`、`<Down>`。修飾キーは Control、Option、Command、Shift の順に `<C-A-D-S-f>` のように書きます。OS が先に処理するキーには適用できません。

## 単語の品詞を指定する

`ime.word(読み, 表記, 品詞)` の第3引数は省略できます。省略時は従来どおり、読みが一致する文節の候補に追加します。品詞を指定すると azooKey の動的ユーザー辞書にも登録され、文章の解析時に前後の語とのつながりが考慮されます。

```lua
local ime = require("tanuime")
ime.word("たぬ", "TanuIME", "固有名詞")
```

この例では「たぬを」も「TanuIMEを」と変換できます。文章中では azooKey の解析により、登録語が候補に出ないこともあります。「たぬ」だけを入力したときは品詞の有無にかかわらず、プレビュー中の Return で「たぬ」、Space → Return で「TanuIME」が確定します。

指定できる品詞は `一般名詞`、`固有名詞`、`人名一般`、`人名姓`、`人名名`、`固有名詞組織`、`地名一般`、`数`、`記号`、`係助詞ハ`、`助動詞デス基本形` です。未対応の品詞は設定エラーになります。活用形は自動生成されません。

## 変換候補のピン留め

`ime.pin(読み, 候補, 順位)` で候補の順位を固定します。順位を省略すると 1 位です。

```lua
local ime = require("tanuime")
ime.pin("きかん", "期間")
ime.pin("こうせい", "構成")
ime.pin("しよう", "仕様", 1)
ime.pin("しよう", "使用", 2)
ime.pin("しよう", "試用", 3)
```

「しよう」で別の候補を何度確定しても、先頭の 3 件はこの順です。候補一覧では注釈の先頭に 📌 が付きます。注釈は確定する文字に含まれません。プレビューにも固定後の第一候補が表示されます。解除するには該当行を削除して設定を再読み込みします。

- 読み全体が一致すると、自動で文節を分割せずに変換します。文節ごとに変換する場合も、その文節の読みと一致する設定が適用されます。
- 履歴と `ime.filter` を適用した後で順位を固定します。辞書にない候補やフィルターで除いた候補も追加します。同じ表記は 1 件だけ表示します。
- 順位はページをまたいで数え、1 以上の整数で指定します。指定位置まで候補が足りない場合は、順位の小さいものから順に末尾に詰めます。同じ読みで順位または表記が重複すると設定エラーになります。

## 候補を末尾に移す

`ime.demote(読み, 候補)` で、たまに使う候補を選べるまま一覧の末尾に移します。

```lua
local ime = require("tanuime")
ime.word("しよう", "使用")
ime.word("しよう", "仕様")
ime.demote("しよう", "使用")
```

この例では「しよう」のプレビューは「仕様」です。そのまま Return を押すと「しよう」が確定します。Space で変換してから ↑ で末尾に移り、Return を押すと「使用」が確定します。候補一覧では注釈の先頭に ↓ が付きます。注釈は確定文字に含まれません。「使用」を学習しても、次回も「仕様」が先頭です。

- 変換する文節の読みと表記が一致する候補だけを移します。自動分割は妨げず、辞書にない表記やフィルターで除いた表記を追加することもありません。
- 複数の候補を移すときは、履歴と `ime.filter` を反映した順序を保ちます。`ime.pin` の固定順位が優先されます。
- 同じ読みと表記に `ime.demote` を重複して指定したり、`ime.pin` と併用したりすると設定エラーになります。解除するには該当行を削除して設定を再読み込みします。

## 変換履歴

文節ごとの学習条件と候補の優先順位は [学習・文節・変換候補の仕様](conversion.md) を参照してください。

`history` で履歴の参照と学習を、`save_history` で保存を切り替えます。どちらも既定値は `true` です。「設定を再読み込み」で反映され、再起動は不要です。

メモリ内だけで学習するには次のように設定します。

```lua
local ime = require("tanuime")
ime.setup{history = true, save_history = false}
```

| 使い方 | `history` | `save_history` |
|---|---|---|
| 履歴を保存して次回も使う（既定） | `true` | `true` |
| メモリ内だけで学習する | `true` | `false` |
| 履歴の参照と学習を止める | `false` | どちらでも可 |

`save_history = false` の間は保存済みの履歴を読み書きしません。一時的な履歴は TanuIME の終了時、または保存をオンに戻したときに破棄されます。保存を再開すると、以前の保存済み履歴が使われます。

Shift + ← / → で文節を調整し、複数の文節をまとめて確定すると、各文節に加えて読み全体とその表記を 1 件の履歴として記録します。たとえば「ぴん｜どめ」を「ピン｜留め」で確定すると、次回「ぴんどめ」を変換したときは「ピン留め」が一文節で出ます。読み全体が 32 文字以内で、すべての文節が学習対象のときに限ります。

文節の読みだけを再入力したときも、学習した表記が読みと一致する候補にあれば、自動分割せず一文節で表示します。たとえば「外出た｜瞬間終わったわ」と確定した後は、「そとでた」だけでも「外出た」が先頭に出ます。

### 履歴の件数

`history_limit` に、履歴に残す読みの件数を 1 以上の整数で指定します。既定値は 512 件です。保存する場合もメモリ内だけで学習する場合も同じ上限が適用されます。

```lua
local ime = require("tanuime")
ime.setup{history_limit = 1024}
```

同じ読みでは最大5種類の表記を保持し、同じグループ内で最近確定した順に優先します。6種類目を確定すると、最も長く使っていない表記を履歴から外します。表記が複数あっても `history_limit` では読み1件と数えます。上限を下げて設定を再読み込みすると、最後に学習した順に新しいものから上限までを残します。保存がオンの場合、次に学習したときに保存済みの履歴にも新しい上限が反映されます。

### 旧設定からの移行と履歴の削除

旧設定の `defaults write` で指定した `SaveHistory` は参照しません。以前に保存を止めていた場合は、Lua で `save_history = false` を指定してください。

保存済みの履歴も削除するには、`save_history = false` にして設定を再読み込みした後、ターミナルで `defaults delete local.inputmethod.TanuIME Choices` を実行します。

## キーに割り当てる操作

`ime.map(状態, キー, 操作名)` の第3引数に、次の操作名を文字列で指定します。たとえば `ime.map("converting", "<C-n>", "next_candidate")` と書くと、変換中に Control + N で次の候補を選べます。

| 操作名 | 動作 |
|---|---|
| `commit` | 未確定入力をすべて確定します。読みの入力中はプレビューに表示された候補ではなく、読みを確定します。 |
| `cancel` | 読みの入力中は入力全体を破棄します。変換中は読みに戻し、再変換中は元の文字列に戻します。 |
| `backspace` | 読みの入力中はカーソルの左の1文字を削除します。変換中は文字を削除せず、読みに戻します。 |
| `convert`、`next_candidate` | 読みの変換を開始します。候補を選んでいるときは、選択中の文節の次の候補に進みます。 |
| `prev_candidate` | 選択中の文節の前の候補に戻ります。読みの入力中は変換を開始します。 |
| `next_segment`、`prev_segment` | 変換中にそれぞれ次の文節、前の文節を選択します。末尾と先頭の間も移動できます。 |
| `expand_segment` | 次の文節の読みを先頭から1文字取り込み、選択中の文節を伸ばします。 |
| `shrink_segment` | 選択中の文節の読みを末尾から1文字分縮めます。残りが1文字のときは縮められません。 |
| `cursor_left`、`cursor_right` | 読みの入力中にカーソルをそれぞれ左、右に1文字移動します。 |
| `hiragana`、`katakana` | 読み全体をそれぞれひらがな、カタカナに変換します。変換中は選択中の文節だけが対象です。 |
| `half_space` | 半角スペースを挿入します。読みの入力中は読みの中に挿入し、変換中は変換結果を確定してから挿入します。 |
| `ignore` | 入力状態を変えず、キーをアプリにも渡しません。 |
| `pass` | 未確定入力があれば確定し、キーをアプリに渡します。 |

`ime.unmap(状態, キー)` は、そのキーに `"pass"` を割り当てるのと同じ動作です。たとえば `ime.unmap("composing", "<C-k>")` を設定すると、読みの入力中に Control + K を押したときに読みを確定し、Control + K をアプリに渡します。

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

入力中のプレビューでも候補生成とフィルターを呼び出します。Space で変換を開始するときに再度呼び出すため、時刻などに依存する候補は変わることがあります。

候補生成は文節ごとに行い、動的候補をユーザー辞書より先に表示します。動的候補は `learn=true` の場合だけ学習します。

### クリップボードのテキストを読む

`ime.clipboard()` は呼び出した時点の macOS のクリップボードからテキストを読み取ります。テキストがない場合、読み取りに失敗した場合、UTF-8 で 256 KiB を超える場合は `nil` を返します。空文字列は `""` のまま返します。クリップボードの内容は変更しません。

次の例では、未入力時に Control + Option + V を押すと、コピーした URL を Markdown のリンクとして入力します。`ime.commit` に渡せる文字列は UTF-8 で最大 4 KiB です。

```lua
local ime = require("tanuime")
ime.map("idle", "<C-A-v>", function()
  local url = ime.clipboard()
  if url and url:match("^https?://[^%s<>]+$") then
    local link = "[リンク](<" .. url .. ">)"
    if #link <= 4096 then return ime.commit(link) end
  end
end)
```

クリップボードには機密情報が含まれることがあります。候補生成やフィルターはプレビュー時にも実行されるため、必要なキー操作の中でだけ読み取ることをおすすめします。

## コールバックに渡される `ctx`

`ime.map`、`ime.candidates`、`ime.filter` のコールバックは、第 1 引数に入力状態を表す Lua テーブル `ctx` を受け取ります。

| フィールド | 型 | 内容 |
|---|---|---|
| `ctx.state` | 文字列 | `"idle"`（未入力）、`"composing"`（読みを入力中）、`"converting"`（候補を選択中）、`"kana"`（ひらがな・カタカナに直接変換中）のいずれか。 |
| `ctx.reading` | 文字列 | キー操作では選択中の文節の読み。文節がなければ入力全体の読み。候補生成とフィルターでは、処理対象の文節の読み。未入力時は `""`。 |
| `ctx.full_reading` | 文字列 | 未確定入力全体の変換前の読み。末尾のローマ字 `n` は「ん」として扱います。未入力時は `""`。 |
| `ctx.text` | 文字列 | 入力欄に表示している未確定文字列全体。変換中は各文節の表示文字列をつないだもの。未入力時は `""`。 |
| `ctx.segments` | テーブルの配列 | 入力順に並んだ文節。各要素の `reading` は文節の読み、`text` は現在の表示文字列です。文節がなければ空の配列 `{}`。 |
| `ctx.segment_count` | 整数 | 文節の総数。`#ctx.segments` と同じで、文節がなければ `0`。 |
| `ctx.segment_index` | 整数または `nil` | 選択中の文節の番号（1 始まり）。文節がなければ `nil`。 |
| `ctx.candidate_count` | 整数 | 選択中の文節が保持する全ページの候補数。候補がなければ `0`。`"kana"` でも以前の候補を保持していれば、その件数が入ります。 |
| `ctx.candidate_index` | 整数または `nil` | 全ページを通した選択中の候補番号（1 始まり）。例えば 1 ページ 9 件なら 2 ページ目の先頭は `10`。`"converting"` 以外では `nil`。 |
| `ctx.before_text` | 文字列または `nil` | 未確定入力全体の直前にある確定済みの文字列（UTF-16 で最大 64 コード単位）。未入力時はカーソルまたは選択範囲の先頭、再変換時は再変換対象の先頭が基準です。文頭では `""`、アプリから取得できない場合や `--convert` では `nil` です。 |
| `ctx.app` | 文字列または `nil` | 最前面のアプリのバンドル ID（例 `"com.apple.TextEdit"`）。取得できない場合は `nil`。 |

例えば、直前に「駅の」と入力済みなら「かいさつ」の先頭候補に「改札口」を追加できます。

```lua
ime.candidates(function(ctx)
  if ctx.reading == "かいさつ" and (ctx.before_text or ""):match("駅の$") then
    return {"改札口"}
  end
end)
```

例えば「にほんご」を「日本」「語」の 2 文節に変換し、「語」を選択しているとき、キー操作のコールバックでは次の値を参照できます。

```text
ctx.full_reading  -- "にほんご"
ctx.text          -- "日本語"
ctx.reading       -- "ご"
ctx.segment_count -- 2
ctx.segment_index -- 2
ctx.segments[1]   -- { reading = "にほん", text = "日本" }
ctx.segments[2]   -- { reading = "ご", text = "語" }
```

**候補生成とフィルターの呼び出し時点**では、`ctx.reading` に処理対象の読みが入り、ほかのフィールドは新しい候補を反映する前の状態を示します。例えば最初の変換では `ctx.state` は `"composing"`、`ctx.segment_count` は `0` です。文節の伸縮時には `ctx.reading` と選択中の文節の読みが異なる場合があります。`ime.filter` で処理対象の候補数を調べるには、第 2 引数の配列の長さ `#candidates` を使います。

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

### 候補のフィールド

`ime.filter` の第 2 引数 `candidates` は候補の配列です。各要素を `c` とすると、次のフィールドを参照できます。

| フィールド | 型 | 内容 |
|---|---|---|
| `c.text` | 文字列 | 候補を選んで確定したときに、その文節に入力される文字列。 |
| `c.source` | 文字列 | 候補の出所。取り得る値は下の表を参照してください。 |
| `c.annotation` | 文字列または `nil` | 候補一覧で本文の横に表示する注釈。確定時の入力には含まれません。注釈がなければ `nil`。 |
| `c.learn` | 真偽値 | この候補を確定したときに履歴への記録対象にするかどうか。動的候補とローマ字候補の既定値は `false`、ほかの候補は `true` です。 |
| `c.learned` | 真偽値 | この読みで最後に学習した1件だけが対象で、その表記と `c.text` が一致すれば `true`。履歴がない場合や `history=false` の場合は `false` です。 |

`learn` が `true` でも、`history=false` の場合、読みが 33 文字以上の場合、候補が読みと同じ場合は履歴に記録されません。

| `c.source` の値 | 候補の出所 |
|---|---|
| `"lua"` | `ime.candidates` で生成した動的候補。 |
| `"user"` | `ime.word` で登録した単語、または `ime.import_dictionary` で読み込んだ単語。 |
| `"dictionary"` | 変換エンジンが返した候補のうち、読みが一致するもの。 |
| `"kana"` | 読みそのものと、そのカタカナ表記。 |
| `"romaji"` | 英字だけで入力した元のローマ字。最初の文節の候補に入り、選ぶと入力全体を置き換えます。 |
| `"correction"` | タイプミス補正など、読みが一致しない候補。ほかのグループに見つからず履歴から復元した候補も含みます。 |

例えば `ime.word("たぬいめ", "TanuIME")` を登録し、この読みの履歴がまだない場合、フィルターには次の候補が渡されます。

```lua
local c = {
  text = "TanuIME",
  source = "user",
  annotation = nil,
  learn = true,
  learned = false,
}
```

履歴が有効な状態でこの候補を確定すると、次に「たぬいめ」を変換したときは `c.learned` が `true` になります。

フィルターは渡された候補を並べ替えたり抜き出したりして配列で返します。フィールドを書き換えても最終的な候補には反映されません。新しい候補は `ime.candidates` で追加してください。フィルターは登録順に適用し、最後に重複を除きます。ピン留めを適用しても候補が空の場合は元の読みを表示します。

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

Lua 5.4.8（[公式ソース](https://www.lua.org/ftp/lua-5.4.8.tar.gz)、[ライセンス](../Scripts/Lua-LICENSE)）を静的に組み込みます。設定は UTF-8 で最大 256 KiB、Lua のメモリは 8 MiB です。

Lua の標準ライブラリを利用できます。設定やモジュールは TanuIME の権限でファイルの読み書きや OS コマンドの実行ができ、コールバックには入力内容とその直前の文書の一部も渡ります。信頼できるコードだけを使用してください。

`require("example")` は Lua の標準検索先に加え、設定ファイルのディレクトリにある `example.lua`、`example/init.lua`、Lua 5.4 用の C モジュール `example.so` を検索します。Lua と C それぞれの検索で設定ディレクトリを優先します。`io.open` などの相対パスはプロセスの作業ディレクトリが基準です。`ime.import_dictionary` 固有のパス制限は変わりません。

### 実行時間を変更する

```lua
local ime = require("tanuime")
ime.set_timeout{load_ms = 200, callback_ms = 30}
require("example")
```

- `load_ms` は設定の読み込み中だけ指定できます。既定値は 50 ms です。時間のかかる処理より前に指定してください。
- `callback_ms` は入力時の Lua 呼び出しごとの上限です。既定値は 10 ms です。コールバック内で変更するとその呼び出しと以後の呼び出しに適用されます。
- 片方だけでも指定できます。値は 0〜2,147,483,647 の整数（ミリ秒）で、0 は無制限です。変更しても経過時間はリセットされません。設定を再読み込みすると既定値から始まります。

Lua 命令 1,000 件ごとと処理から戻った時点で経過時間を確認します。OS コマンドの完了待ちなどは途中で止められません。`debug.sethook` で監視フックを置き換えたり、制限を無効にしたりすると、無限ループで入力が止まることがあります。

Lua の文字列検索には実行期限のチェックを追加しています（`lstrlib.c`）。`table.move` は最大 65,536 要素です。設定登録と各コールバックの戻り値はそれぞれ合計 512 KiB までです。
