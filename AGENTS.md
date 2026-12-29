# TanuIME の開発手順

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
