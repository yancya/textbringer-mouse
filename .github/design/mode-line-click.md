# モードラインをクリックしたときのフォーカス

[Mouse UX 0.2.0 の項目5](https://github.com/yancya/textbringer-mouse/issues/12) は [#17](https://github.com/yancya/textbringer-mouse/issues/17#issuecomment-4935988755) で実装済み（180d9f3）。
[USAGE.md](../../USAGE.md#マウスクリック) の仕様を維持し、追加実装は見送る。
残る判断は、モードラインで押して本文で離したときの扱いに限られる。

## 「カーソル位置は移動しない」の意味

上段と下段に同じバッファを開き、上段の point を 3、下段を 6 とする。
下段を選択中に上段のモードラインの右端をクリックすると、上段の 3 に戻る。
クリックした列にも、下段の 6 にも移動しない。

Textbringer の [Window.current=](https://github.com/shugo/textbringer/blob/6adcfcc5451266b7a4d70c31153394a7c26a7dc4/lib/textbringer/window.rb#L51-L59) は元のウィンドウの point を保存し、切り替え先の point を復元する。
したがってテストでは切り替え先の保存位置と比較する。
現在のウィンドウを再度クリックした場合だけ、操作前後の point を直接比較できる。

## 画面座標から操作を決めるまで

[xterm の SGR 1006](https://invisible-island.net/xterm/ctlseqs/ctlseqs.html#h2-Mouse-Tracking) はボタンと座標を送り、押下と解放を末尾の M と m で区別する。
[ncurses](https://invisible-island.net/ncurses/man/curs_mouse.3x.html) は押下と解放の間隔に応じてクリックを認識する。
プラグインが読むのは KEY_MOUSE に続く getmouse の画面座標と bstate で、端末の生データを再変換する必要はない。

[現行コード](https://github.com/yancya/textbringer-mouse/blob/e166416efd1fc0d555b201d5152e20f290560085/lib/textbringer/mouse.rb#L39-L259) の window_at はウィンドウ矩形の右端と下端を含まない半開区間で検索し、エコーエリアと領域外を除く。
高さ 12、開始行 0 なら本文は 0〜10 行目、[モードライン](https://github.com/shugo/textbringer/blob/6adcfcc5451266b7a4d70c31153394a7c26a7dc4/lib/textbringer/window.rb#L667-L672) は 11 行目、下段は 12 行目から始まる。
#17 で候補に挙がった専用の判定メソッドはない。
各ハンドラが先に対象を選び、screen_to_buffer_pos が相対行 >= lines - 1 で nil を返す順序が重要になる。

| 受け取ったイベント | モードライン上での処理 |
| --- | --- |
| 左の PRESSED、RELEASED、CLICKED | それぞれ独立に対象を選び、本文への移動を省く |
| 左の DOUBLE_CLICKED、TRIPLE_CLICKED、右の CLICKED | 対象を選び、単語や行を選択しない |
| 中の CLICKED | 対象を選び、ヤンクしない |
| ホイールの BUTTON4/5_PRESSED | 座標で対象を選ぶ前にスクロール処理へ進む |

現在のウィンドウでも、ALL_MOUSE_EVENTS に該当する入力は直前の last_command が :yank ならそれをクリアする。
フォーカスが変わらなくても、連続ヤンクは終了する。

## 押した行と離した行が違うとき

現行版では上段のモードラインで左を押して下段の本文で離すと、解放位置もクリックとして扱う。
[ドラッグ試作 #21](https://github.com/yancya/textbringer-mouse/pull/21) の [押下処理](https://github.com/yancya/textbringer-mouse/blob/72c2c507ef084d2045ab018e1c795ed7e6a595b1/lib/textbringer/mouse.rb#L281-L295) は、本文位置がない押下を記録し、ドラッグの起点を作らない。
この経路では対応する解放を読み捨て、上段のフォーカスを保つ案を推奨する。
境界を少し越えただけで本文にカーソルが飛ぶのを防げる。
押下が届かなかった場合は開始行を特定できないため、単独の解放まで一律に捨てない。
この区別は #21 の状態管理に集約し、通常クリックに別の状態管理を追加しない。

## 検証と残る確認

Ruby 4.0.10、Textbringer 28、curses 1.7.0 で既存の [専用テスト](../../test/textbringer/mouse/test_mode_line_click.rb) は 6 件、13 assertions が成功した。
全体は 50 件中 43 件成功、既存の pending 7 件、失敗とエラーは 0 件だった。

```sh
ruby -Itest test/textbringer/mouse/test_mode_line_click.rb
ruby -Itest -e 'Dir["test/**/test_*.rb"].sort.each {require_relative it}'
```

追加で test_helper のモックに同一バッファの上下 2 窓を作り、上記の point 3 と 6 を設定した。
本文を abcdefgh とし、各回下段から (x, y) = (79, 11) に表のホイール以外の 7 種を個別に投入した。
全件で上段が選ばれ、point は 3、本文は不変だった。
続けて下段の (1, 12) に左の RELEASED を送ると下段の point は 1 になった。
この追加確認は一時的なモック実験で、既存スイートの件数には含めていない。

実機での受信は未確認。
[txtb](https://github.com/shugo/textbringer/blob/6adcfcc5451266b7a4d70c31153394a7c26a7dc4/exe/txtb#L29-L36) は Window.start の中でプラグインを読むため、そこで初めて読み込むと現行の Window.start フックはその起動に間に合わない。
次回の実機確認では端末名、tmux の有無、読み込み方法を記録し、まず本文クリックが届くかを確かめる。
次に C-x 2 で上下の保存位置を変え、反対側のモードラインの左右端、同じ行の再クリック、境界を越える解放を順に試す。
本文も反応しなければ、行判定の前にマウスの有効化を確認する。
