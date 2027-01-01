# frozen_string_literal: true

# 中ボタンの押下と解放を擬似端末から ncurses に注入し、getmouse が返す bstate を表示する。
# 実機の端末もマウスも使わない。従来形式（ESC [ M）だけを注入する。
#
#   bundle exec ruby tools/replay_middle_click.rb            # 既定の mouseinterval
#   bundle exec ruby tools/replay_middle_click.rb 0          # mouseinterval(0)
require "curses"
require "pty"
require "timeout"
require "io/console"

NAMES = %w[
  BUTTON1_RELEASED BUTTON1_PRESSED BUTTON1_CLICKED
  BUTTON2_RELEASED BUTTON2_PRESSED BUTTON2_CLICKED
  BUTTON2_DOUBLE_CLICKED BUTTON2_TRIPLE_CLICKED
  BUTTON3_RELEASED BUTTON3_PRESSED BUTTON3_CLICKED
  BUTTON_SHIFT BUTTON_CTRL BUTTON_ALT REPORT_MOUSE_POSITION
].select { |name| Curses.const_defined?(name) }

def describe(bstate)
  names = NAMES.select { |name| bstate & Curses.const_get(name) != 0 }
  format("0x%08x %s", bstate, names.join("|"))
end

if ARGV.first == "--probe"
  interval = ARGV[1]
  begin
    screen = Curses.init_screen
    Curses.noecho
    Curses.cbreak
    screen.keypad(true)
    Curses.mouseinterval(Integer(interval, 10)) unless interval == "default"
    Curses.mousemask(Curses::ALL_MOUSE_EVENTS | Curses::REPORT_MOUSE_POSITION)
    screen.addstr("ready")
    screen.refresh
    start = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    File.open(ARGV[2], "w") do |log|
      loop do
        key = screen.getch
        break if key == "q" || key.nil?

        elapsed = (Process.clock_gettime(Process::CLOCK_MONOTONIC) - start) * 1000
        if key == Curses::KEY_MOUSE && (event = Curses.getmouse)
          log.printf("%7.1f ms  x=%d  %s\n", elapsed, event.x, describe(event.bstate))
        else
          log.printf("%7.1f ms  key %p\n", elapsed, key)
        end
      end
    end
  ensure
    Curses.close_screen
  end
  exit
end

interval = ARGV.first || "default"
abort "usage: ruby tools/replay_middle_click.rb [default|MS]" unless
  interval == "default" || /\A\d+\z/.match?(interval)

# [説明, x, [[ボタンコード, 次の入力までの秒数], ...]]
# ボタンコードは xterm の従来形式。1 が中ボタン押下、3 が解放、+4 が Shift。
GESTURES = [
  ["30 ms で離す", 10, [[1, 0.03], [3, 0.6]]],
  ["300 ms 押し続ける", 20, [[1, 0.3], [3, 0.6]]],
  ["30 ms のクリックを 40 ms 間隔で2回", 30, [[1, 0.03], [3, 0.04], [1, 0.03], [3, 0.6]]],
  ["Shift を押しながら 30 ms で離す", 40, [[5, 0.03], [7, 0.6]]],
].freeze

log = File.join(Dir.pwd, "replay-middle-#{interval}-#{Process.pid}.log")
PTY.spawn({ "TERM" => "xterm-256color", "TMUX" => nil },
          RbConfig.ruby, __FILE__, "--probe", interval, log) do |r, w, pid|
  r.winsize = [24, 80]
  Timeout.timeout(20) do
    output = +""
    output << r.readpartial(4096) until output.include?("ready")
    puts "# #{Curses::VERSION} interval=#{interval} 端末へのモード指定: #{output.scan(/\e\[\?[0-9;]+[hl]/).inspect}"
    GESTURES.each do |_, x, packets|
      packets.each do |button, wait|
        w.write("\e[M" + [32 + button, 33 + x, 38].pack("C*"))
        sleep wait
      end
    end
    w.write("q")
    begin
      r.read
    rescue Errno::EIO # Linux では PTY の終端が EIO になる
      nil
    end
    Process.wait(pid)
  end
end
GESTURES.each { |name, x, _| puts "# x=#{x}: #{name}" }
puts File.read(log)
File.delete(log)
