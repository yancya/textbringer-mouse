# frozen_string_literal: true

require "test_helper"

# 中クリックペースト（yank at click）のテスト
class TestMiddleClick < MouseTestCase
  def setup
    super
    @window = create_test_window(width: 80, height: 24, content: "abc   xyz")
    @buffer = @window.buffer
    KILL_RING.clear
    Textbringer::Mouse.middle_press = nil
  end

  def teardown
    super
    Textbringer::Mouse.middle_press = nil
    KILL_RING.clear
  end

  def test_middle_click_moves_point_and_yanks
    KILL_RING.push("HELLO")

    # "xyz" の "x" (x=6) を中クリック
    Curses.push_mouse_event(bstate: Curses::BUTTON2_CLICKED, x: 6, y: 0)
    @window.send(:handle_mouse_event)

    assert_equal("abc   HELLOxyz", @buffer.to_s)
    assert_equal(6 + "HELLO".bytesize, @buffer.point)
  end

  def test_middle_click_with_empty_kill_ring_moves_point_without_crash
    # KILL_RINGは空 (setupでclear済み)
    assert_nothing_raised do
      Curses.push_mouse_event(bstate: Curses::BUTTON2_CLICKED, x: 6, y: 0)
      @window.send(:handle_mouse_event)
    end

    assert_equal("abc   xyz", @buffer.to_s) # 挿入は起きない
    assert_equal(6, @buffer.point) # pointはクリック位置まで移動している
  end

  def test_middle_click_on_modeline_does_not_yank
    KILL_RING.push("HELLO")
    modeline_y = @window.y + @window.lines - 1

    Curses.push_mouse_event(bstate: Curses::BUTTON2_CLICKED, x: 0, y: modeline_y)
    @window.send(:handle_mouse_event)

    assert_equal("abc   xyz", @buffer.to_s)
  end

  def test_button2_clicked_dispatches_to_middle_click_handler
    called_with = nil
    @window.define_singleton_method(:handle_middle_click) do |y, x|
      called_with = [y, x]
    end

    Curses.push_mouse_event(bstate: Curses::BUTTON2_CLICKED, x: 3, y: 0)
    @window.send(:handle_mouse_event)

    assert_equal([0, 3], called_with)
  end
  # --- 中クリック後の M-y ---

  def test_yank_pop_after_middle_click_replaces_the_pasted_text
    with_controller do
      KILL_RING.push("older")
      KILL_RING.push("new")

      Curses.push_mouse_event(bstate: Curses::BUTTON2_CLICKED, x: 6, y: 0)
      @window.send(:handle_mouse_event)
      assert_equal("abc   newxyz", @buffer.to_s)

      Commands.yank_pop
      assert_equal("abc   olderxyz", @buffer.to_s)
    end
  end

  def test_failed_middle_click_yank_does_not_enable_yank_pop
    with_controller do |controller|
      # キルリングは空なのでヤンクは起きない
      Curses.push_mouse_event(bstate: Curses::BUTTON2_CLICKED, x: 6, y: 0)
      @window.send(:handle_mouse_event)

      assert_nil(controller.last_command)
    end
  end

  def test_middle_click_on_read_only_buffer_moves_point_without_crash
    with_controller do |controller|
      KILL_RING.push("HELLO")
      @buffer.read_only = true

      assert_nothing_raised do
        Curses.push_mouse_event(bstate: Curses::BUTTON2_CLICKED, x: 6, y: 0)
        @window.send(:handle_mouse_event)
      end

      assert_equal("abc   xyz", @buffer.to_s)
      assert_equal(6, @buffer.point)
      assert_nil(controller.last_command)
    end
  end

  # --- ncurses がクリックにまとめなかった押下と解放 ---
  # 押してから離すまでが mouseinterval（既定で約 1/6 秒）を超えると、
  # BUTTON2_CLICKED ではなく BUTTON2_PRESSED と BUTTON2_RELEASED が別々に届く。

  def test_press_and_release_on_the_same_cell_yanks_once
    KILL_RING.push("HELLO")

    middle(Curses::BUTTON2_PRESSED, x: 6)
    assert_equal("abc   xyz", @buffer.to_s) # 押下だけでは貼らない

    middle(Curses::BUTTON2_RELEASED, x: 6)
    assert_equal("abc   HELLOxyz", @buffer.to_s)
  end

  def test_release_on_a_different_cell_does_not_yank
    KILL_RING.push("HELLO")

    middle(Curses::BUTTON2_PRESSED, x: 6)
    middle(Curses::BUTTON2_RELEASED, x: 2)

    assert_equal("abc   xyz", @buffer.to_s)
    assert_equal(0, @buffer.point) # point も動かさない
  end

  def test_release_without_press_does_not_yank
    KILL_RING.push("HELLO")

    middle(Curses::BUTTON2_RELEASED, x: 6)

    assert_equal("abc   xyz", @buffer.to_s)
  end

  def test_second_release_after_one_press_does_not_yank_again
    KILL_RING.push("HELLO")

    middle(Curses::BUTTON2_PRESSED, x: 6)
    middle(Curses::BUTTON2_RELEASED, x: 6)
    middle(Curses::BUTTON2_RELEASED, x: 6)

    assert_equal("abc   HELLOxyz", @buffer.to_s)
  end

  def test_other_button_event_between_press_and_release_cancels_the_yank
    KILL_RING.push("HELLO")

    middle(Curses::BUTTON2_PRESSED, x: 6)
    middle(Curses::BUTTON1_CLICKED, x: 6)
    middle(Curses::BUTTON2_RELEASED, x: 6)

    assert_equal("abc   xyz", @buffer.to_s)
  end

  def test_key_input_between_press_and_release_cancels_the_yank
    KILL_RING.push("HELLO")

    middle(Curses::BUTTON2_PRESSED, x: 6)
    @window.instance_variable_get(:@key_buffer).push("a") # 次の get_char が返すキー
    assert_equal("a", @window.get_char)
    middle(Curses::BUTTON2_RELEASED, x: 6)

    assert_equal("abc   xyz", @buffer.to_s)
  end

  def test_press_and_release_with_shift_yanks
    KILL_RING.push("HELLO")

    middle(Curses::BUTTON2_PRESSED | Curses::BUTTON_SHIFT, x: 6)
    middle(Curses::BUTTON2_RELEASED | Curses::BUTTON_SHIFT, x: 6)

    assert_equal("abc   HELLOxyz", @buffer.to_s)
  end

  # --- 素早い連打 ---
  # ncurses は連打を BUTTON2_DOUBLE_CLICKED / BUTTON2_TRIPLE_CLICKED の1件にまとめる。

  def test_double_and_triple_middle_click_yank_once_each
    KILL_RING.push("HELLO")

    middle(Curses::BUTTON2_DOUBLE_CLICKED, x: 6)
    assert_equal("abc   HELLOxyz", @buffer.to_s)

    middle(Curses::BUTTON2_TRIPLE_CLICKED, x: 0)
    assert_equal("HELLOabc   HELLOxyz", @buffer.to_s)
  end

  private

  def middle(bstate, x:, y: 0)
    Curses.push_mouse_event(bstate: bstate, x: x, y: y)
    @window.send(:handle_mouse_event)
  end

  def with_controller
    previous = Controller.current
    controller = Controller.current = Controller.new
    yield controller
  ensure
    Controller.current = previous
    controller&.close
  end
end
