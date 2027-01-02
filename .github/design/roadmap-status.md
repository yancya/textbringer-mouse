# ロードマップ #4 現状整理・残件と実行順序メモ

[Roadmap #4](https://github.com/yancya/textbringer-mouse/issues/4)（最終スナップショット: 2026-07-10）について、2027-01-02 時点の `main`（`7e1dcf0`）・全 issue・全 PR（#20〜#25）を読み取り専用で照合した現状整理メモ。

リリース実施・Trusted Publisher 登録・マージ・issue 更新は行っていない。

## 要点（#4 の前提と実態のズレ）

1. **M1（#2: リポジトリ整備 + CI）は完了済み**。ただし `compatibility-check.yml` は 60 日非稼働ルールで `disabled_inactivity` になっている（最終実行: 2026-10-05、成功）。
2. **M2（#3: 0.1.0 初回公開）は未完了だが、M3（#12）の実装が先に `main` へ入っている**。`version.rb` は `0.1.0` のまま RubyGems 未公開（HTTP 404、タグ・Release なし）だが、`main` には既に `#13`・`#16`・`#17`・`#18` と `fix/mouse-invalidate-yank`（`73445f7`）・PR #23（`7e1dcf0`）が取り込まれている。
3. **`main` には `txtb` 起動時に `mousemask` が呼ばれない既存バグがある**。PR #21 の調査で判明し、PR #22 / #23 / #24 でも共通前提として言及されている（`txtb` は `Window.start` のブロック内でプラグインを読み込むため、`main` の `Window.start` フックは通過済み）。この修正は現在 PR #21 に同居しており、未修正のまま `#10` の 0.1.0 実機スモークテストを行うとマウス全体が反応しない見込み。
4. **`textbringer-mouse.gemspec` に 2 点のリリース前確認事項がある**。
   - `#8` からの持ち越し（`#11` に記載）である `spec.description` のコピペ誤り（`"with syntax highlighting"`）が未修正。
   - `spec.files` の除外リストは `.github/` を含む一方、`docs/`・`tools/`・`AGENTS.md` を含まない。PR #20 / #21 / #22 / #24 をマージした後に gem をビルドすると、設計メモやプローブ用スクリプトが `.gem` に同梱される。
5. **PR #21（`#15`）は GitHub Actions の CI が一度も走っていない**。ベースブランチが `design/14-mouse-motion` であり、`.github/workflows/ci.yml` の `pull_request` トリガーは `branches: [main]` のみのため。Linux（`BUTTON5_PRESSED != REPORT_MOUSE_POSITION` の ncurses ABI v2）では未検証。
6. **実機ターミナルでの目視確認が全般的に未完了**。`#13`・`#16`・`#17`・`#18` の実装と PR #20 / #21 / #22 / #23 / #24 のいずれも、自動テスト・モック・PTY 再生までで、実機ターミナル確認が残っている。

## マイルストーン別の現状照合

### M1 — Repo hygiene + CI（親: #2 CLOSED）

| Issue | 状態 | #4 の記載との差分・現状 |
| --- | --- | --- |
| #1 | CLOSED | `9de4886` で同期済み |
| #5 | CLOSED | `da10ec3` で `test.txt` 削除・`.gitignore` 整備済み（#4 では「pending close」のまま） |
| #6 | CLOSED | `2b88867` / `0e5adc3` で `ci.yml` 追加・バッジ差し替え済み（#4 は未チェックのまま）。`main` 最新 CI（Ruby 3.2〜4.0）成功 |
| #7 | CLOSED | `927cca4` で `compatibility-check.yml` 追加済み（#4 は未チェックのまま）。ただし GitHub Actions 上では `disabled_inactivity`（最終実行 2026-10-05 成功） |

補足: `README.md` と `USAGE.md` には旧テスト件数（`31 tests, 80.6%`）や削除済みの `test.txt` への言及が残っている。

### M2 — First RubyGems release 0.1.0（親: #3 OPEN）

| Issue | 状態 | 関連 PR / コミット | 現状と残件 |
| --- | --- | --- | --- |
| #8 | CLOSED | `6026027` | URL 修正・ローカルビルド確認済み。`spec.description`（`"with syntax highlighting"`）の 1 行修正のみ `#11` へ持ち越し |
| #9 | OPEN | **PR #25**（Draft、`t3/trusted-publishing-workflow` → `main`、HEAD `6422226`、CI 4/4 成功、behind 0） | `.github/workflows/release.yml` と `.github/design/release-workflow.md` を追加。判定は「条件付き採用可」。残判断: (1) 兄弟 `textbringer-auto-revert` との 4 差分（`TERM: xterm-256color`、`owner: '67439'`、タグと `version.rb` の照合、`pkg/*.gem` 添付）の採否、(2) `owner: '67439'` と rubygems.org Pending Trusted Publishers 画面表示 ID の一致確認、(3) `workflow_dispatch` の存置可否、(4) `softprops/action-gh-release@v1` 据え置き可否。`main` マージだけでは起動しない |
| #10 | OPEN | なし（メンテナ作業） | (1) rubygems.org の Pending Trusted Publishers に `yancya/textbringer-mouse` / `release.yml` / environment 空で登録し、ID を確認。(2) 実機端末でのローカル gem ビルド・インストール・`txtb` スモークテスト。なお `#10` 本文の「drag to select」は 0.1.0 時点では未実装、`main` には起動時 `mousemask` バグが残存 |
| #11 | OPEN | なし（リリース実施） | `#9`・`#10`・`spec.description` 修正の完了待ち。`v0.1.0` タグ push → Actions 成功確認 → `gem install textbringer-mouse` 疎通・rubygems.org 表示確認・README 確認 |

### M3 — Mouse UX 0.2.0（親: #12 OPEN）

| Issue | 状態 | `main` への反映 | 関連 PR（HEAD / 状態 / CI） | 現状と残件 |
| --- | --- | --- | --- | --- |
| #13 | CLOSED | 済（`217bae3`, `5c8415a`） | なし | 折り返し行の `screen_to_buffer_pos` 修正・自動テスト済。実機確認のみ未実施 |
| #14 | OPEN | 未 | **PR #20**（Draft、`design/14-mouse-motion` → `main`、`e6c9828`、CI 4/4 成功、behind 2） | `docs/design/drag-to-select.md`・`tools/mouse_probe.rb`・`tools/replay_mouse.rb` を追加。PTY で押下欠落（既定・50 ms で欠落、0 ms で保持）を実測済み。**残件**: 実機 5 環境（Terminal.app / iTerm2 / WezTerm / Ghostty / tmux）のプローブ実行・記録表記入・メンテナ合意 |
| #15 | OPEN | 未 | **PR #21**（Draft、`feat/15-drag-to-select` → `design/14-mouse-motion`、`72c2c50`、**CI 未実行**） | `CONFIG[:mouse_drag_select]`（既定 `false`）での試作実装、`txtb` 起動時 `Mouse.setup` 修正、`72c2c50` の中断後解放待ち修正、`AGENTS.md`・`tools/replay_drag.rb` を含む。ローカル macOS Ruby 4.0.10 で 108 件成功（保留 7・省略 1）。**残件**: (1) `#14` の実機確認・合意、(2) PR #24 との競合解消（`lib/textbringer/mouse.rb`・`USAGE.md`・起動初期化テスト）、(3) ベースを `main` に切り替えて Linux CI（ABI v2）を実行、(4) 判断点 4 件（実機確認前のマージ可否、ABI v1 で解放欠落時に下スクロールが一時停止する挙動、中・右の中断時番号保持、回帰テスト 7 件追加）、(5) 実機 2 端末以上での目視確認 |
| #16 | CLOSED | 済（`67b6248`） | **PR #22**（Draft、`t3/wheel-granularity-design` → `main`、`70eb2ea`、CI 4/4 成功、behind 2） | 実装済み。PR #22 は `docs/wheel-granularity.md` のみの設計メモ（既定 3 バッファ行維持、ページ移動は `0` 推奨、`BUTTON5_PRESSED` 衝突は PR #21 で評価）。残件: 実機での入力・再描画確認 |
| #17 | CLOSED | 済（`180d9f3`, `b06b80c`） | **PR #23**（**MERGED** `7e1dcf0`、`.github/design/mode-line-click.md`） | 実装・設計整理ともに `main` 完了。追加実装は見送り。モードライン押下→本文解放の読み捨ては PR #21 のドラッグ有効経路に既に組み込まれている（`handle_button1_press` で `window: nil` の `Press` を記録）。残件: 実機確認のみ |
| #18 | CLOSED | 済（`342f662`） | **PR #24**（Draft、`t3/middle-click-paste-design` → `main`、`b4b5434`、CI 4/4 成功、behind 2） | `main` 実装の 3 不具合（中クリック直後の `M-y` 失敗、1/6 秒超の長押し無反応、2/3 連打無反応）を修正し、既存 pending 7 件中 5 件を本実装（保留 7→2）。`docs/design/middle-click-paste.md`・`tools/replay_middle_*.rb`・`USAGE.md` 更新あり。残判断: `C-y`（`clipboard_yank`）との整合（推奨: 後続で揃える）、連打 1 回・別セル解放不貼付・iTerm2 記述、**PR #21 より先にマージ**。残件: 中クリック転送端末 1 種以上での実機確認 |

補足: `main` には上記以外に `73445f7` / `e166416`（マウス操作で `last_command == :yank` を無効化する修正）が入っている。

### M4 — Release 0.2.0（#19 OPEN）

- `#12` の全サブタスク完了（`#14`・`#15` および未マージの補完 PR #22 / #24 の採否確定）と M2（`#3` / 0.1.0 によるパイプライン実証）に依存。
- `version.rb` を `0.2.0` に上げ、`README.md` / `USAGE.md` の最新化（実機確認済み端末リスト、古いテスト件数・`test.txt` 記述の掃除）、`gemspec` 同梱物確認を経て `v0.2.0` を公開する。

## PR 間の依存・競合マップ

| PR | 対象 | 変更種別 | 競合・依存関係 |
| --- | --- | --- | --- |
| PR #25 | #9 | `.github/workflows/release.yml` + `.github/design/` | 他 PR と競合なし。`.gem` に同梱されない。`main` マージ単独では発火しない |
| PR #24 | #12, #18 | `lib/textbringer/mouse.rb`, `test/`, `USAGE.md`, `docs/`, `tools/` | **PR #21 と競合**（`handle_mouse_event`、`USAGE.md`、起動時 `mousemask` テスト）。差分が小さくドラッグ無効経路にも必要なため、**PR #21 より先に入れる**のが安全 |
| PR #22 | #12, #16 | `docs/wheel-granularity.md` のみ | 他 PR と競合なし（ただし `gemspec` 未変更だと `.gem` に同梱される） |
| PR #20 | #14 | `docs/design/drag-to-select.md`, `tools/` | PR #21 のベースブランチ。PR #21 より先（または統合して）マージする |
| PR #21 | #15 | `lib/textbringer/mouse.rb`, `test/`, `USAGE.md`, `docs/`, `tools/`, `AGENTS.md` | PR #20 に積み上げ中。PR #24 と競合。**`txtb` 起動時 `mousemask` 修正を内包**しており、0.1.0 公開前に当該修正だけ切り出すかが分岐点 |

## 推奨する実行順序

リリース経路の早期実証（M2: 0.1.0）と、実機確認を要するドラッグ選択（M3: #14/#15 → 0.2.0）を分離し、競合と手戻りを最小化する順序。

### フェーズ 1: 0.1.0 リリース前準備（コード・workflow、外部公開なし）

1. **PR #25（`#9`）の判断・マージ**
   - 兄弟との 4 差分、`owner: '67439'`（`#10` 登録時に再確認）、`workflow_dispatch` 存置、`action-gh-release@v1` 据え置きを判断して `main` へマージする。
2. **0.1.0 前準備の小 PR を `main` へ入れる（推奨）**
   - `textbringer-mouse.gemspec`: `spec.description` の `"with syntax highlighting"` を修正（`#11` の持ち越し）。
   - `textbringer-mouse.gemspec`: `spec.files` の除外対象に `docs/`・`tools/`・`AGENTS.md` を追加（後続 PR マージ後も `.gem` を清潔に保つ）。
   - `lib/textbringer/mouse.rb`: PR #21 に含まれる `txtb` 起動時 `mousemask` 修正（`Window.class_variable_get(:@@started)` 時に `mousemask` を即時適用する最小差分）のみ先行切り出し。
   - ※ 先に実機で現在の `main` の `txtb` 起動挙動を確かめ、実際にマウスが無効であることを確認してから切り出す順序でもよい。

### フェーズ 2: 0.1.0 初回公開（メンテナ作業 `#10` → `#11` → `#3` クローズ）

3. **`#10` メンテナ作業**
   - rubygems.org で Pending Trusted Publisher（`yancya/textbringer-mouse`、`release.yml`、environment 空）を登録し、画面の ID が `67439` と一致することを確認する（異なれば `release.yml` を 1 行修正）。
   - 実機ターミナルでローカル `gem build` → `gem install` → `txtb` 起動のスモークテストを実施する（この確認で `main` に既に入っている `#13`・`#16`・`#17`・`#18` の基本動作も同時に初確認できる）。
4. **`#11` 0.1.0 リリース実施・検証**
   - `v0.1.0` タグを打って push し、GitHub Actions（Trusted Publishing / OIDC）と GitHub Release の成功を確認する。
   - クリーン環境で `gem install textbringer-mouse` が `0.1.0` を取得できること、rubygems.org のメタデータ・説明文が正しいことを確認し、`#9`・`#10`・`#11`・`#3` をクローズする。

### フェーズ 3: 0.2.0 向け補完 PR 群の取り込み（PR #24 → PR #22）

5. **PR #24（`#12` / `#18` 中クリック修正 + pending 5 件解消）**
   - `main` の最新へリベースし、中クリックを転送する実機端末 1 種以上で確認したうえで **PR #21 より先に** マージする。
   - `C-y`（`clipboard_yank`）との統一は別 PR / 後続課題として扱う（PR #24 の推奨どおり）。
6. **PR #22（`#12` / `#16` ホイール粒度設計メモ）**
   - 実機でスクロールの入力と再描画を確認し、`USAGE.md` の記載方針を確定してマージする（設計メモのみのため競合なし）。

### フェーズ 4: ドラッグ選択の完了（`#14` PR #20 → `#15` PR #21）

7. **PR #20（`#14` 実機プローブと設計合意）**
   - `tools/mouse_probe.rb` を実機端末（Terminal.app / iTerm2 / WezTerm / Ghostty / tmux）で実行して `docs/design/drag-to-select.md` の測定表を埋め、方針合意のうえマージして `#14` をクローズする。
8. **PR #21（`#15` ドラッグ選択の実装）**
   - `main`（PR #24・PR #20・起動修正の反映後）へリベースして競合を解消し、**ベースブランチを `main` に変更して GitHub Actions CI（Linux Ruby 3.2〜4.0 / ABI v2）を実行**する。
   - PR #21 の残判断（ABI v1 での解放欠落時の下スクロール停止、中・右の中断番号保持、回帰テスト 7 件追加、0.2.0 で `CONFIG[:mouse_drag_select]` を既定 `false` のまま出すか `true` にするか）を確定し、実機 2 端末以上で確認してマージ・`#15` クローズ。

### フェーズ 5: 0.2.0 リリースと後片付け（`#19` → `#12` → `#4` クローズ）

9. **`#19` 0.2.0 リリース準備・公開**
   - `lib/textbringer/mouse/version.rb` を `0.2.0` へ更新。
   - `README.md`・`USAGE.md` の機能一覧・実機確認済み端末リストを更新し、古い記載（`test.txt`、`31 tests / 80.6%`）を整理する。
   - `gem build` で同梱ファイルに `docs/`・`tools/`・`AGENTS.md`・一時ファイルが混入しないことを確認し、`v0.2.0` タグで公開・検証する。
   - `#19`・`#12`・`#4` をクローズする。
10. **運用メモ（任意・時期問わず）**
    - `#4` の本文（またはコメント）を現状版へ同期する。
    - `disabled_inactivity` 中の `compatibility-check.yml` を必要なら GitHub Actions 上で再有効化する。

## 検証したこと（2027-01-02、読み取り専用）

- GitHub Issues `#1`〜`#19` の状態・本文・コメントを全件照合（`gh issue list` / `gh issue view`）。
- Pull Requests `#20`〜`#25` の本文・diff・チェック状態・ベースブランチ・最新コミットを照合（`pull_request_list` / `pull_request_read` / `git diff --stat` / `git show`）。
- `origin/main`（`7e1dcf0`）で `TERM=xterm-256color bundle exec rake test` を実行（Ruby 4.1.0: 50 tests, 65 assertions, 0 failures, 0 errors, 7 pendings）。
- `textbringer-mouse.gemspec` を読み込み、`spec.files`（13 ファイル、`docs/`・`tools/`・`AGENTS.md` 未除外）と `spec.description`（`"with syntax highlighting"` 残存）を確認。
- `gh workflow list --all` で `Compatibility Check` が `disabled_inactivity`（最終実行 2026-10-05）、`release.yml` 未登録を確認。
- `gh run list --branch feat/15-drag-to-select` が空（`[]`）で、PR #21 に CI 実行履歴がないことを確認。
- `git ls-remote --tags origin`・`gh release list`・`https://rubygems.org/api/v1/gems/textbringer-mouse.json`（HTTP 404）で未タグ・未リリースを確認。
- **未検証**: 実機ターミナルでの操作確認、`release.yml` の実行、rubygems.org の Pending Trusted Publishers 画面確認、PR #21 の Linux CI 実行。
