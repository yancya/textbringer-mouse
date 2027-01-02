# リリース workflow（RubyGems Trusted Publishing）の設計メモ

issue #9 の下書き。調査日は 2027-01-02。

## 現状

- リリース手順は未整備。タグ、GitHub Release、rubygems.org 上の gem はいずれも存在しない。
- `lib/textbringer/mouse/version.rb` は `0.1.0`。`Rakefile` は `bundler/gem_tasks` を読み込んでおり、`rake release` が使える。
- CI（`ci.yml`）は Ruby 3.2 / 3.3 / 3.4 / 4.0 で `bundle exec rake test` を実行する。`TERM=xterm-256color` を与えないと curses の初期化で落ちる。
- main には ruleset（削除と non-fast-forward の禁止）だけが掛かっている。タグの保護はない。

## 兄弟 gem の実態

| repo | トリガー | 公開方法 | 直近の実行 |
| --- | --- | --- | --- |
| textbringer-auto-revert | `v*` タグ push と `workflow_dispatch` | `rubygems/release-gem@v1` | v0.5.0（2026-11-20）成功 |
| textbringer-tree-sitter | `v*` タグ push | `gem build` の後に `rubygems/release-gem@v1` | v3.2.0（2027-01-01）成功 |
| textbringer-plugin-generator | `v*` タグ push | 同上。GitHub Release は作らない | 実行履歴なし |

issue の指定どおり textbringer-auto-revert を写した。
ただしこの workflow には gem 名が現れないので、「差分は gem 名だけ」という受け入れ条件は文字どおりには満たせない。

## `release-gem` の挙動（auto-revert v0.5.0 のログで確認）

1. タグ push では detached HEAD で checkout される。
2. `bundle exec rake release` が `pkg/` に gem を作る。
3. タグが既にあるので `Tag v0.5.0 has already been created.` と出て、git の push は行わない。
4. OIDC で得た一時キーで rubygems.org に push する。
5. 続く `softprops/action-gh-release@v1` が GitHub Release を作る。

`rake release` が使う版は `version.rb` の値で、push したタグ名ではない。
タグが `v0.2.0` で `version.rb` が `0.1.0` なら、0.1.0 が公開され、`v0.1.0` タグも作られて push される。

## 兄弟との差分

| 差分 | 理由 | 外した場合 |
| --- | --- | --- |
| 冒頭コメント | issue の受け入れ条件 | 影響なし |
| テストに `TERM: xterm-256color` | `ci.yml` と同じ理由 | テストが落ち、公開まで進まない |
| `release-gem` に `owner: '67439'` | pending trusted publisher 経由の初回公開に必要と [release-gem の README](https://github.com/rubygems/release-gem#pushing-a-new-gem) にある | 初回の公開が認証で失敗する見込み |
| タグと `version.rb` の照合 | 上記の食い違いを公開前に止める | 食い違ったタグで意図しない版が公開される |
| Release の添付を `pkg/*.gem` に変更 | 兄弟は `*.gem` で、ログに `Pattern '*.gem' does not match any files.` と出て添付が空 | Release に gem が付かない。公開には影響なし |

67439 は rubygems.org の公開 API（`/api/v1/gems/textbringer-auto-revert/owners.json`）で得た `yancya` の ID。
秘密情報ではない。
Pending Trusted Publishers のページに表示される ID と同じかを、登録時（#10）に確認する。

## 残した既知の癖

- `workflow_dispatch` を main で実行すると、`rake release` がタグを作って push し、gem を公開する。その後 `action-gh-release` がタグ ref でないために失敗する。gem は公開済みなのに実行結果は失敗になる。タグ push を正規の経路とする。
- `softprops/action-gh-release@v1` は古い。actionlint は「runner が古い」と警告し、兄弟のログにも Node.js 20 の非推奨警告が出ている。2027-01-01 の tree-sitter の実行では動いた。
- `bundler-cache: true` の後の `bundle install` は重複だが、兄弟に合わせて残した。

## リリース手順（#10 の完了後）

1. rubygems.org の Pending Trusted Publishers に登録する。repository は `yancya/textbringer-mouse`、workflow は `release.yml`、environment は空。
2. `version.rb` が公開したい版になっている main の commit に `v<版>` のタグを打って push する。
3. Actions の実行結果と rubygems.org、GitHub Release を確認する。

## merge しただけでは何も起きない

トリガーはタグ push と手動実行だけで、main への push や PR では起動しない。
Trusted Publisher が未登録の間は、起動しても `release-gem` 内の認証情報の取得（`rake release` より前の step）で失敗する見込みで、タグの作成にも公開にも進まない。
この失敗の経路は実行して確かめてはいない。
