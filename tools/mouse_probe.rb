# frozen_string_literal: true

require "curses"

path, interval, mode = ARGV
path ||= "mouse-#{Time.now.strftime('%Y%m%d-%H%M%S')}.log"
interval ||= "default"
mode ||= "auto"
abort "usage: ruby tools/mouse_probe.rb [new.log [default|MS [auto|1002]]]" unless
  (interval == "default" || /\A\d+\z/.match?(interval)) && %w[auto 1002].include?(mode)

File.open(path, "wx", 0o600) do |log|
  log.sync = true
  begin
    screen = Curses.init_screen
    Curses.noecho
    Curses.cbreak
    screen.keypad(true)
    Curses.mouseinterval(Integer(interval, 10)) unless interval == "default"
    mask = Curses.mousemask(Curses::ALL_MOUSE_EVENTS | Curses::REPORT_MOUSE_POSITION)
    log.puts "# #{Curses::VERSION} TERM=#{ENV['TERM']} tmux=#{ENV.key?('TMUX')} interval=#{interval} mode=#{mode}"
    log.printf "# mask=0x%08x REPORT=0x%08x\n", mask, Curses::REPORT_MOUSE_POSITION
    log.puts "# elapsed_ms x y bstate"
    start = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    screen.addstr("Mouse probe: q to quit")
    screen.refresh
    ($stdout << "\e[?1002h").flush if mode == "1002"
    loop do
      key = screen.getch
      break if key == "q" || key.nil?
      next unless key == Curses::KEY_MOUSE && (event = Curses.getmouse)

      elapsed = Process.clock_gettime(Process::CLOCK_MONOTONIC) - start
      log.printf "%.3f %d %d 0x%08x\n", elapsed * 1000, event.x, event.y, event.bstate
    end
  ensure
    ($stdout << "\e[?1002l").flush if mode == "1002"
    Curses.close_screen
  end
end
puts path
