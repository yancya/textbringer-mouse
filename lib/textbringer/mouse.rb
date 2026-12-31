# frozen_string_literal: true

require "textbringer"
require_relative "mouse/version"

# Ruby の curses は BUTTON5_PRESSED（下スクロール）を公開しないため補う。
# ncurses のマウス ABI v2（Linux など）はボタンごとに5ビットで、ボタン5は
# BUTTON4_PRESSED の5ビット上にある。ABI v1（macOS 標準など）にはボタン5が無く、
# 下スクロールは REPORT_MOUSE_POSITION と同じ 0x8000000 で届く。
# v2 の 0x8000000 は BUTTON_ALT なので、全環境で同じ値を使ってはいけない。
module Curses
  unless defined?(BUTTON5_PRESSED)
    BUTTON5_PRESSED = BUTTON4_PRESSED == 0x10000 ? BUTTON4_PRESSED << 5 : 0x8000000
  end
end

module Textbringer
  # ホイール1ノッチあたりのスクロール行数。0/nil でページ単位スクロールにフォールバック
  CONFIG[:mouse_wheel_scroll_lines] ||= 3
end

module Textbringer
  # ドラッグ選択（実験的）。true にするとクリック判定を ncurses から
  # プラグインに移し、押下・移動・解放を直接扱う。docs/design/drag-to-select.md 参照
  CONFIG[:mouse_drag_select] = false unless CONFIG.key?(:mouse_drag_select)
  # :auto は ncurses の要求に任せる。:button_event は xterm の 1002
  # （押下中のセル移動を報告）を端末に明示的に要求する
  CONFIG[:mouse_drag_tracking] ||= :auto
  # ドラッグ選択の有効時に、前回の解放から次の押下までを連続クリックとみなす秒数
  CONFIG[:mouse_double_click_interval] ||= 0.166 # Mouse::DEFAULT_DOUBLE_CLICK_INTERVAL と同じ
end

