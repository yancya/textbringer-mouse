# frozen_string_literal: true

# 擬似端末で txtb を起動し、中ボタンの入力を従来形式（ESC [ M）で注入して、
# エディタ側の結果を表示する。実機の端末もマウスも使わない。
# HOME を一時ディレクトリに向けるので、利用者の設定は読まない。
# システムのクリップボードにも触れない（M-y はキルリングだけを使う yank_pop に割り当て直す）。
#
#   bundle exec ruby tools/replay_middle_paste.rb
require "pty"
require "timeout"
require "tmpdir"
require "io/console"
require "json"

lib = File.expand_path("../lib", __dir__)
Dir.mktmpdir("replay-middle") do |home|
  dump = File.join(home, "dump.jsonl")
  text = File.join(home, "sample.txt")
  File.write(text, "hello world foo\nsecond line here\nthird\nfourth\n")
  File.write(File.join(home, ".textbringer.rb"), <<~RUBY)
    require "textbringer/mouse"
    # main の Window.start フックは、設定ファイルから読み込む時点では通過済みで働かない
    # （#21 で扱っている）。この再生では中クリックだけを見たいので、ここで直接有効にする。
    Curses.mousemask(Curses::ALL_MOUSE_EVENTS | Curses::REPORT_MOUSE_POSITION)
    KILL_RING.push("OLDER")
    KILL_RING.push("NEW")
    GLOBAL_MAP.define_key("\\M-y", :yank_pop)
    define_command(:replay_dump) do
      b = Buffer.current
      File.write(#{dump.dump}, JSON.generate(
        lines: b.to_s.lines(chomp: true).first(4), point: b.point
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
    Timeout.timeout(30) do
      sleep 0.05 until output.include?("sample.txt")
      sleep 0.3
      # ボタンコード 1 が中ボタン押下、3 が解放
      packet = ->(button, x, y) { w.write("\e[M" + [32 + button, 33 + x, 33 + y].pack("C*")) }
      labels = []
      step = lambda do |label, &block|
        block.call
        sleep 0.4 # ncurses がクリックを確定するまで待つ
        w.write("\x0f") # C-o
        sleep 0.15
        labels << label
      end

      step.call("1行目 x=6 を 30 ms で離す") do
        packet.call(1, 6, 0)
        sleep 0.03
        packet.call(3, 6, 0)
      end
      # 間に別のコマンド（C-o の記録も含む）を挟むと M-y は使えないので、1手順にまとめる
      step.call("1行目 x=0 を 30 ms で離し、続けて M-y") do
        packet.call(1, 0, 0)
        sleep 0.03
        packet.call(3, 0, 0)
        sleep 0.4
        w.write("\ey")
      end
      step.call("2行目 x=0 で 300 ms 押し続けて離す") do
        packet.call(1, 0, 1)
        sleep 0.3
        packet.call(3, 0, 1)
      end
      step.call("3行目 x=0 を 40 ms 間隔で2連打") do
        2.times do
          packet.call(1, 0, 2)
          sleep 0.03
          packet.call(3, 0, 2)
          sleep 0.04
        end
      end
      step.call("4行目 x=0 で押し、300 ms 後に x=3 で離す") do
        packet.call(1, 0, 3)
        sleep 0.3
        packet.call(3, 3, 3)
      end

      w.write("\x18\x03") # C-x C-c
      sleep 0.3
      w.write("yes\r") # 未保存の変更を捨てて終了
      Process.wait(pid)
      reader.join(2)
      File.readlines(dump).zip(labels) { |line, label| puts "#{label}: #{line}" }
    end
  ensure
    begin
      Process.kill("KILL", pid)
    rescue Errno::ESRCH
      nil
    end
  end
end
