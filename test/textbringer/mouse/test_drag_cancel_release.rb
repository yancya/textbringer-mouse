# frozen_string_literal: true

require "test_helper"

# 中断したドラッグの後から届く解放は、通常クリックとして扱わない（PR #21 レビュー指摘）
class TestDragCancelRelease < MouseTestCase
  P = Curses::BUTTON1_PRESSED
  R = Curses::BUTTON1_RELEASED
  M = Curses::REPORT_MOUSE_POSITION

  def setup
    super
    KILL_RING.clear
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
    KILL_RING.clear
    TransientMarkMode.enabled = @transient_was
    super
  end

  def mouse(bstate, y:, x:, advance: 0.02)
    @now += advance
    Curses.push_mouse_event(bstate: bstate, x: x, y: y)
    Window.current.send(:handle_mouse_event)
  end

  def type(key, window = Window.current)
    window.instance_variable_get(:@raw_key_buffer) << key
    assert_equal(key, window.get_char)
  end

  def mark_set?(buffer = @buffer)
    buffer.mark
    true
  rescue EditorError
    false
  end

  def two_windows
    Window.class_variable_set(:@@list, [])
    upper = create_test_window(name: "*upper*", width: 40, height: 6, y: 0,
                               content: "up 1\nup 2\nup 3\nup 4\nup 5 end\nup 6")
    lower = create_test_window(name: "*lower*", width: 40, height: 6, y: 6,
                               content: "low 1\nlow 2\nlow 3")
    Window.current = upper
    [upper, lower]
  end

  def test_release_after_key_cancel_does_not_move_point
    mouse(P, y: 0, x: 6)
    mouse(M, y: 0, x: 9)
    type("a")
    point = @buffer.point

    mouse(R, y: 1, x: 3)

    assert_equal(point, @buffer.point, "中断後の解放で point を動かさない")
    assert_false(mark_set?)
    assert_nil(@buffer.visible_mark)
  end

  def test_release_after_key_cancel_does_not_switch_window
    upper, lower = two_windows
    mouse(P, y: 1, x: 3)
    type("a")

    mouse(R, y: 8, x: 2)   # 下のウィンドウの本文上で解放

    assert_same(upper, Window.current, "中断後の解放でフォーカスを移さない")
    assert_equal(0, lower.buffer.point)
  end

  def test_motion_after_key_cancel_is_ignored_until_release
    top = @window.top_of_window.location
    mouse(P, y: 0, x: 6)
    type("a")
    point = @buffer.point

    assert_equal(:skip_redisplay, mouse(M, y: 1, x: 2))

    assert_equal(point, @buffer.point)
    assert_equal(top, @window.top_of_window.location, "押下中の移動を下スクロールにしない")
  end

  def test_several_keys_while_held_still_discard_the_release
    mouse(P, y: 0, x: 6)
    type("a")
    type("b")
    point = @buffer.point

    mouse(R, y: 1, x: 3)

    assert_equal(point, @buffer.point)
  end

  def test_only_one_release_is_discarded
    mouse(P, y: 0, x: 6)
    type("a")
    mouse(R, y: 1, x: 3)

    mouse(R, y: 0, x: 8)   # 押下が欠けた解放は従来どおり位置だけ動かす

    assert_equal(8, @buffer.point)
    assert_false(mark_set?)
  end

  def test_drag_works_again_after_discarded_release
    mouse(P, y: 0, x: 6)
    type("a")
    mouse(R, y: 1, x: 3)

    mouse(P, y: 0, x: 6)
    mouse(M, y: 0, x: 11)
    mouse(R, y: 0, x: 11)

    assert_equal(6, @buffer.mark)
    assert_equal(11, @buffer.point)
  end

  def test_new_press_replaces_pending_discard_when_release_was_lost
    mouse(P, y: 0, x: 6)
    type("a")
    # 解放が届かないまま次の押下が来る
    mouse(P, y: 0, x: 0)
    mouse(R, y: 0, x: 5)

    assert_equal(0, @buffer.mark)
    assert_equal(5, @buffer.point)
  end

  def test_cancelled_press_does_not_count_as_click
    mouse(P, y: 0, x: 7, advance: 0.04)
    mouse(R, y: 0, x: 7, advance: 0.03)
    mouse(P, y: 0, x: 7, advance: 0.04)
    type("a")
    mouse(R, y: 0, x: 7, advance: 0.03)

    assert_false(mark_set?, "中断した2回目を二連クリックに数えない")
  end

  def test_release_after_drag_target_lost_does_not_touch_new_buffer
    other = Buffer.new_buffer("*other*")
    other.insert("other text")
    other.beginning_of_buffer

    mouse(P, y: 0, x: 6)
    @window.buffer = other
    Buffer.current = other
    mouse(M, y: 0, x: 9)   # 対象の消失を検知して中断
    mouse(R, y: 0, x: 9)

    assert_equal(0, other.point, "中断後の解放で差し替わったバッファの point を動かさない")
    assert_false(mark_set?(other))
  end

  def test_middle_release_after_key_cancel_does_not_yank
    KILL_RING.push("X")
    mouse(Curses::BUTTON2_PRESSED, y: 0, x: 3)
    type("a")
    mouse(Curses::BUTTON2_RELEASED, y: 0, x: 3)

    assert_equal("hello world foo\nsecond line here\nthird", @buffer.to_s)
  end

  def test_middle_click_works_after_key_cancel_when_left_release_was_lost
    KILL_RING.push("X")
    mouse(P, y: 0, x: 6)
    type("a")
    # 左解放が届かないまま中クリックが来る
    mouse(Curses::BUTTON2_PRESSED, y: 0, x: 5)
    mouse(Curses::BUTTON2_RELEASED, y: 0, x: 5)

    assert_equal("helloX world foo\nsecond line here\nthird", @buffer.to_s)
    assert_nil(Textbringer::Mouse.gesture.press)
  end

  def test_right_click_works_after_key_cancel_when_left_release_was_lost
    mouse(P, y: 0, x: 0)
    type("a")
    # 左解放が届かないまま右クリックが来る
    mouse(Curses::BUTTON3_PRESSED, y: 0, x: 7)
    mouse(Curses::BUTTON3_RELEASED, y: 0, x: 7)

    assert(mark_set?)
    assert_equal(6, @buffer.mark)
    assert_equal(11, @buffer.point)
    assert_nil(Textbringer::Mouse.gesture.press)
  end

  def test_middle_click_works_after_drag_target_lost_when_left_release_was_lost
    KILL_RING.push("X")
    other = Buffer.new_buffer("*other*")
    other.insert("other text")
    other.beginning_of_buffer

    mouse(P, y: 0, x: 6)
    @window.buffer = other
    Buffer.current = other
    mouse(M, y: 0, x: 9)   # 対象の消失を検知して中断（解放待ちの印を残す）
    # 左解放が届かないまま中クリックが来る
    mouse(Curses::BUTTON2_PRESSED, y: 0, x: 5)
    mouse(Curses::BUTTON2_RELEASED, y: 0, x: 5)

    assert_equal("otherX text", other.to_s)
    assert_nil(Textbringer::Mouse.gesture.press)
  end

  def test_middle_click_works_after_mode_line_press_when_left_release_was_lost
    KILL_RING.push("X")
    modeline_y = @window.y + @window.lines - 1
    mouse(P, y: modeline_y, x: 3)
    # モードライン押下の左解放が届かないまま中クリックが来る
    mouse(Curses::BUTTON2_PRESSED, y: 0, x: 5)
    mouse(Curses::BUTTON2_RELEASED, y: 0, x: 5)

    assert_equal("helloX world foo\nsecond line here\nthird", @buffer.to_s)
    assert_nil(Textbringer::Mouse.gesture.press)
  end

  def test_wheel_down_recovers_after_middle_click_clears_pending_left_discard
    KILL_RING.push("X")
    mouse(P, y: 0, x: 6)
    type("a")
    mouse(Curses::BUTTON2_PRESSED, y: 0, x: 5)
    mouse(Curses::BUTTON2_RELEASED, y: 0, x: 5)

    mouse(Curses::BUTTON5_PRESSED, y: 0, x: 0)

    @buffer.beginning_of_buffer
    @buffer.forward_line(CONFIG[:mouse_wheel_scroll_lines])
    assert_operator(@window.top_of_window.location, :>, 0)
    assert_equal(@buffer.point, @window.top_of_window.location)
  end

  def test_aborted_middle_click_after_key_cancel_clears_pending_left_discard
    KILL_RING.push("X")
    mouse(P, y: 0, x: 6)
    type("a")
    mouse(Curses::BUTTON2_PRESSED, y: 0, x: 5)
    mouse(Curses::BUTTON2_RELEASED, y: 0, x: 8)

    assert_equal("hello world foo\nsecond line here\nthird", @buffer.to_s)
    assert_nil(Textbringer::Mouse.gesture.press)
  end

  def test_middle_and_right_press_during_active_left_drag_are_ignored
    KILL_RING.push("X")
    mouse(P, y: 0, x: 6)
    mouse(Curses::BUTTON2_PRESSED, y: 0, x: 2)
    mouse(Curses::BUTTON2_RELEASED, y: 0, x: 2)
    mouse(Curses::BUTTON3_PRESSED, y: 0, x: 2)
    mouse(Curses::BUTTON3_RELEASED, y: 0, x: 2)
    mouse(R, y: 0, x: 11)

    assert_equal("hello world foo\nsecond line here\nthird", @buffer.to_s)
    assert_equal(6, @buffer.mark)
    assert_equal(11, @buffer.point)
  end
end
