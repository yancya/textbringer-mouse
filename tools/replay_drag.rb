# frozen_string_literal: true

# Drive a real txtb in a PTY with legacy xterm mouse packets and print what the
# editor made of them. No emulator or real mouse involved (kmous must be ESC [ M).
#
#   bundle exec ruby tools/replay_drag.rb [auto|button_event]
require "pty"
require "timeout"
require "tmpdir"
require "io/console"
require "json"

tracking = ARGV.fetch(0, "auto")
abort "usage: ruby tools/replay_drag.rb [auto|button_event]" unless %w[auto button_event].include?(tracking)

lib = File.expand_path("../lib", __dir__)
Dir.mktmpdir("replay-drag") do |home|
  dump = File.join(home, "dump.jsonl")
  text = File.join(home, "sample.txt")
  File.write(text, "hello world foo\nsecond line here\nthird\n" + (4..40).map { |i| "line #{i}\n" }.join)
  File.write(File.join(home, ".textbringer.rb"), <<~RUBY)
    CONFIG[:mouse_drag_select] = true
    CONFIG[:mouse_drag_tracking] = :#{tracking}
    require "textbringer/mouse"
    define_command(:replay_dump) do
      b = Buffer.current
      mark = begin; b.mark; rescue EditorError; nil; end
      File.write(#{dump.dump}, JSON.generate(
        point: b.point, mark: mark, active: b.mark_active? ? true : false,
        visible_mark: b.visible_mark&.location,
        region: mark && b.substring(*[mark, b.point].minmax),
        top: Window.current.top_of_window.location,
        kill: (KILL_RING.current rescue nil)
      ) + "\\n", mode: "a")
    end
    GLOBAL_MAP.define_key("\\C-o", :replay_dump)
  RUBY

  env = { "TERM" => "xterm-256color", "TMUX" => nil, "HOME" => home, "RUBYLIB" => lib }
  output = +""
  PTY.spawn(env, "bundle", "exec", "txtb", text) do |r, w, pid|
    r.winsize = [24, 80]
    reader = Thread.new do
      loop { output << r.readpartial(4096) }
    rescue Errno::EIO, EOFError
      nil
    end
    Timeout.timeout(20) do
      sleep 0.05 until output.include?("sample.txt")
      sleep 0.3
      packet = ->(button, x, y) { w.write("\e[M" + [32 + button, 33 + x, 33 + y].pack("C*")) }
      labels = []
      step = lambda do |label, &block|
        block.call
        sleep 0.15
        w.write("\x0f") # C-o
        sleep 0.15
        labels << label
      end
      click = lambda do |x, y|
        packet.call(0, x, y)
        sleep 0.03
        packet.call(3, x, y)
        sleep 0.04
      end

      step.call("fast drag 0:6 -> 0:11") do
        packet.call(0, 6, 0)
        5.times { |i| sleep 0.005; packet.call(32, 7 + i, 0) }
        packet.call(3, 11, 0)
      end
      step.call("M-w after drag") { w.write("\ew") }
      step.call("single click 2:1") { click.call(1, 2) }
      sleep 0.4
      step.call("double click 1:1") { 2.times { click.call(1, 1) } }
      sleep 0.4
      step.call("triple click 1:1") { 3.times { click.call(1, 1) } }
      sleep 0.4
      step.call("backward drag over lines 1:4 -> 0:2") do
        packet.call(0, 4, 1)
        sleep 0.2
        packet.call(32, 3, 0)
        sleep 0.05
        packet.call(3, 2, 0)
      end
      step.call("wheel down while idle") { packet.call(65, 5, 5) }
      step.call("wheel up") { packet.call(64, 5, 5) }

      w.write("\x18\x03") # C-x C-c
      Process.wait(pid)
      reader.join(2)
      puts "terminal modes: #{output.scan(/\e\[\?(?:1000|1002|1003|1006)[hl]/).tally.inspect}"
      File.readlines(dump).zip(labels) { |line, label| puts "#{label}: #{line}" }
    end
  ensure
    Process.kill("KILL", pid) rescue nil
  end
end
