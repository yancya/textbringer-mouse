# frozen_string_literal: true

# Replay legacy xterm packets through ncurses. No emulator or real mouse involved.
require "pty"
require "timeout"
require "io/console"

interval, gesture = ARGV
abort "usage: ruby tools/replay_mouse.rb default|50|0 slow|fast" unless
  %w[default 50 0].include?(interval) && %w[slow fast].include?(gesture)

path = "replay-#{gesture}-#{interval}-#{Process.pid}.log"
probe = File.expand_path("mouse_probe.rb", __dir__)
PTY.spawn({ "TERM" => "xterm-256color", "TMUX" => nil }, RbConfig.ruby, probe, path, interval) do |r, w, pid|
  r.winsize = [24, 80]
  Timeout.timeout(10) do
    output = +""
    output << r.readpartial(4096) until output.include?("quit")
    p output.scan(/\e\[\?[0-9;]+[hl]/)
    packet = ->(button, x) { w.write("\e[M" + [32 + button, 33 + x, 38].pack("C*")) }
    packet.call(0, 2)
    if gesture == "slow"
      sleep 0.35
      packet.call(32, 3)
      sleep 0.22
      packet.call(32, 4)
      sleep 0.22
      packet.call(3, 4)
    else
      40.times { |i| sleep 0.005; packet.call(32, 3 + i) }
      packet.call(3, 42)
    end
    sleep 0.45
    [1, 2, 3].each do |count|
      count.times do
        packet.call(0, 10)
        sleep 0.03
        packet.call(3, 10)
        sleep 0.04
      end
      sleep 0.4
    end
    w.write("q")
    begin
      closing = r.read
    rescue Errno::EIO # Linux PTY EOF
      closing = nil
    end
    _, status = Process.wait2(pid)
    abort closing.to_s unless status.success?
  end
end
puts path, File.read(path)
