# frozen_string_literal: true

require_relative "../../test_helper"

class TestStartup < MouseTestCase
  MOUSE_LIB = File.expand_path("../../../lib/textbringer/mouse.rb", __dir__)

  # txtb は Window.start のブロック内でプラグインを読み込むため、
  # start のフックに頼らず、読み込み時点でマウスを有効にする必要がある。
  def test_enables_mouse_when_loaded_after_window_start
    assert_equal(Curses::ALL_MOUSE_EVENTS | Curses::REPORT_MOUSE_POSITION,
                 mask_after_loading(started: true))
  end

  def test_does_not_touch_curses_when_loaded_before_window_start
    assert_equal(0, mask_after_loading(started: false))
  end

  def test_button5_does_not_collide_with_modifier_bits
    modifiers = Curses::BUTTON_CTRL | Curses::BUTTON_SHIFT | Curses::BUTTON_ALT
    assert_equal(0, Curses::BUTTON5_PRESSED & modifiers)
  end

  def test_button5_follows_the_ncurses_mouse_abi
    expected = Curses::BUTTON4_PRESSED == 0x10000 ? 0x200000 : 0x8000000
    assert_equal(expected, Curses::BUTTON5_PRESSED)
  end

  private

  # 再読み込みは Window.start を二重に包むので、別プロセスで確かめる
  def mask_after_loading(started:)
    script = <<~RUBY
      require "textbringer"
      module Curses
        def self.mousemask(mask) = $mask = mask
      end
      $mask = 0
      Textbringer::Window.class_variable_set(:@@started, #{started})
      load #{MOUSE_LIB.dump}
      print $mask
    RUBY
    output = IO.popen([RbConfig.ruby, "-e", script], &:read)
    assert_predicate($?, :success?)
    Integer(output)
  end
end
