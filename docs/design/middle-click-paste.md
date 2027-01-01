# 中クリックしても貼り付かない場合と M-y

[親 issue #12](https://github.com/yancya/textbringer-mouse/issues/12) の一覧では中クリック貼り付けが残って見える。
実際には [子 issue #18](https://github.com/yancya/textbringer-mouse/issues/18) が [342f662](https://github.com/yancya/textbringer-mouse/commit/342f662) で実装し、main の e166416 に入っている。
ただし #18 の完了報告は、実機での確認を未実施としている。
そこで main の実装を、端末と ncurses が渡す入力、Textbringer 28 のヤンクの実装と突き合わせた。

突き合わせると、貼り付かない操作が2つ、#18 の受け入れ条件を満たさない点が1つ見つかった。
このブランチはその3点を直す。
クリップボードとの連携は挙動の方針が変わるので、実装せず判断材料だけを残す。

## 端末と ncurses が渡す中ボタンの入力

[xterm の Mouse Tracking](https://invisible-island.net/xterm/ctlseqs/ctlseqs.html#h2-Mouse-Tracking) は、通常の追跡（1000）でのボタンコードを「0=MB1 pressed, 1=MB2 pressed, 2=MB3 pressed, and 3=release」と定める。
中ボタンは押下がコード 1 で、従来形式の解放はどのボタンでもコード 3 になる。
SGR 形式（1006）は末尾の文字を押下で M、解放で m に変え、解放でもボタン番号を残す。

[ncurses の mouseinterval](https://invisible-island.net/ncurses/man/curs_mouse.3x.html) は、押下と解放を1件のクリックにまとめる上限時間を決める。
既定は 1/6 秒で、0 にするとまとめなくなる。
同じ文書は、この時間を超えて離れた押下と解放を、アプリが「long press」と解釈してよいとも書いている。

main の処理は `BUTTON2_CLICKED` だけを中クリックとして扱う。
押してから離すまでが 1/6 秒を超えた場合に何が届くかは、文書からは「まとめない」としか読めない。

## 擬似端末で測った bstate

擬似端末から従来形式の入力を ncurses に注入し、`getmouse` が返す値を記録した。
macOS、Ruby 4.0.10、curses 1.7.0、ncurses 6.0.20150808、TERM=xterm-256color で各条件を1回ずつ実行した。

| 注入した操作 | mouseinterval 既定 | mouseinterval(0) |
|---|---|---|
| 30 ms で離す | `BUTTON2_CLICKED` (0x100) | `PRESSED` → `RELEASED` |
| 300 ms 押し続けて離す | `BUTTON2_PRESSED` (0x80) → `BUTTON2_RELEASED` (0x40) | `PRESSED` → `RELEASED` |
| 30 ms のクリックを 40 ms 間隔で2回 | `BUTTON2_DOUBLE_CLICKED` (0x200) | `PRESSED` → `RELEASED` が2組 |
| Shift を押しながら 30 ms で離す | `BUTTON2_CLICKED` と `BUTTON_SHIFT` (0x02000100) | `PRESSED` → `RELEASED`、各 `BUTTON_SHIFT` 付き |

既定の設定では、少し長く押しただけで `BUTTON2_CLICKED` が届かなくなる。
素早い2連打も `BUTTON2_DOUBLE_CLICKED` の1件になり、`BUTTON2_CLICKED` は届かない。
main はどちらも読み捨てるので、利用者からは「中クリックしたのに何も起きない」と見える。

再現にはリポジトリ直下で次を実行する。

```sh
bundle exec ruby tools/replay_middle_click.rb      # 既定
bundle exec ruby tools/replay_middle_click.rb 0    # mouseinterval(0)
```

注入したのは従来形式だけである。
実機の端末がこの時間配分で送るか、SGR 形式でも同じ値になるかは、この測定では分からない。

## 中クリックのあとの M-y

#18 の受け入れ条件は、中クリックで貼ったあとに M-y でキルリングを巡回できることを求めている。
Textbringer 28 の `yank_pop` は、直前のコマンドが `:yank` でなければ「Previous command was not a yank」で失敗する（`commands/buffers.rb:214`）。
直前のコマンドは `Controller#command_loop` がコマンドの実行後に記録する（`controller.rb:84`）。

マウスの処理は `Window#get_char` の中で完結し、コマンドループを通らない。
main は `Commands.yank` を直接呼ぶだけなので、記録は `:yank` にならない。
擬似端末で txtb 28 を起動して確かめると、main では中クリックのあとの M-y で本文が変わらなかった（後述の表の2行目）。

## このブランチで変えたこと

| 入力 | main (e166416) | このブランチ |
|---|---|---|
| `BUTTON2_CLICKED` | クリック位置に移動してヤンク | 同じ。成功したら直前のコマンドを `:yank` と記録する |
| `BUTTON2_PRESSED` → 同じセルで `BUTTON2_RELEASED` | 何もしない | 解放の時点で1回ヤンク |
| `BUTTON2_PRESSED` → 別のセルで `BUTTON2_RELEASED` | 何もしない | 何もしない（point も動かさない） |
| 押下のない `BUTTON2_RELEASED` | 何もしない | 何もしない |
| `BUTTON2_DOUBLE_CLICKED`、`BUTTON2_TRIPLE_CLICKED` | 何もしない | 1回だけヤンク |
| キルリングが空、読み取り専用バッファ | point だけ移動 | 同じ。直前のコマンドは記録しない |

押下位置は、次に届くマウスイベント1件にだけ有効にした。
押下と解放のあいだにホイールや別のボタン、キー入力が挟まると、解放が届いても貼り付けない。
貼り付けは本文を書き換えるので、対にならない解放では動かさないほうを選んだ。

記録した `:yank` は、次のマウスイベントの先頭で取り消される。
[73445f7](https://github.com/yancya/textbringer-mouse/commit/73445f7) が入れた既存の処理で、中クリックのあとに別の場所をクリックしてから M-y を押しても、離れた本文は置き換わらない。

連打を1回の貼り付けにしたのは、届くイベントが1件だからである。
Emacs は2連打で2回貼るが、ここで回数分貼ると、1回目が効かなかったと思って押し直した利用者に2つ入る。
回数分貼る挙動にしたい場合は、`handle_mouse_event` の1か所で変えられる。

## 擬似端末での通し確認

txtb 28 を擬似端末で起動し、キルリングに OLDER、NEW の順で積んでから中ボタンの入力を注入した。
各1回の実行結果は次のとおり。

| 操作 | main (e166416) | このブランチ |
|---|---|---|
| 1行目の6桁目を 30 ms で離す | `hello NEWworld foo` | 同じ |
| 1行目の先頭を 30 ms で離し、続けて M-y | `NEWhello NEWworld foo`（置き換わらない） | `OLDERhello NEWworld foo` |
| 2行目の先頭で 300 ms 押して離す | 変化なし | `OLDERsecond line here` |
| 3行目の先頭を 40 ms 間隔で2連打 | 変化なし | `OLDERthird` |
| 4行目の先頭で押し、3桁右で離す | 変化なし | 変化なし |

```sh
bundle exec ruby tools/replay_middle_paste.rb
```

この再生は HOME を一時ディレクトリに向け、M-y をキルリングだけを使う `yank_pop` に割り当て直す。
利用者の設定とシステムのクリップボードには触れない。
main の `Window.start` フックは設定ファイルから読み込んだ時点では働かないので（[#21](https://github.com/yancya/textbringer-mouse/pull/21) が扱う）、再生用の設定の中で `mousemask` を直接呼んでいる。

## 判断が要る点

### C-y とそろえてクリップボードを読むか

Textbringer 28 は、クリップボードが使える環境で C-y を `clipboard_yank` に割り当て直す（`commands/clipboard.rb:17`）。
このコマンドは、クリップボードの内容がキルリングの先頭と違えば先にキルリングへ積んでから貼る。
中クリックは `Commands.yank` を呼ぶので、キルリングしか見ない。

この差は、別のアプリでコピーした直後に現れる。
C-y はコピーした文字列を貼り、中クリックは Textbringer で最後にキルした古い文字列を貼る。
#18 が「キルリングから貼る」と決めたのは X11 のプライマリセレクションとの対比であり、C-y との差は検討されていない。

推奨は、`Commands::CLIPBOARD_AVAILABLE` が真なら `clipboard_yank` を、偽なら `yank` を呼ぶ形にそろえることである。
貼り付ける内容がキーボードとマウスで変わらなくなる。
このブランチでは実装していない。
テストが実際のクリップボードを読むことになり、差し替えの仕組みを先に決める必要があるためである。

### 解放した位置と押した位置のどちらに貼るか

このブランチは、押下と解放が同じセルのときだけ貼る。
xterm 自身の貼り付けは解放の位置で行うので、別のセルで離しても解放位置に貼る案もある。
ドラッグ選択の [#21](https://github.com/yancya/textbringer-mouse/pull/21) も、中ボタンは同じセルでの押下と解放だけを扱う設計なので、同じセルに限るほうを推奨する。

## 端末が中クリックをアプリに渡すか

各端末の公式文書から読み取れる範囲を表にした。
どの端末も実機では確認していない。

| 端末 | 文書の記述 |
|---|---|
| xterm | マウス追跡が有効なら押下をコード 1 で報告する |
| iTerm2 | 「Report mouse clicks & drags」が無効だと、ボタンは報告されず既定の動作をする。マウス報告は Option を押しているあいだ一時的に無効になる（[Profiles > Terminal](https://iterm2.com/documentation-preferences-profiles-terminal.html)） |
| WezTerm | マウス追跡が有効なあいだ、イベントは端末側の割り当てと照合されずアプリに渡る。Shift を押すと端末側で処理する（[Mouse Binding](https://wezterm.org/config/mouse.html)） |
| kitty | 中ボタンでの貼り付けは、アプリがマウスを要求していないとき（ungrabbed）だけに割り当てられている。Shift と中ボタンは要求中でも端末側で貼る（[Mouse actions](https://sw.kovidgoyal.net/kitty/conf/)） |
| Ghostty | `mouse-reporting` が真（既定）なら、要求したアプリにマウスイベントを渡す（[Config Reference](https://ghostty.org/docs/config/reference)） |
| Terminal.app、tmux | 読んだ範囲に記述が見つからなかった |

USAGE.md は「iTerm2 はデフォルトで中クリックを横取りする」と書いていた。
iTerm2 の文書は既定の中クリックの動作を述べておらず、この記述を裏づける箇所は見つからなかった。
このブランチでは、文書で確認できた内容（報告の設定と、修飾キーでの一時的な無効化）に書き換えた。

Shift や Option を押しながらの中クリックは、端末側の貼り付けになる場合がある。
その文字列はキー入力として届くので、プラグインは関与しない。

## 残っている制約

- **起動時の有効化**。txtb がプラグインとして読み込む経路では、main の `mousemask` 呼び出しが間に合わない。中クリックに限らずマウス全体が届かず、[#21](https://github.com/yancya/textbringer-mouse/pull/21) が修正を含む。
- **#21 との重なり**。#21 は `handle_mouse_event` を書き換え、ドラッグ有効時は `mouseinterval(0)` にして中ボタンの押下と解放を自前で対にする。このブランチと同じ行を触るので、後から入れる側で競合の解消が要る。ドラッグ無効時は ncurses の判定を残す設計なので、このブランチの変更は無効時の経路に必要である。
- **失敗時の表示**。キルリングが空のときと読み取り専用バッファでは、point だけが動いて何も表示されない。#18 は「message/beep」を挙げていたが、main もこのブランチも表示しない。
- **ミニバッファ入力中**。入力中に本文のウィンドウを中クリックすると、左クリックと同じくフォーカスが本文に移り、そこへ貼る。エコーエリア上の中クリックは無視する。
- **キーボードマクロ**。マウス操作は記録されない。

## 検証結果と実機で確かめること

Ruby 4.0.10、Textbringer 28 で `TERM=xterm-256color bundle exec rake test` を実行し、61件、84 assertions、失敗とエラーは各0件、既存の保留は7件だった。
中クリックのテストは4件から15件に増えた。
追加した11件のテストだけを main の実装に当てると、5件が失敗する（M-y、同じセルでの押下と解放、その Shift 付き、解放が2回届く場合、連打）。
残りの6件は、貼り付けない場合の挙動を固定するもので、main でも通る。
キー入力での取り消しを実装から外すと、対応するテスト1件が失敗することも確かめた。

### 保留7件の内訳

保留の7件は、すべて `test/textbringer/mouse/test_mouse_integration.rb` の `TestMouseIntegration` にある。
`TESTOPTS="--verbose=verbose"` を付けて実行し、保留として報告されたテスト名と行を読み取った。
どれも本体が `pend` の1行だけで、環境を見ずに必ず保留になる。
そのため Ruby の版や Textbringer の版によらず、CI の4ジョブでも同じ7件になる。
このファイルはこのブランチで変更しておらず、main でも同じ7件が保留である。
`pend` は 2026-01-26 のコミット 4bdc15d と 9de4886 で入った。

| テスト | 行 | 保留の理由（`pend` の文言） | 同じ挙動を確かめている既存のテスト |
|---|---|---|---|
| `test_handle_mouse_click_moves_cursor` | 41 | Requires full Window/Buffer initialization | `test_click_after_yank_prevents_yank_pop_from_deleting_other_text` が左クリックで point が動くことを確かめている |
| `test_handle_mouse_click_with_button1_pressed` | 45 | 同上 | なし |
| `test_handle_mouse_click_with_button1_released` | 49 | 同上 | なし |
| `test_handle_mouse_click_on_second_line` | 136 | 同上 | 上と同じテストが2行目（y: 1）のクリックを使っている |
| `test_handle_mouse_click_switches_window_focus` | 140 | 同上 | `TestModeLineClick` がモードラインのクリックでの切り替えを確かめている。本文のクリックでの切り替えは、なし |
| `test_handle_mouse_click_outside_windows` | 144 | 同上 | なし |
| `test_mousemask_initialization` | 150 | Requires Window.start to be called | なし |

中クリックを扱うテストは7件に含まれない。
中クリックのテスト15件は `test_middle_click.rb` にあり、すべて実行されて通っている。
したがって保留7件は、このブランチの変更の検証を弱めていない。

保留の理由になっている Window と Buffer の初期化は、現在の `test_helper.rb` のモックで足りている。
`TestModeLineClick` と `TestMiddleClick` が同じモックで `handle_mouse_event` を呼んでいるからである。
最初の6件のうち、既存のテストが確かめていない4つの挙動（`BUTTON1_PRESSED` だけ、`BUTTON1_RELEASED` だけ、ウィンドウ外、本文のクリックでのフォーカス切り替え）は、このモックで試し書きして通ることを確かめた。
残る2件は既存のテストが同じ挙動を通している。
したがって最初の6件は、今なら実際のテストに書き直せる。
試し書きはこのブランチに入れていない。
`test_mousemask_initialization` は `Window.start` の差し替えが要り、#21 が `mousemask` の呼び出し箇所を変えるので、#21 の後に書くのがよい。
このブランチでは7件に手を入れていない。

モックと擬似端末の再生は、実機の端末が中クリックを送るかどうかを検証していない。
採用の前に、中クリックを渡す端末1種類以上で次を確かめ、確認できた端末だけを USAGE.md に載せる。

1. 端末名と版、tmux の有無、対象コミットを記録する。
2. 文字列を2つキルし、本文の途中を中クリックする。新しいほうが入り、続けて M-y で古いほうに置き換わる。
3. 中ボタンを半秒ほど押してから離す。1回だけ貼り付く。
4. 素早く2連打する。1回だけ貼り付く。
5. 押したまま別のセルへ動かして離す。何も起きない。
6. モードラインとエコーエリアを中クリックする。何も貼り付かない。
