# ドラッグ選択で押下位置を失わないために

[#14](https://github.com/yancya/textbringer-mouse/issues/14) の設計案。対象は main の e166416。
**実機の測定とメンテナの承認は未完了**。この変更でエディタの挙動は変わらない。

押してすぐ動かすと、最初に届くのが移動イベントになることがある。
手元の ncurses では、クリック判定を 50 ms に短縮しても開始位置が消えた。
[#15](https://github.com/yancya/textbringer-mouse/issues/15) では、ドラッグを有効にする場合に限ってクリック判定をプラグイン側に移す案を推す。

## どの層でイベントが消えるか

1. [xterm の仕様](https://invisible-island.net/xterm/ctlseqs/ctlseqs.html#h2-Mouse-Tracking)では、1000 は押下と解放、1002 はさらに押下中のセル移動、1003 はボタンを押していない移動も報告する。1006 は座標などの符号化方式を選ぶ。
2. [ncurses の mousemask](https://invisible-island.net/ncurses/man/curs_mouse.3x.html) は受け取る種類を指定する。返り値に REPORT_MOUSE_POSITION があっても、端末に 1002 が送られたとは限らない。tmux 内では外側の端末からペインまでの転送も関わる。
3. ncurses は getch が KEY_MOUSE を返す前に複数の入力をクリックにまとめる。mouseinterval の既定は約 1/6 秒で、0 は合成を無効にする。Ruby curses 1.7.0 の [C 拡張](https://github.com/ruby/curses/blob/v1.7.0/ext/curses/curses.c) は mouseinterval の戻り値を真偽値に変換するため、-1 で元のミリ秒数を保存できない。

## 擬似端末で観測したイベント列

macOS、Ruby 4.0.10、curses 1.7.0、ncurses 6.0.20150808、TERM=xterm-256color で各条件を1回測定した。
要求マスクは 0x0fffffff、戻り値は 0x0f7df7df。開始時の端末出力で確認した追跡指定は 1000h だけだった。
そこで PTY から従来形式のマウス入力を直接注入し、ncurses が Ruby に渡す列を調べた。
実機で端末が移動を送るか、SGR 形式でも同じ列になるかは、この測定では分からない。

| mouseinterval | 350 ms 静止した場合の押下受信時刻 | 直後に動かした場合の受信順 | 移動/秒 | 単、二連、三連クリック |
|---|---:|---|---:|---|
| 既定 | 176.2 ms | M×40 → R | 145 | 0x4、0x8、0x10 |
| 50 ms | 59.3 ms | M×40 → R | 139 | 0x4、0x8、0x10 |
| 0 ms | 0.1 ms | P → M×40 → R | 142 | P → R が各1、2、3組 |

P は BUTTON1_PRESSED (0x2)、M は REPORT_MOUSE_POSITION 単独 (0x08000000)、R は BUTTON1_RELEASED (0x1)。
静止した場合は全条件で P → M → M → R だった。
時刻はプローブ開始からの経過時間で、開始表示を読み次第 P を注入した。物理ボタンの遅延は含まない。
高速側は約 5 ms の待ちを挟んで40セル進めた。表の頻度にはスケジューラの影響も含む。
クリックは同じセルで押下から解放まで約 30 ms、次の押下まで約 40 ms とした。

再現にはリポジトリ直下で次を実行する。先頭の配列に端末へのモード指定、続いてログ名と内容が出る。
この入力は kmous が ESC [ M の環境向け。SGR 専用の環境で空のログが出ても端末の非対応とは判定しない。

```sh
mkdir -p tmp
for gesture in slow fast; do
  for ms in default 50 0; do
    (cd tmp && bundle exec ruby ../tools/replay_mouse.rb "$ms" "$gesture")
  done
done
```

## 実機の測定表

各行は未測定。「未」は非対応を意味しない。設定ごとに行を複製し、端末の版とログ名を添える。

| 端末 | 追跡 / interval | 静止後の P/M/R | 即移動の P/M/R | bstate 列 | 移動/秒 | 二連 / 三連 |
|---|---|---|---|---|---|---|
| Terminal.app | 未 | 未 | 未 | 未 | 未 | 未 |
| iTerm2 | 未 | 未 | 未 | 未 | 未 | 未 |
| WezTerm | 未 | 未 | 未 | 未 | 未 | 未 |
| Ghostty | 未 | 未 | 未 | 未 | 未 | 未 |
| tmux 内（外側の端末名も記録） | 未 | 未 | 未 | 未 | 未 | 未 |

### 測定手順

リポジトリ直下で bundle install 済みの環境を使う。
各端末で tag を変える。tmux では同じ外側の端末と比較し、tmux -V と tmux show-options -gv mouse の結果も残す。

```sh
mkdir -p tmp
tag=iterm2
bundle exec ruby tools/mouse_probe.rb "tmp/$tag-auto.log" default
bundle exec ruby tools/mouse_probe.rb "tmp/$tag-1002.log" default 1002
bundle exec ruby tools/mouse_probe.rb "tmp/$tag-50.log" 50 1002
bundle exec ruby tools/mouse_probe.rb "tmp/$tag-0.log" 0 1002
```

各回とも修飾キーを離し、以下を順に行う。操作の間は1秒空ける。
既存ファイルは上書きしない。再測定時は tag を変える。

1. ボタンを押さずに左右に動かす。次に同じ位置で単、二連、三連クリックを試す。
2. 左ボタンを押して半秒待ち、右へ20セルほど動かして離す。
3. 押した直後から約2秒間、左右に素早く往復して別のセルで離す。最後にホイールを上下に1回ずつ回し、q で終了する。

ログの各行は経過 ms、0 始まりの x と y、bstate の16進値。
高速往復区間の M が n 件なら、頻度は 1000 × (n − 1) / (最後の M の ms − 最初の M の ms) で求める。
2件未満や同時刻なら件数のみ記す。P が欠けた場合も明記する。
ログと端末情報を #14 で照合してから対応可否を決める。

## #15 の実装判断案

- **追跡**。現行の ALL_MOUSE_EVENTS | REPORT_MOUSE_POSITION を維持する。auto で移動が来ず手動指定で改善する端末だけ 1002 を明示的に有効化し、終了時は例外時も解除する。1003 は使わない。
- **ビットの衝突**。この環境では BUTTON5_PRESSED が未定義で、[現行の補完値](../../lib/textbringer/mouse.rb) は M と同じ。下スクロール判定を先に通すと移動で画面がスクロールする。定数を補う前にネイティブの有無を保存し、衝突時は補完値による下スクロールを無効にする。両者が同じ値なら判別できない。実機でホイールも確認する。
- **クリック**。ドラッグ有効時は初期化時に mouseinterval(0) を指定する。左の同一ウィンドウ、同一セル、移動なしの解放を単調時計で数える。前回解放から次の押下まで 166 ms 以内を暫定値とし、1回目は通常クリック、2回目は既存の単語選択、3回目は行選択後にリセットする。移動や別入力で連続判定を切る。中ボタンと右ボタンも CLICKED に依存するため、同じセルでの押下と解放から各1回だけ呼ぶ。無効時は既存の ncurses 判定を残す。
- **再描画**。現行の get_char は KEY_MOUSE ごとに Window.redisplay を呼ぶ。移動時だけ単調時計で約 16 ms に1回までに抑え、同一セルと待機中の移動では描画しない。座標は毎回更新し、解放時は必ず最終位置で描く。入力待ちを増やす sleep は入れない。

| 状態と入力 | 処理 |
|---|---|
| 待機中に左押下 | 本文ならフォーカスを移し、window、buffer、screen_to_buffer_pos の結果を固定する。古い選択を解除し、point と visible_mark を開始位置に置く。モードラインでは開始しない。 |
| 押下中に移動 | 元の本文矩形内に座標を収め、元の window で折り返しを含めて変換する。point だけを動かす。M と P の複合値でも開始位置を更新しない。 |
| 左解放 | 解放座標も同様に変換する。移動を受信し終点が異なれば push_mark(anchor) を一度呼び、選択を表示する。同位置なら通常クリックとして表示マークを消す。状態を破棄する。 |
| 中断、別キー、対象の消失 | 仮の表示マークと状態を破棄する。開始位置のない M や R から選択を作らない。 |

移動が届かない環境、または 0 ms でも押下や解放が欠ける環境はドラッグ非対応とし、通常クリックとキーボード選択を残す。
Shift クリックは現状の代替操作として案内しない。
#15 では上の遷移に加え、逆方向、折り返し、別ウィンドウ、ホイール、ヤンク直後、連続クリックをモックで検証する。
実機2種類以上で選択表示、M-w、C-w、二連と三連クリックを確認し、確認済みの端末だけを USAGE.md に載せる。

## #15 の試作で分かったこと

[#15](https://github.com/yancya/textbringer-mouse/issues/15) の試作は上の判断案に沿う。次の3点は案と異なる。

- **ビットの衝突**。下スクロールを無効にはしなかった。押下を受け取ってから解放までの M は移動、それ以外の M は従来どおり下スクロールとして扱う。1002 は押下中の移動しか報告しないので、この区別で足りる。押下中のホイール下は移動として処理されるが、座標はポインタの位置なので選択は変わらない。
- **有効化の時機**。txtb はプラグインと ~/.textbringer.rb を Window.start のブロック内で読み込む。Window.start を包む従来のフックは、その時点で通過済みのため呼ばれない。擬似端末で txtb 28 を起動すると、main の e166416 では 1000h が出力されなかった。試作では読み込み時に Window が開始済みなら直ちに mousemask を呼ぶ。プラグインは ~/.textbringer.rb より先に読み込まれるため、CONFIG の変更は入力を読む直前に確認して反映する。
- **選択の表示**。解放後は transient mark mode が有効なら activate_mark を呼び、無効なら表示マークを消す。キーボードで置いたマークと同じ規則にそろえた。

ドラッグは CONFIG[:mouse_drag_select] が真のときだけ有効で、既定は偽。1002 の明示は CONFIG[:mouse_drag_tracking] = :button_event で指定する。

擬似端末から txtb に従来形式の入力を注入する再生は次で行う。引数は auto か button_event。

```sh
bundle exec ruby tools/replay_drag.rb auto
```

macOS、Ruby 4.0.10、curses 1.7.0、ncurses 6.0.20150808、textbringer 28、TERM=xterm-256color で1回ずつ実行した結果は次のとおり。
実機の端末が移動を送るかどうかは、この再生では分からない。

| 操作 | 結果 |
|---|---|
| 押下の 5 ms 後から5セル移動して解放 | マーク 6、point 11、リージョン world |
| 続けて M-w | キルリングの先頭が world |
| 単クリック | point だけ移動 |
| 二連、三連クリック | 単語 second、行 second line here を選択 |
| 2行目から1行目へ逆方向にドラッグ | マーク 20、point 2 |
| 待機中のホイール下、上 | 3行ずつスクロール |
| button_event を指定して起動、終了 | 1002h と 1002l を各1回出力 |