module Textbringer
  module Mouse
    # 中クリックとして扱う bstate。素早い連打は ncurses が1件にまとめて
    # DOUBLE / TRIPLE として渡すので、それぞれ1回の中クリックとして扱う。
    MIDDLE_CLICK_MASK = Curses::BUTTON2_CLICKED |
                        Curses::BUTTON2_DOUBLE_CLICKED |
                        Curses::BUTTON2_TRIPLE_CLICKED

    # 押下中の移動で再描画する最短間隔（秒）
    MOTION_REDISPLAY_INTERVAL = 0.016
    # ncurses の mouseinterval の既定値（ミリ秒）。Ruby curses は現在値を
    # 取得できないため、ドラッグ選択を無効に戻すときはこの値を設定する
    DEFAULT_MOUSE_INTERVAL = 166
    DEFAULT_DOUBLE_CLICK_INTERVAL = 0.166
    BUTTON_EVENT_TRACKING_ON = "\e[?1002h"
    BUTTON_EVENT_TRACKING_OFF = "\e[?1002l"

    # 押下から解放までの状態。window が nil の押下は「解放を読み捨てる」印
    # （モードラインやエコーエリアで押した場合と、中断後の解放待ち。
    # 後者は button だけを持つ）。中・右の通常の押下も window は nil で、
    # cell に押下セルを持つ。
    Press = Struct.new(:button, :window, :buffer, :anchor, :cell, :last_cell,
                       :moved, :time, keyword_init: true) do
      # 本文上で開始した有効な左ドラッグか（モードライン押下や中断後の解放待ちは含まない）
      def active_left_drag?
        button == 1 && !window.nil?
      end
    end
    # 直前の単独クリック。連続クリックの判定に使う
    Click = Struct.new(:window, :cell, :time, :count, keyword_init: true)

    class Gesture
      attr_accessor :press, :last_click, :last_motion_redisplay

      def initialize
        @last_motion_redisplay = -Float::INFINITY
      end
    end

    class << self
      # 中ボタンが押された画面座標 [y, x]。押してから離すまでが mouseinterval を
      # 超えると ncurses は BUTTON2_CLICKED にまとめず、PRESSED と RELEASED を
      # 別々に渡す。その2件を対にするために、直前の押下位置だけを覚えておく。
      attr_accessor :middle_press

      attr_writer :clock, :terminal_output

      # マウスイベントを要求し、CONFIG に従ってドラッグ選択の入力方式を整える。
      # 何度呼んでもよい。
      def setup
        Curses.mousemask(Curses::ALL_MOUSE_EVENTS | Curses::REPORT_MOUSE_POSITION)
        was_enabled = @drag_select
        @applied_config = current_config
        @drag_select = @applied_config.first
        @gesture = Gesture.new

        if @drag_select
          # クリック合成を止めないと、押下直後の移動で押下位置が失われる
          Curses.mouseinterval(0)
        elsif was_enabled
          Curses.mouseinterval(DEFAULT_MOUSE_INTERVAL)
        end

        if @drag_select && CONFIG[:mouse_drag_tracking] == :button_event
          enable_button_event_tracking
        else
          disable_button_event_tracking
        end
      end

      # CONFIG が前回の setup から変わっていれば適用し直す。
      # txtb はプラグインを ~/.textbringer.rb より先に読み込むので、利用者の設定は
      # 読み込み時点ではまだ見えない。入力を読む直前に毎回確認する。
      def apply_config_changes
        setup unless @applied_config == current_config
      end

      # 端末に要求した追跡モードを解除する。終了時（例外時も含む）に呼ぶ
      def teardown
        disable_button_event_tracking
      end

      def drag_select?
        @drag_select ? true : false
      end

      def gesture
        @gesture ||= Gesture.new
      end

      def now
        @clock ? @clock.call : Process.clock_gettime(Process::CLOCK_MONOTONIC)
      end

      private

      def current_config
        [CONFIG[:mouse_drag_select] ? true : false, CONFIG[:mouse_drag_tracking]]
      end

      # Textbringer は $stdout を差し替えるので、端末へは STDOUT に直接書く
      def terminal_output
        @terminal_output || STDOUT
      end

      def enable_button_event_tracking
        return if @button_event_tracking

        terminal_output.write(BUTTON_EVENT_TRACKING_ON)
        terminal_output.flush
        @button_event_tracking = true
        unless @at_exit_registered
          @at_exit_registered = true
          at_exit { teardown }
        end
      end

      def disable_button_event_tracking
        return unless @button_event_tracking

        @button_event_tracking = false
        terminal_output.write(BUTTON_EVENT_TRACKING_OFF)
        terminal_output.flush
      rescue IOError, SystemCallError
        # 端末が既に閉じている
      end
    end
  end

  # Window#get_charの拡張 - マウスイベント検出
  module WindowMouseExtension
    def get_char
      Mouse.apply_config_changes
      key = super

      # 中ボタンを押したままキーを打った場合、後から届く解放では貼り付けない
      Mouse.middle_press = nil if key && key != Curses::KEY_MOUSE

      if key == Curses::KEY_MOUSE
        # マウスイベント処理後に画面を再描画する。
        # ドラッグ中に間引いた移動などは :skip_redisplay を返す
        Window.redisplay unless handle_mouse_event == :skip_redisplay

        return nil  # マウスイベントは通常のキーとして処理しない
      end

      # 押下中に別の入力が来たら、仮の選択表示ごとジェスチャを破棄する。
      # ボタンはまだ押されているので、後から届く解放は読み捨てる
      cancel_mouse_gesture(await_release: true) if key && Mouse.gesture.press

      key
    end

    # マウスイベントハンドラ
    def handle_mouse_event
      # Ruby 4.0のcursesライブラリの警告を抑制
      # "warning: undefining the allocator of T_DATA class Curses::MouseEvent"
      old_verbose = $VERBOSE
      $VERBOSE = nil
      event = Curses.getmouse
      $VERBOSE = old_verbose

      x = event.x
      y = event.y
      bstate = event.bstate

      # マウス操作はコマンドループを通らない。クリックやスクロール後に
      # yank_pop が移動先までの本文を置き換えないよう、連続ヤンクを終了する。
      if (bstate & Curses::ALL_MOUSE_EVENTS) != 0
        controller = Controller.current
        controller.last_command = nil if controller&.last_command == :yank
      end

      # 中ボタンの押下位置は次のマウスイベント1件にだけ有効。
      # 間に別のイベントが挟まったら、解放が届いても貼り付けない。
      middle_press = Mouse.middle_press
      Mouse.middle_press = nil

      # ドラッグ選択の有効時は押下・移動・解放をプラグイン側で解釈する
      return handle_raw_mouse_event(y, x, bstate) if Mouse.drag_select?

      # スクロール処理
      if bstate & Curses::BUTTON4_PRESSED != 0
        handle_mouse_scroll_up
        return
      elsif bstate & Curses::BUTTON5_PRESSED != 0
        handle_mouse_scroll_down
        return
      end

      # ダブルクリック処理
      if bstate & Curses::BUTTON1_DOUBLE_CLICKED != 0
        handle_double_click(y, x)
        return
      end

      # トリプルクリック処理
      if bstate & Curses::BUTTON1_TRIPLE_CLICKED != 0
        handle_triple_click(y, x)
        return
      end

      # 右クリック処理
      if bstate & Curses::BUTTON3_CLICKED != 0
        handle_right_click(y, x)
        return
      end

      # 中クリック処理 - クリック位置にカーソルを移動してヤンク
      if bstate & Mouse::MIDDLE_CLICK_MASK != 0
        handle_middle_click(y, x)
        return
      end

      # ncurses がクリックにまとめなかった中ボタンの押下と解放。
      # 同じセルで押して離したときだけ中クリックとして扱う。
      if bstate & Curses::BUTTON2_PRESSED != 0
        Mouse.middle_press = [y, x]
        return
      elsif bstate & Curses::BUTTON2_RELEASED != 0
        handle_middle_click(y, x) if middle_press == [y, x]
        return
      end

      # 左クリック処理 (CLICKED, PRESSED, RELEASEDのいずれかで反応)
      if (bstate & Curses::BUTTON1_CLICKED != 0) ||
         (bstate & Curses::BUTTON1_PRESSED != 0) ||
         (bstate & Curses::BUTTON1_RELEASED != 0)
        handle_mouse_click(y, x)
      end
    end

    # ドラッグ選択の有効時のイベント振り分け。
    # mouseinterval(0) により ncurses はクリックを合成せず、押下 (P)・
    # 移動 (M)・解放 (R) がそのまま届く。戻り値 :skip_redisplay は再描画不要を表す。
    def handle_raw_mouse_event(y, x, bstate)
      press = Mouse.gesture.press
      motion = bstate & Curses::REPORT_MOUSE_POSITION != 0

      if bstate & Curses::BUTTON4_PRESSED != 0
        handle_mouse_scroll_up
      elsif press && motion
        # 押下中の移動。P と M の複合値でも開始位置は更新しない。
        # BUTTON5_PRESSED を持たない ncurses では下スクロールの補完値と移動ビットが
        # 同じ値になり bstate では区別できないが、押下中なら移動とみなせる
        handle_drag_motion(press, y, x)
      elsif bstate & Curses::BUTTON5_PRESSED != 0
        handle_mouse_scroll_down
      elsif motion
        :skip_redisplay # 開始位置のない移動からは何も作らない
      elsif bstate & Curses::BUTTON1_DOUBLE_CLICKED != 0
        # 以下の合成済みクリックは mouseinterval(0) が効かない環境向けに残す
        cancel_mouse_gesture
        handle_double_click(y, x)
      elsif bstate & Curses::BUTTON1_TRIPLE_CLICKED != 0
        cancel_mouse_gesture
        handle_triple_click(y, x)
      elsif bstate & Curses::BUTTON3_CLICKED != 0
        cancel_mouse_gesture
        handle_right_click(y, x)
      elsif bstate & Curses::BUTTON2_CLICKED != 0
        cancel_mouse_gesture
        handle_middle_click(y, x)
      elsif bstate & Curses::BUTTON1_CLICKED != 0
        cancel_mouse_gesture
        handle_mouse_click(y, x)
      elsif bstate & Curses::BUTTON1_PRESSED != 0
        handle_button1_press(y, x)
      elsif bstate & Curses::BUTTON1_RELEASED != 0
        handle_button1_release(y, x)
      elsif bstate & Curses::BUTTON2_PRESSED != 0
        handle_other_button_press(2, y, x)
      elsif bstate & Curses::BUTTON2_RELEASED != 0
        handle_other_button_release(2, y, x) { handle_middle_click(y, x) }
      elsif bstate & Curses::BUTTON3_PRESSED != 0
        handle_other_button_press(3, y, x)
      elsif bstate & Curses::BUTTON3_RELEASED != 0
        handle_other_button_release(3, y, x) { handle_right_click(y, x) }
      end
    end

    # 左押下: 本文ならフォーカスを移し、開始位置を固定して仮の選択表示を始める
    def handle_button1_press(y, x)
      gesture = Mouse.gesture
      cancel_mouse_gesture(keep_clicks: true) if gesture.press

      window = window_at(y, x)
      Window.current = window if window && !window.current?
      pos = window&.screen_to_buffer_pos(y, x)
      unless pos
        # ウィンドウ外・モードラインではドラッグを始めない。解放は読み捨てる
        gesture.press = Mouse::Press.new(button: 1)
        gesture.last_click = nil
        return
      end

      buffer = window.buffer
      buffer.deactivate_mark # 古い選択を解除（マーク自体は残る）
      buffer.goto_char(pos)
      buffer.set_visible_mark(pos)
      gesture.press = Mouse::Press.new(
        button: 1, window: window, buffer: buffer, anchor: pos,
        cell: [y, x], last_cell: [y, x], moved: false, time: Mouse.now
      )
    end

    # 押下中の移動: 開始ウィンドウの本文内に座標を収め、point だけを動かす
    def handle_drag_motion(press, y, x)
      return :skip_redisplay unless press.active_left_drag?

      unless drag_target_alive?(press)
        cancel_mouse_gesture(await_release: true)
        return
      end

      cell = clamp_to_text_area(press.window, y, x)
      return :skip_redisplay if cell == press.last_cell

      press.last_cell = cell
      press.moved = true
      press.buffer.goto_char(press.window.screen_to_buffer_pos(*cell))

      # 移動は毎秒100件を超えることがある。座標は毎回反映し、描画だけ間引く
      gesture = Mouse.gesture
      now = Mouse.now
      return :skip_redisplay if now - gesture.last_motion_redisplay < Mouse::MOTION_REDISPLAY_INTERVAL

      gesture.last_motion_redisplay = now
      nil
    end

    # 左解放: 開始位置と違えばマークを積んで選択を確定、同じなら通常クリック
    def handle_button1_release(y, x)
      gesture = Mouse.gesture
      press = gesture.press

      if press.nil?
        # 押下を受け取っていない解放。位置だけ動かし、選択は作らない
        gesture.last_click = nil
        return handle_mouse_click(y, x)
      end
      return unless press.button == 1

      gesture.press = nil
      return unless press.window

      unless drag_target_alive?(press)
        press.buffer.delete_visible_mark
        gesture.last_click = nil
        return
      end

      cell = clamp_to_text_area(press.window, y, x)
      press.moved ||= cell != press.cell
      buffer = press.buffer
      pos = press.window.screen_to_buffer_pos(*cell)
      buffer.goto_char(pos)

      if pos != press.anchor
        # キーボードで置いたマークと同じ扱いにする（kill/copy/indent が使える）
        buffer.push_mark(press.anchor)
        if TransientMarkMode.enabled?
          buffer.activate_mark
        else
          buffer.delete_visible_mark
        end
        gesture.last_click = nil
      else
        buffer.delete_visible_mark
        if press.moved
          gesture.last_click = nil
        else
          count_click(press, y, x)
        end
      end
    end

    # 同じウィンドウ・同じセルでの連続クリックを数え、2回目で単語、3回目で行を選ぶ
    def count_click(press, y, x)
      gesture = Mouse.gesture
      last = gesture.last_click
      continued = last && last.window.equal?(press.window) && last.cell == press.cell &&
        press.time - last.time <= (CONFIG[:mouse_double_click_interval] || Mouse::DEFAULT_DOUBLE_CLICK_INTERVAL)
      count = continued ? last.count + 1 : 1

      case count
      when 2
        handle_double_click(y, x)
      when 3
        handle_triple_click(y, x)
      end

      gesture.last_click =
        if count >= 3
          nil
        else
          Mouse::Click.new(window: press.window, cell: press.cell, time: Mouse.now, count: count)
        end
    end

    # 中・右ボタンの押下。解放が同じセルに来たときだけクリックとして扱う
    def handle_other_button_press(button, y, x)
      gesture = Mouse.gesture
      return if gesture.press&.active_left_drag? # 左ドラッグ中は無視する

      gesture.press = Mouse::Press.new(button: button, cell: [y, x])
      gesture.last_click = nil
    end

    def handle_other_button_release(button, y, x)
      gesture = Mouse.gesture
      press = gesture.press
      return unless press && press.button == button

      gesture.press = nil
      yield if press.cell == [y, x]
    end

    # ドラッグ対象がまだ有効か（ウィンドウが消えた・別バッファを表示した・
    # フォーカスが移った場合は続行しない）
    def drag_target_alive?(press)
      window = press.window
      !window.deleted? && Window.list.include?(window) &&
        window.buffer.equal?(press.buffer) && Window.current.equal?(window)
    end

    # 座標をウィンドウの本文矩形（モードライン行を除く）に収める
    def clamp_to_text_area(window, y, x)
      [
        y.clamp(window.y, window.y + window.lines - 2),
        x.clamp(window.x, window.x + window.columns - 1)
      ]
    end

    # 進行中のジェスチャを破棄する。仮の選択表示も消す。
    # await_release: ボタンがまだ押されている中断で指定する。同じボタンの解放を
    # 読み捨てる印（window のない Press）を残し、解放が通常クリックになるのを防ぐ
    def cancel_mouse_gesture(keep_clicks: false, await_release: false)
      gesture = Mouse.gesture
      press = gesture.press
      press.buffer.delete_visible_mark if press&.buffer
      gesture.press = (Mouse::Press.new(button: press.button) if await_release && press)
      gesture.last_click = nil unless keep_clicks
    end

    # マウススクロール処理 - 上にスクロール（内容を下に = top_of_windowを後方へ）
    def handle_mouse_scroll_up
      lines = CONFIG[:mouse_wheel_scroll_lines]
      if lines && lines > 0
        scroll_window_by_lines(-lines)
      else
        begin
          Commands.scroll_down
        rescue RangeError
          # バッファの先頭に到達
        end
      end
    end

    # マウススクロール処理 - 下にスクロール（内容を上に = top_of_windowを前方へ）
    def handle_mouse_scroll_down
      lines = CONFIG[:mouse_wheel_scroll_lines]
      if lines && lines > 0
        scroll_window_by_lines(lines)
      else
        begin
          Commands.scroll_up
        rescue RangeError
          # バッファの末尾に到達
        end
      end
    end

    # top_of_window を n行分（負値で後方へ）動かす。
    # Buffer#forward_line はバッファ端で例外を出さず可能な範囲まで進むので、
    # 境界での安全なノーオペレーションが自然に得られる。
    def scroll_window_by_lines(n)
      return if @buffer.nil?

      @buffer.save_point do
        @buffer.point_to_mark(@top_of_window)
        @buffer.forward_line(n)
        @buffer.mark_to_point(@top_of_window)
      end

      # 下スクロールでpointが画面外(上)に隠れた場合、Emacs風にpointを
      # 新しいtop_of_windowへ追従させる。上スクロールでpointが下端の外に
      # 出るケースは、ここでは扱わない — Window#redisplay は呼び出しの都度
      # Window#framer (shugo/textbringer lib/textbringer/window.rb) を実行し、
      # pointが可視範囲外ならtop_of_windowを自動的に前進/後退させて再度
      # pointを可視化するため、次の再描画で自然に解消される（v1の既知の制約）。
      if @buffer.point_before_mark?(@top_of_window)
        @buffer.point_to_mark(@top_of_window)
      end
    end

    # マウスクリック処理
    #
    # クリック位置がモードライン行の場合、screen_to_buffer_pos が nil を
    # 返すためカーソル移動はスキップされるが、ウィンドウのフォーカス切り替え
    # 自体は行う（「モードラインをクリックしてそのウィンドウを選択する」という
    # 期待される挙動のため）。
    def handle_mouse_click(screen_y, screen_x)
      window = window_at(screen_y, screen_x)
      return unless window

      Window.current = window unless window.current?

      pos = window.screen_to_buffer_pos(screen_y, screen_x)
      Buffer.current.goto_char(pos) if pos
    end

    # ダブルクリック処理 - 単語選択
    def handle_double_click(screen_y, screen_x)
      window = window_at(screen_y, screen_x)
      return unless window

      Window.current = window unless window.current?

      pos = window.screen_to_buffer_pos(screen_y, screen_x)
      return unless pos  # モードライン上ではpos=nilになり、選択は行わない

      buffer = Buffer.current
      buffer.goto_char(pos)

      # 単語の範囲を選択
      buffer.backward_word
      Commands.push_mark
      buffer.forward_word
    end

    # トリプルクリック処理 - 行選択
    def handle_triple_click(screen_y, screen_x)
      window = window_at(screen_y, screen_x)
      return unless window

      Window.current = window unless window.current?

      pos = window.screen_to_buffer_pos(screen_y, screen_x)
      return unless pos  # モードライン上ではpos=nilになり、選択は行わない

      buffer = Buffer.current
      buffer.goto_char(pos)

      # 行の範囲を選択
      buffer.beginning_of_line
      Commands.push_mark
      buffer.end_of_line
    end

    # 右クリック処理 - 単語選択（ダブルクリックと同じ動作）
    def handle_right_click(screen_y, screen_x)
      handle_double_click(screen_y, screen_x)
    end

    # 中クリック処理 - クリック位置にカーソルを移動してキルリングからヤンク
    #
    # X11のプライマリセレクションではなく、Textbringer自身のキルリングから
    # 貼り付ける（ターミナルアプリなのでプライマリセレクションへはアクセスできない）。
    def handle_middle_click(screen_y, screen_x)
      window = window_at(screen_y, screen_x)
      return unless window

      Window.current = window unless window.current?

      pos = window.screen_to_buffer_pos(screen_y, screen_x)
      return unless pos  # モードライン上ではpos=nilになり、ヤンクは行わない

      buffer = Buffer.current
      buffer.goto_char(pos)

      begin
        Commands.yank
      rescue EditorError
        # キルリングが空、または読み取り専用バッファ - pointの移動だけ行う
        return
      end

      # マウス操作はコマンドループを通らないので、yank_pop (M-y) が続けて
      # 使えるよう、ヤンクしたことを自分で記録する。次のマウス操作では
      # handle_mouse_event の先頭で取り消される。
      Controller.current&.last_command = :yank
    end

    # 指定した画面座標にあるウィンドウを返す（エコーエリアは対象外）。
    # フォーカス切り替えなどの副作用は持たない — 呼び出し側が必要に応じて行う。
    def window_at(screen_y, screen_x)
      window = Window.list(include_echo_area: true).find do |w|
        w.y <= screen_y && screen_y < w.y + w.lines &&
          w.x <= screen_x && screen_x < w.x + w.columns
      end

      return nil unless window
      return nil if window.echo_area?

      window
    end

    # 座標変換 - スクリーン座標からバッファ位置へ
    #
    # redisplay (shugo/textbringer lib/textbringer/window.rb) は
    # ウィンドウ幅を超える行を画面上で折り返して表示するため、
    # 「画面1行 = バッファ1行」ではない。折り返しを再現しながら
    # 対象の画面行の先頭まで進めたうえで、列方向に走査する。
    def screen_to_buffer_pos(screen_y, screen_x)
      # ウィンドウ相対座標
      rel_y = screen_y - @y
      rel_x = screen_x - @x

      # モードライン上のクリックは無視
      return nil if rel_y >= @lines - 1

      @buffer.save_point do
        # top_of_windowから開始
        @buffer.point_to_mark(@top_of_window)

        # 対象の画面行の先頭まで、折り返しを考慮して進める
        cury = 0
        curx = 0
        until @buffer.end_of_buffer? || cury == rel_y
          c = @buffer.char_after
          if c == "\n"
            cury += 1
            curx = 0
            @buffer.forward_char
            next
          end

          width = c == "\t" ? calc_tab_width(curx) : Buffer.display_width(c)
          if curx + width > @columns
            # 折り返り: この文字は次の画面行の先頭に描画される
            cury += 1
            curx = 0
            next
          end

          curx += width
          @buffer.forward_char
        end

        # 対象の画面行内をX列分進む（表示幅・折り返りを考慮）
        display_col = 0
        while display_col < rel_x && !@buffer.end_of_line? && !@buffer.end_of_buffer?
          c = @buffer.char_after
          width = c == "\t" ? calc_tab_width(display_col) : Buffer.display_width(c)

          break if display_col + width > @columns   # この画面行の折り返り境界
          break if display_col + width > rel_x

          display_col += width
          @buffer.forward_char
        end

        @buffer.point
      end
    end
  end

  Window.prepend(WindowMouseExtension)

  # Window.startをフックして、Curses初期化後にマウスを有効化
  class << Window
    alias_method :original_start, :start

    def start(&block)
      original_start do
        # Curses.init_screen後にマウスを有効化
        Mouse.setup

        begin
          block.call
        ensure
          Mouse.teardown
        end
      end
    end
  end

  # txtb はプラグインと ~/.textbringer.rb を Window.start のブロック内で読み込む。
  # その時点で上のフックは通過済みなので、起動後に読み込まれた場合はここで有効化する。
  Mouse.setup if Window.class_variable_get(:@@started)
end
