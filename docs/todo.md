# TODO

## AzooKeyKanaKanjiConverter の次のリリースで動的ユーザー辞書の修正を取り込む

**リリース待ち。** v0.11.2 では「たぬいめを」の検索が「タヌイ」で打ち切られ、動的ユーザー辞書の「タヌイメ」に到達しない。上流の [PR #370](https://github.com/azooKey/AzooKeyKanaKanjiConverter/pull/370) で修正済み。

- [ ] 次の正式リリースに #370 が含まれることを確認し、`Package.swift`、`Package.resolved`、README のバージョンを更新する。
- [ ] [LuaTests.swift](../Tests/TanuIMETests/LuaTests.swift) に回帰テストを追加する。履歴のない状態で `ime.word("たぬいめ", "TanuIME", "固有名詞")` を登録し、「たぬいめを」→ Space で「TanuIMEを」が先頭に出て、Return でそのまま確定できることを確認する。

## azooKey の学習後も文節を選び直せるようにする

**検討中。** 現在の TanuIME は azooKey の学習を無効にし、独自の履歴を使っている。
以下は標準学習との併用を試すときの検証項目。現行の動作は[変換仕様](conversion.md)を参照。

### Monaca が学習を無効にして再解析する理由

azooKey が複数の文節をまとめて一語として覚えると、次回も表記は合っているのに、
文節の切れ目が消えることがある。たとえば「今日も｜いい天気です」が一語になると、
→ で「いい天気です」に移動して後半だけを選び直せなくなる。

TanuIME と同じ azooKey 0.11.2 を使う Monaca は、候補の表記を決める処理と、
その表記をどこで区切るか決める処理を分けている。

1. 選んだ候補に学習済みの辞書要素（`.isLearned`）が含まれるか、元の候補を取得できない場合に再解析する。
2. そのリクエストだけ `learningType = .nothing` にして読み全体を変換する。
   `.onlyOutput` では過去の学習結果が反映されるため、切れ目の復元には使えない。
3. 同じ表記の候補を優先して文節を求める。表記が異なる場合は、読みの区切りを元の表記に対応付ける。
   再解析で得た別の表記に置き換えない。

Monaca の回帰テストでは「きょうもいいてんきです」を繰り返し学習させ、
「今日もいい天気です」が先頭に出ることと「今日も｜いい天気です」に分けられることを別々に検証している。

参考：[学習なしの変換](https://github.com/masa0x80/monaca-ime/blob/37d264fb0aaa7a80aa14bd47592c3b0f6f887160/Sources/MonacaConversion/AzooKeyConverter.swift#L171-L181)・[文節の復元](https://github.com/masa0x80/monaca-ime/blob/37d264fb0aaa7a80aa14bd47592c3b0f6f887160/Sources/MonacaConversion/AzooKeyConverter.swift#L298-L317)・[回帰テスト](https://github.com/masa0x80/monaca-ime/blob/37d264fb0aaa7a80aa14bd47592c3b0f6f887160/Tests/MonacaConversionTests/AzooKeyConverterTests.swift#L192-L225)

### TanuIME で試すこと

**自動分割した文節は引き続き選び直せるようにし、手動調整で覚えた複合語は一文節のままにする。**
学習後に一文節になること自体を、一律に修正対象にしない。

- [ ] 一時ディレクトリとテスト用の変換器を使い、どの確定単位で切れ目が消えるか調べる。
  文節ごとに学習する場合と、読み全体を学習する場合を比較する。
- [ ] [Session.swift](../Sources/TanuIME/Session.swift) の `Session.segments()` で、
  読み全体の履歴が先頭に一致する場合や、ユーザー辞書・動的候補・固定候補がある場合の一文節扱いを維持する。
  Shift + ← / → で指定した範囲も自動分割しない。
- [ ] 自動分割の対象だけ、`DictionaryEngine.clauses()` に渡す解析結果を学習なしで取得する。
  常に学習なしで解析する案と、学習済みの要素があるときだけ再解析する案で、プレビューの応答時間を比較する。
- [ ] 復元した文節をつなげて元の読みと表記の両方を再現できるか確認する。
  対応付けに失敗した場合は元の表記を一文節で残し、文字の欠落や意図しない置換を防ぐ。

### 回帰テストの追加・確認

[SessionTests.swift](../Tests/TanuIMETests/SessionTests.swift) で、学習直後と保存データの再読み込み後を確認する。
「｜」は文節境界を示し、確定文字には含めない。

| 入力と操作 | 期待する結果 |
|---|---|
| 「はしをわたる」→ Space → Return。再入力して Space、続けて右矢印キー | 「橋を｜渡る」の後半に移動できる。候補を変えても「橋を」は残る |
| 「ぴんどめ」→ Space → Shift + ← を2回。「ピン｜止め」を選んで Return | 次回のプレビューは「ピン止め」。Space でも一文節のまま |
| 「そとでた」を「外出た」として学習後、同じ読みで Space | 「外出た」が一文節で出る。「そとで｜た」に戻らない |
| `nihongo` → プレビュー中に Return / Space 後に Return | 前者は「にほんご」を確定して学習しない。後者は「日本語」を確定して学習する |
