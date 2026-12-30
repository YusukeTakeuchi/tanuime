# TanuIME の開発手順

## 最優先の判断基準

TanuIME では、**操作の結果をユーザーが予測できること**を最も重視する。AI が設計・実装・レビューを行う際も、打鍵数の削減や自動化と予測可能性が両立しない場合は、予測可能性を優先する。

- 変更前後で、同じ入力状態とキー操作から何が表示・確定されるかを比較する。既存の操作に慣れたユーザーが戸惑う可能性がある場合は、予測可能性がどう改善するかを説明する。
- 同じキーの動作が状態によって変わる場合は、押す前にユーザーがその違いを見分けられるようにする。
- 入力動作を変更するときは、具体的なキー操作と期待する結果をテストで確認する。たとえば、プレビュー中の Return では読みが、Space で変換した後の Return では選択中の候補が確定することを区別して検証する。

## 仕様変更時のドキュメント更新

- 仕様を変更するときは、実装・テストと同じ変更に関連ドキュメントの更新を含める。学習・文節・候補の挙動は [変換仕様](docs/conversion.md) に反映する。
- 操作方法や設定に影響する場合は、[README](README.md) と [Lua 設定ガイド](docs/lua.md) の該当箇所も更新する。
- 完了前に、文書に記載した入力例、キー操作、表示・確定結果、次回の変換結果、既定値が実装とテストに一致することを確認する。

## 修正後の再起動

TanuIME 本体や同梱リソースを修正したら、作業を完了する前に更新版をインストールし、ログアウトせずに TanuIME を再起動する。ドキュメントのみの変更では再起動は不要。

1. `make install` を実行する。テスト、ビルド、インストール、署名検証が失敗した場合は、問題を解決してから再起動に進む。
2. `pgrep -x TanuIME` で起動中の PID を調べ、`ps -p <PID> -o comm=` で実行ファイルが `$HOME/Library/Input Methods/TanuIME.app/Contents/MacOS/TanuIME` と一致することを確認する。
3. 確認したプロセスだけを `kill -TERM <PID>` で終了し、終了を確認する。macOS が自動で再起動していなければ、`open -g "$HOME/Library/Input Methods/TanuIME.app"` で起動する。
4. 更新版が新しい PID で起動していることを確認し、結果をユーザーに伝える。

## 入力メニューのアイコンを変更した場合

アイコンを変更したときだけ、上記の手順に続けて macOS の `TextInputMenuAgent` も再起動する。TanuIME の再起動だけでは古いアイコンが表示され続けることがある。

1. `pgrep -u "$(id -u)" -x TextInputMenuAgent` で現在のユーザーの PID を調べ、`ps -p <PID> -o comm=` で実行ファイルが `/System/Library/CoreServices/TextInputMenuAgent.app/Contents/MacOS/TextInputMenuAgent` と一致することを確認する。
2. 確認したプロセスを `kill -TERM <PID>` で終了する。macOS が自動で再起動しない場合は `launchctl kickstart "gui/$(id -u)/com.apple.TextInputMenuAgent"` で起動する。
3. 新しい PID での起動と、メニューバーに新しいアイコンが表示されることを確認する。確認のために入力ソースを切り替えた場合は元に戻す。
