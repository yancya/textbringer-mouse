# textbringer-mouse 開発メモ

- テストは `TERM=xterm-256color bundle exec rake test` で実行する。TERM が無いと curses の初期化で落ちる。
- txtb はプラグインと `~/.textbringer.rb` を `Window.start` のブロック内で、プラグイン、利用者設定の順に読み込む。`Window.start` を包むフックは実行時には通過済みで、読み込み時点では利用者の `CONFIG` も見えない。初期化は `Textbringer::Mouse.setup`、設定の反映は `Mouse.apply_config_changes`（`get_char` の先頭）で行う。
- macOS 標準の ncurses（マウス ABI v1）には `BUTTON5_PRESSED` が無く、補完値 `0x8000000` は `REPORT_MOUSE_POSITION` と同じ値になる。Linux の CI では別の値なので、テストに値の一致を仮定して書かない。
- 実機の端末なしで入力を確かめるには `tools/replay_mouse.rb`（ncurses 単体）と `tools/replay_drag.rb`（txtb を擬似端末で起動）を使う。どちらも従来形式（`ESC [ M`）のマウス入力だけを注入する。
- ドラッグ選択の設計と測定は `docs/design/drag-to-select.md` にある。
