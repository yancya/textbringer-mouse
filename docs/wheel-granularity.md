# ホイールの1イベントで何行動かすか

[親 issue #12](https://github.com/yancya/textbringer-mouse/issues/12) のページ単位という記述は実装前のものです。
[子 issue #16 の完了報告](https://github.com/yancya/textbringer-mouse/issues/16#issuecomment-4935874207) と [実装 67b6248](https://github.com/yancya/textbringer-mouse/commit/67b6248) を確認しました。
main の e166416 には設定も行移動も入っています。

**既定の3行を維持し、単位を「ホイール押下として処理した1イベントあたりのバッファ行数」とする**案です。
たとえば下向きのイベントが2件届けば、バッファ端や再描画による補正がない場合は計6行進みます。
細かく動かしたい人は既存の設定を 1 にできます。

## 端末から分かる量

[xterm の Wheel mice と SGR (1006)](https://invisible-island.net/xterm/ctlseqs/ctlseqs.html#h2-Mouse-Tracking) では、修飾なしの上と下をそれぞれボタンコード 64 と 65 で報告します。
たとえば座標 (10, 5) で下へ回すと、SGR 形式の報告は `ESC [ < 65 ; 10 ; 5 M` です（空白は説明用）。
ホイールの解放報告はありません。

[ncurses のマウス API](https://invisible-island.net/ncurses/man/curs_mouse.3x.html) では、アプリは `KEY_MOUSE` を受けて `getmouse` でボタン状態を読みます。
この経路では物理ノッチ数やトラックパッドの移動距離を復元できません。
短時間の2件が意図した連続操作かどうかも判別できないため、時間による間引きや独自の加速は見送ります。

## 現行の動作

[イベント処理](../lib/textbringer/mouse.rb) は入力を受けたウィンドウを動かします。
ホイールでは座標から別のウィンドウを選びません。

| 受信したビット | 正の整数 N を設定 | ページ単位 |
| --- | --- | --- |
| `BUTTON4_PRESSED`（上） | `forward_line(-N)` | `Commands.scroll_down` |
| `BUTTON5_PRESSED`（下） | `forward_line(N)` | `Commands.scroll_up` |

初期化時の `CONFIG[:mouse_wheel_scroll_lines] ||= 3` は、読み込み前の `nil` や `false` を 3 に変えます。
読み込み後は `nil`、`false`、0、負の整数でページ単位に戻ります。
[USAGE.md](../USAGE.md) では読み込み順に左右されない **0** をページ単位の設定例に推奨します。
文字列や小数は現行コードで安全に扱えるとは限らないため、設定例は整数に限ります。

Textbringer 28 の `Buffer#forward_line`（`buffer.rb:731`）は改行をたどり、バッファ端で止まります。
折り返しで画面上の5行を占める長い行も、移動量としては1行です。
下へ進んでカーソルが新しい表示先頭より前に残ると、プラグインがカーソルを先頭に移します。
逆に上へ戻ってカーソルが下端を越えると、再描画時の `Window#framer`（`window.rb:438,677`）が表示先頭を補正し、見かけの移動量が減ることがあります。

## 行数を変える前に確認すること

- **入力の有効化**　Textbringer 28 の `exe/txtb:29–37` は `Window.start` の中でプラグインとユーザー設定を読み込みます。
  ここで初めて本プラグインを読み込むと、main が `Window.start` に追加する `mousemask` 呼び出しはその起動に間に合いません。
- **移動との区別**　手元の curses 1.7.0（ncurses 6.0.20150808）では `BUTTON5_PRESSED` が未定義で、プラグインの代替値 `0x8000000` は `REPORT_MOUSE_POSITION` と一致しました。
  [テスト用キュー](../test/test_helper.rb) に移動ビットだけを1件入れて `handle_mouse_event` を呼ぶと、表示先頭が3行進みました。
  実端末がこの報告を送る条件は未確認です。

[ドラッグ選択の PR #21](https://github.com/yancya/textbringer-mouse/pull/21) が起動順とドラッグ中断後の誤判定を扱っています。
同じビットを一律に捨てると下スクロールも失うため、判定の変更はそちらで評価します。

## 検証結果と採用条件

Ruby 4.0.10、Textbringer 28 で `bundle exec rake test` を実行し、50件、65 assertions、失敗とエラーは各0件、既存の保留は7件でした。
[スクロール関連の6件](../test/textbringer/mouse/test_mouse_integration.rb) は8 assertions、保留なしです。
別プロセスのモックでも、既定の上下、設定 1 で下2件が計2行、読み込み後の 0 と `nil` で上下ともページ処理に入ることを確認しました。
これらは再描画後の画面や実機入力を検証していません。

挙動を変更する場合は先に設定上書き、連続入力、両方向のページ処理を回帰テストに加えます。
実機での採用判断には、次の記録を残します。

1. 端末名と版、入力機器、tmux の有無、curses の版、ボタン5と移動のビット値、対象コミットを記録する。
2. 行番号付きの短い行を十分に用意し、カーソルを画面中央に置く。上下の単発と連続操作で受信件数と再描画後の先頭行を照合する。既定で1件3行、設定 1 で1件1行、0 でページ移動を確認する。
3. 折り返し、バッファ両端、カーソルが下端にある場合を別に試す。ポインター移動だけで本文が流れないか、ドラッグ中断後に下方向だけ止まらないかも記録する。
4. 同一ビット環境と別ビット環境の結果を分け、実際に確認できた端末だけを USAGE.md に記載する。
