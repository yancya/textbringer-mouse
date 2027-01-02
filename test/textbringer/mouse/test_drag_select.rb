# frozen_string_literal: true

require "test_helper"

# ドラッグ選択 (#15) のテスト。
# CONFIG[:mouse_drag_select] を有効にすると mouseinterval(0) になり、
# ncurses は押下 (P)・移動 (M)・解放 (R) を合成せずそのまま渡してくる前提。
class TestDragSelect < MouseTestCase
  P = Curses::BUTTON1_PRESSED
  R = Curses::BUTTON1_RELEASED
  M = Curses::REPORT_MOUSE_POSITION

  def setup
    super
    @now = 100.0
    Textbringer::Mouse.clock = -> { @now }
    CONFIG[:mouse_drag_select] = true
    Textbringer::Mouse.setup
    @transient_was = TransientMarkMode.enabled?
    TransientMarkMode.enabled = true
    @window = create_test_window(width: 80, height: 24,
                                 content: "hello world foo\nsecond line here\nthird")
    @buffer = @window.buffer
  end

  def teardown
    TransientMarkMode.enabled = @transient_was
    super
  end

  # 実機と同じく、入力を読んでいる（＝現在の）ウィンドウでイベントを処理する
  def mouse(bstate, y:, x:, advance: 0.02)
    @now += advance
    Curses.push_mouse_event(bstate: bstate, x: x, y: y)
    Window.current.send(:handle_mouse_event)
  end

  def click(y:, x:, gap: 0.04)
    mouse(P, y: y, x: x, advance: gap)
    mouse(R, y: y, x: x, advance: 0.03)
  end

  def mark_set?(buffer = @buffer)
    buffer.mark
    true
  rescue EditorError
    false
  end

  # --- 基本の遷移 ---

  def test_drag_sets_mark_at_anchor_and_point_at_release
    mouse(P, y: 0, x: 6)
    mouse(M, y: 0, x: 8)
    mouse(M, y: 0, x: 11)
    mouse(R, y: 0, x: 11)

    assert_equal(6, @buffer.mark)
    assert_equal(11, @buffer.point)
    assert_equal("world", @buffer.substring(@buffer.mark, @buffer.point))
    assert(@buffer.mark_active?, "transient mark mode では選択が有効になる")
    assert_equal(6, @buffer.visible_mark.location)
  end

  def test_drag_backward_selects_reverse_range
    mouse(P, y: 1, x: 6)
    mouse(M, y: 0, x: 6)
    mouse(R, y: 0, x: 6)

    assert_equal("second".bytesize + 16, @buffer.mark)
    assert_equal(6, @buffer.point)
  end

  def test_region_is_shown_but_mark_is_not_pushed_until_release
    mouse(P, y: 0, x: 6)
    mouse(M, y: 0, x: 9)

    assert_equal(6, @buffer.visible_mark.location)
    assert_equal(9, @buffer.point)
    assert_false(mark_set?, "解放まではマークリングに積まない")
  end

  def test_release_without_motion_events_still_selects_when_position_differs
    # 移動イベントが間引かれても、押下と解放の位置が違えば選択になる
    mouse(P, y: 0, x: 0)
    mouse(R, y: 0, x: 5)

    assert_equal(0, @buffer.mark)
    assert_equal(5, @buffer.point)
  end

  def test_press_and_release_at_same_spot_is_plain_click
    mouse(P, y: 1, x: 3)
    mouse(R, y: 1, x: 3)

    assert_equal(16 + 3, @buffer.point)
    assert_false(mark_set?)
    assert_nil(@buffer.visible_mark)
    assert_false(@buffer.mark_active?)
  end

  def test_drag_back_to_anchor_is_plain_click
    mouse(P, y: 0, x: 6)
    mouse(M, y: 0, x: 10)
    mouse(M, y: 0, x: 6)
    mouse(R, y: 0, x: 6)

    assert_equal(6, @buffer.point)
    assert_false(mark_set?)
    assert_nil(@buffer.visible_mark)
  end

  def test_plain_click_clears_stale_selection
    mouse(P, y: 0, x: 6)
    mouse(R, y: 0, x: 11)
    assert(@buffer.mark_active?)

    @now += 1
    click(y: 2, x: 1)

    assert_nil(@buffer.visible_mark)
    assert_false(@buffer.mark_active?)
    assert_equal(6, @buffer.mark, "マーク自体はキーボード操作と同じく残る")
  end

  def test_without_transient_mark_mode_mark_is_pushed_but_not_left_highlighted
    TransientMarkMode.enabled = false
    mouse(P, y: 0, x: 6)
    mouse(M, y: 0, x: 11)
    assert_equal(6, @buffer.visible_mark.location, "ドラッグ中は表示する")
    mouse(R, y: 0, x: 11)

    assert_equal(6, @buffer.mark)
    assert_equal(11, @buffer.point)
    assert_nil(@buffer.visible_mark)
    assert_false(@buffer.mark_active?)
  end

  def test_kill_region_operates_on_dragged_region
    KILL_RING.clear
    mouse(P, y: 0, x: 6)
    mouse(R, y: 0, x: 12)
    @buffer.kill_region

    assert_equal("hello foo\nsecond line here\nthird", @buffer.to_s)
    assert_equal("world ", KILL_RING.current)
  ensure
    KILL_RING.clear
  end

  def test_combined_press_and_motion_bits_do_not_move_anchor
    mouse(P, y: 0, x: 6)
    mouse(P | M, y: 0, x: 9)
    mouse(R, y: 0, x: 11)

    assert_equal(6, @buffer.mark)
    assert_equal(11, @buffer.point)
  end

  def test_drag_invalidates_yank_pop
    previous_controller = Controller.current
    controller = Controller.current = Controller.new
    controller.last_command = :yank
    mouse(P, y: 0, x: 6)
    assert_nil(controller.last_command)
  ensure
    Controller.current = previous_controller
    controller&.close
  end

  # --- 折り返し ---

  def test_drag_across_wrapped_line_selects_correct_range
    Window.class_variable_set(:@@list, []) # setup の全画面ウィンドウと重ならないようにする
    window = create_test_window(name: "*wrap*", width: 10, height: 6,
                                content: "abcdefghijklmnopqrstuvwxy\nnext")
    buffer = window.buffer

    mouse(P, y: 0, x: 2)
    mouse(M, y: 1, x: 5)
    mouse(R, y: 2, x: 3)

    assert_equal(2, buffer.mark)
    assert_equal(23, buffer.point)
    assert_equal("cdefghijklmnopqrstuvw", buffer.substring(buffer.mark, buffer.point))
  end

  # --- ウィンドウ境界 ---

  def two_windows
    Window.class_variable_set(:@@list, [])
    upper = create_test_window(name: "*upper*", width: 40, height: 6, y: 0,
                               content: "up 1\nup 2\nup 3\nup 4\nup 5 end\nup 6")
    lower = create_test_window(name: "*lower*", width: 40, height: 6, y: 6,
                               content: "low 1\nlow 2\nlow 3")
    Window.current = upper
    [upper, lower]
  end

  def test_drag_into_another_window_stays_clamped_to_anchor_window
    upper, lower = two_windows

    mouse(P, y: 1, x: 3)
    mouse(M, y: 8, x: 20)   # 下のウィンドウの本文上
    assert_same(upper, Window.current, "ドラッグ中はフォーカスを移さない")
    mouse(R, y: 8, x: 20)

    assert_same(upper, Window.current)
    assert_equal(5 + 3, upper.buffer.mark)
    # 本文の最終行 (y=4 "up 5 end") の行末に収まる
    assert_equal("up 1\nup 2\nup 3\nup 4\nup 5 end".bytesize, upper.buffer.point)
    assert_equal(0, lower.buffer.point)
    assert_false(mark_set?(lower.buffer))
  end

  def test_drag_onto_own_mode_line_is_clamped_to_last_text_row
    upper, = two_windows

    mouse(P, y: 0, x: 0)
    mouse(R, y: 5, x: 2)    # 自分のモードライン

    assert_equal(0, upper.buffer.mark)
    assert_equal("up 1\nup 2\nup 3\nup 4\nup".bytesize, upper.buffer.point)
  end

  def test_press_in_other_window_switches_focus_and_starts_drag_there
    _, lower = two_windows

    mouse(P, y: 7, x: 0)
    assert_same(lower, Window.current)
    mouse(R, y: 7, x: 3)

    assert_equal(6, lower.buffer.mark)
    assert_equal(9, lower.buffer.point)
  end

  def test_press_on_mode_line_switches_focus_but_never_starts_drag
    upper, lower = two_windows

    mouse(P, y: 11, x: 3)   # 下のウィンドウのモードライン
    assert_same(lower, Window.current)
    mouse(M, y: 2, x: 3)
    mouse(R, y: 2, x: 3)

    assert_same(lower, Window.current)
    assert_false(mark_set?(upper.buffer))
    assert_false(mark_set?(lower.buffer))
    assert_nil(upper.buffer.visible_mark)
    assert_equal(0, upper.buffer.point)
  end

  def test_drag_is_cancelled_when_anchor_window_shows_another_buffer
    other = Buffer.new_buffer("*other*")
    other.insert("other text")

    mouse(P, y: 0, x: 6)
    @window.buffer = other
    mouse(M, y: 0, x: 9)
    mouse(R, y: 0, x: 9)

    assert_false(mark_set?)
    assert_nil(@buffer.visible_mark)
    assert_false(mark_set?(other))
  end

  # --- 開始位置のない入力 ---

  def test_release_without_press_moves_point_but_never_selects
    mouse(R, y: 0, x: 8)

    assert_equal(8, @buffer.point)
    assert_false(mark_set?)
    assert_nil(@buffer.visible_mark)
  end

  def test_motion_is_not_scroll_while_button_is_held
    # BUTTON5_PRESSED を持たない ncurses（macOS 標準など）では下スクロールの
    # 補完値と移動ビットが同じ値になる。どちらの環境でも押下中は移動として扱う。
    top = @window.top_of_window.location

    mouse(P, y: 0, x: 0)
    mouse(M, y: 1, x: 2)

    assert_equal(top, @window.top_of_window.location)
    assert_equal(16 + 2, @buffer.point)
  end

  def test_colliding_motion_bit_is_still_wheel_down_while_idle
    omit("BUTTON5_PRESSED と移動ビットが別の値の環境") unless Curses::BUTTON5_PRESSED == M
    mouse(M, y: 0, x: 0)

    @buffer.beginning_of_buffer
    @buffer.forward_line(CONFIG[:mouse_wheel_scroll_lines])
    assert_equal(@buffer.point, @window.top_of_window.location)
    assert_false(mark_set?)
  end

  def test_distinct_motion_bit_is_ignored_while_idle
    omit("BUTTON5_PRESSED と移動ビットが同じ値の環境") if Curses::BUTTON5_PRESSED == M
    assert_equal(:skip_redisplay, mouse(M, y: 1, x: 3))

    assert_equal(0, @window.top_of_window.location)
    assert_equal(0, @buffer.point)
    assert_false(mark_set?)
  end

  def test_wheel_down_still_scrolls_when_drag_select_is_enabled
    mouse(Curses::BUTTON5_PRESSED, y: 0, x: 0)

    @buffer.beginning_of_buffer
    @buffer.forward_line(CONFIG[:mouse_wheel_scroll_lines])
    assert_equal(@buffer.point, @window.top_of_window.location)
  end

  def test_key_input_during_drag_cancels_it
    mouse(P, y: 0, x: 6)
    mouse(M, y: 0, x: 9)

    @window.instance_variable_get(:@raw_key_buffer) << "a"
    assert_equal("a", @window.get_char)

    assert_nil(@buffer.visible_mark)
    mouse(M, y: 0, x: 12)   # 開始位置を失った移動からは選択を作らない
    assert_false(mark_set?)
  end

  # --- クリック合成 ---

  def test_double_click_selects_word
    click(y: 0, x: 7)
    click(y: 0, x: 7)

    assert_equal(6, @buffer.mark)
    assert_equal(11, @buffer.point)
  end

  def test_triple_click_selects_line_and_resets_count
    3.times { click(y: 1, x: 4) }

    assert_equal(16, @buffer.mark)
    assert_equal(16 + "second line here".bytesize, @buffer.point)

    # 4回目は単クリックに戻る
    click(y: 1, x: 4)
    assert_equal(16 + 4, @buffer.point)
  end

  def test_slow_second_click_is_two_single_clicks
    click(y: 0, x: 7)
    click(y: 0, x: 7, gap: 0.5)

    assert_equal(7, @buffer.point)
    assert_false(mark_set?)
  end

  def test_second_click_on_another_cell_is_single_click
    click(y: 0, x: 7)
    click(y: 0, x: 13)

    assert_equal(13, @buffer.point)
    assert_false(mark_set?)
  end

  def test_drag_breaks_click_sequence
    click(y: 0, x: 7)
    mouse(P, y: 0, x: 7, advance: 0.04)
    mouse(M, y: 0, x: 9)
    mouse(M, y: 0, x: 7)
    mouse(R, y: 0, x: 7)

    assert_equal(7, @buffer.point)
    assert_false(mark_set?)
  end

  def test_double_click_interval_is_configurable
    CONFIG[:mouse_double_click_interval] = 0.6
    click(y: 0, x: 7)
    click(y: 0, x: 7, gap: 0.5)

    assert_equal(6, @buffer.mark)
  end

  def test_middle_press_and_release_on_same_cell_yanks_once
    KILL_RING.clear
    KILL_RING.push("X")
    mouse(Curses::BUTTON2_PRESSED, y: 0, x: 5)
    mouse(Curses::BUTTON2_RELEASED, y: 0, x: 5)

    assert_equal("helloX world foo\nsecond line here\nthird", @buffer.to_s)
  ensure
    KILL_RING.clear
  end

  def test_middle_release_on_another_cell_does_nothing
    KILL_RING.clear
    KILL_RING.push("X")
    mouse(Curses::BUTTON2_PRESSED, y: 0, x: 5)
    mouse(M, y: 0, x: 8)
    mouse(Curses::BUTTON2_RELEASED, y: 0, x: 8)

    assert_equal("hello world foo\nsecond line here\nthird", @buffer.to_s)
    assert_equal(@window.top_of_window.location, 0)
  ensure
    KILL_RING.clear
  end

  def test_right_press_and_release_selects_word
    mouse(Curses::BUTTON3_PRESSED, y: 0, x: 7)
    mouse(Curses::BUTTON3_RELEASED, y: 0, x: 7)

    assert_equal(6, @buffer.mark)
    assert_equal(11, @buffer.point)
  end

  def test_ncurses_synthesized_clicks_still_work_when_drag_is_enabled
    # mouseinterval(0) が効かない環境でも従来のクリックを失わない
    mouse(Curses::BUTTON1_DOUBLE_CLICKED, y: 0, x: 7)

    assert_equal(6, @buffer.mark)
    assert_equal(11, @buffer.point)
  end

  # --- 再描画の間引き ---

  def test_motion_redisplay_is_throttled_but_point_always_follows
    mouse(P, y: 0, x: 0)
    first = mouse(M, y: 0, x: 1, advance: 0.02)
    second = mouse(M, y: 0, x: 2, advance: 0.005)
    third = mouse(M, y: 0, x: 3, advance: 0.02)

    assert_not_equal(:skip_redisplay, first)
    assert_equal(:skip_redisplay, second, "16 ms 以内の移動は再描画しない")
    assert_not_equal(:skip_redisplay, third)
    assert_equal(3, @buffer.point)

    @now += 0.001
    Curses.push_mouse_event(bstate: M, x: 4, y: 0)
    assert_equal(:skip_redisplay, Window.current.send(:handle_mouse_event))
    assert_equal(4, @buffer.point, "間引いても point は更新する")
    assert_not_equal(:skip_redisplay, mouse(R, y: 0, x: 4, advance: 0.001), "解放時は必ず描く")
  end

  def test_motion_within_same_cell_does_not_redisplay
    mouse(P, y: 0, x: 0)
    mouse(M, y: 0, x: 1)
    assert_equal(:skip_redisplay, mouse(M, y: 0, x: 1, advance: 1))
  end
