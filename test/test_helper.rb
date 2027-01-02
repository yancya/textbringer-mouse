# frozen_string_literal: true

$LOAD_PATH.unshift File.expand_path("../lib", __dir__)
require "textbringer"

# Cursesモック機能の実装
# textbringerのテストインフラを参考にしつつ、マウスイベント機能を拡張
# NOTE: textbringer/mouse を require する前に Curses のモックメソッドを定義する必要がある

module Curses
  # マウス定数（未定義の場合に定義）
  KEY_MOUSE = 409 unless defined?(KEY_MOUSE)

  BUTTON1_PRESSED = 0x2 unless defined?(BUTTON1_PRESSED)
  BUTTON1_RELEASED = 0x1 unless defined?(BUTTON1_RELEASED)
  BUTTON1_CLICKED = 0x4 unless defined?(BUTTON1_CLICKED)
  BUTTON1_DOUBLE_CLICKED = 0x8 unless defined?(BUTTON1_DOUBLE_CLICKED)
  BUTTON1_TRIPLE_CLICKED = 0x10 unless defined?(BUTTON1_TRIPLE_CLICKED)

  BUTTON2_PRESSED = 0x80 unless defined?(BUTTON2_PRESSED)
  BUTTON2_RELEASED = 0x40 unless defined?(BUTTON2_RELEASED)
  BUTTON2_CLICKED = 0x100 unless defined?(BUTTON2_CLICKED)

  BUTTON3_PRESSED = 0x2000 unless defined?(BUTTON3_PRESSED)
  BUTTON3_RELEASED = 0x1000 unless defined?(BUTTON3_RELEASED)
  BUTTON3_CLICKED = 0x4000 unless defined?(BUTTON3_CLICKED)

  BUTTON4_PRESSED = 0x80000 unless defined?(BUTTON4_PRESSED)    # スクロール上
  # BUTTON5_PRESSED（スクロール下）は lib 側の定義をそのまま使う

  ALL_MOUSE_EVENTS = 0xfffffff unless defined?(ALL_MOUSE_EVENTS)
  REPORT_MOUSE_POSITION = 0x8000000 unless defined?(REPORT_MOUSE_POSITION)

  # マウスイベントキュー
  @mouse_event_queue = []
  @mouse_mask = 0

  # モック用のマウスイベントクラス
  class MockMouseEvent
    attr_reader :id, :x, :y, :z, :bstate

    def initialize(id, x, y, z, bstate)
      @id = id
      @x = x
      @y = y
      @z = z
      @bstate = bstate
    end
  end

  class << self
    attr_accessor :mouse_event_queue, :mouse_mask, :mouse_interval
    
    # クリック合成間隔の設定（モック）。nil は「一度も呼ばれていない」
    def mouseinterval(interval)
      @mouse_interval = interval
      true
    end

    # マウスマスク設定（モック）
    def mousemask(mask)
      @mouse_mask = mask
      mask  # 成功時はマスクを返す
    end

    # マウスイベント取得（モック）
    def getmouse
      if @mouse_event_queue.empty?
        raise "No mouse event in queue"
      end
      @mouse_event_queue.shift
    end

    # テスト用：マウスイベントをキューに追加
    def push_mouse_event(bstate:, x:, y:, id: 0, z: 0)
      @mouse_event_queue << MockMouseEvent.new(id, x, y, z, bstate)
    end
  end
end

# Curses モックの準備ができたので、プラグインをロード
require "textbringer/mouse"

# ミニマルなテストケースベースクラス
require "test/unit"
require "stringio"

class MouseTestCase < Test::Unit::TestCase
  include Textbringer

  def setup
    # 各テスト前にマウスイベントキューをクリア
    Curses.mouse_event_queue.clear
    Curses.mouse_interval = nil
    reset_mouse_plugin_state

    # NOTE: Buffer.list / Window.list はどちらも class variable (@@list, @@current)
    # を参照するため、instance variable の @list/@current をリセットしても
    # 効果がなく、テスト間でウィンドウ/バッファが蓄積してしまう
    Buffer.class_variable_set(:@@list, [])
    Buffer.class_variable_set(:@@current, nil)

    Window.class_variable_set(:@@list, [])
    Window.class_variable_set(:@@current, nil)
  end

  def teardown
    Curses.mouse_event_queue.clear
    reset_mouse_plugin_state

    Buffer.class_variable_set(:@@list, [])
    Buffer.class_variable_set(:@@current, nil)
    Window.class_variable_set(:@@list, [])
    Window.class_variable_set(:@@current, nil)
  end

  # ドラッグ選択の設定・ジェスチャ状態・時計・端末出力先を既定に戻す
  def reset_mouse_plugin_state
    CONFIG[:mouse_drag_select] = false
    CONFIG[:mouse_drag_tracking] = :auto
    CONFIG[:mouse_double_click_interval] = 0.166
    @terminal_output = StringIO.new
    Textbringer::Mouse.terminal_output = @terminal_output
    Textbringer::Mouse.clock = nil
    Textbringer::Mouse.setup
    Curses.mouse_interval = nil
    @terminal_output.truncate(0)
    @terminal_output.rewind
  end
  
  # テスト用の簡易Window/Buffer生成ヘルパー
  def create_test_window(name: "*test*", width: 80, height: 24, x: 0, y: 0, content: nil)
    buffer = Buffer.new_buffer(name)
    buffer.insert(content) if content
    buffer.beginning_of_buffer

    # Window.new(lines, columns, y, x) の順番で引数を渡す
    window = Window.new(height, width, y, x)
    window.buffer = buffer

    # top_of_windowを設定
    window.instance_variable_set(:@top_of_window, buffer.new_mark)

    Window.class_variable_get(:@@list) << window
    Window.class_variable_set(:@@current, window)
    Buffer.class_variable_set(:@@current, buffer)

    window
  end
end