end

# 設定と初期化のテスト
class TestDragSelectSetup < MouseTestCase
  def test_default_keeps_ncurses_click_resolution
    Textbringer::Mouse.setup

    assert_false(Textbringer::Mouse.drag_select?)
    assert_nil(Curses.mouse_interval)
    assert_equal("", @terminal_output.string)
  end

  def test_enabling_drag_select_disables_ncurses_click_resolution
    CONFIG[:mouse_drag_select] = true
    Textbringer::Mouse.setup

    assert(Textbringer::Mouse.drag_select?)
    assert_equal(0, Curses.mouse_interval)
    assert_equal("", @terminal_output.string, "既定では 1002 を端末に送らない")
  end

  def test_button_event_tracking_is_requested_only_when_configured
    CONFIG[:mouse_drag_select] = true
    CONFIG[:mouse_drag_tracking] = :button_event
    Textbringer::Mouse.setup
    Textbringer::Mouse.setup

    assert_equal("\e[?1002h", @terminal_output.string, "二重に送らない")

    Textbringer::Mouse.teardown
    assert_equal("\e[?1002h\e[?1002l", @terminal_output.string)
  end

  def test_config_changed_after_load_is_applied_before_reading_input
    # txtb はプラグインを ~/.textbringer.rb より先に読み込むので、
    # 読み込み後に変えた CONFIG も次の入力待ちまでに反映される必要がある
    window = create_test_window(content: "hello world")
    CONFIG[:mouse_drag_select] = true
    window.instance_variable_get(:@raw_key_buffer) << "a"
    window.get_char

    assert(Textbringer::Mouse.drag_select?)
    assert_equal(0, Curses.mouse_interval)

    CONFIG[:mouse_drag_select] = false
    window.instance_variable_get(:@raw_key_buffer) << "a"
    window.get_char

    assert_false(Textbringer::Mouse.drag_select?)
    assert_equal(Textbringer::Mouse::DEFAULT_MOUSE_INTERVAL, Curses.mouse_interval)
  end

  def test_setup_requests_mouse_events
    Curses.mouse_mask = 0
    Textbringer::Mouse.setup

    assert_equal(Curses::ALL_MOUSE_EVENTS | Curses::REPORT_MOUSE_POSITION, Curses.mouse_mask)
  end

  def test_disabled_mode_keeps_legacy_press_release_behaviour
    window = create_test_window(content: "hello world")
    Curses.push_mouse_event(bstate: Curses::BUTTON1_PRESSED, x: 2, y: 0)
    window.send(:handle_mouse_event)
    Curses.push_mouse_event(bstate: Curses::BUTTON1_RELEASED, x: 7, y: 0)
    window.send(:handle_mouse_event)

    assert_equal(7, window.buffer.point)
    assert_nil(window.buffer.visible_mark)
    assert_raise(EditorError) { window.buffer.mark }
  end
end
