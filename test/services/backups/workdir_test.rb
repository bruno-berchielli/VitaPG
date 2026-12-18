require "test_helper"

module Backups
  class WorkdirTest < ActiveSupport::TestCase
    setup do
      @run_id = 900_000 + SecureRandom.random_number(99_999)
    end

    teardown do
      Dir.glob(File.join(Dir.tmpdir, "vitapg-run-#{@run_id}[-.]*")).each { |path| FileUtils.rm_rf(path) }
    end

    test "yields a directory and removes it and its lock afterwards" do
      seen = nil

      Workdir.within(@run_id) do |dir|
        seen = dir
        assert Dir.exist?(dir)
        assert File.exist?(lock_path)
      end

      assert_not Dir.exist?(seen)
      assert_not File.exist?(lock_path)
    end

    test "cleans up when the block raises, and reports the block's error" do
      seen = nil

      error = assert_raises(RuntimeError) do
        Workdir.within(@run_id) do |dir|
          seen = dir
          FileUtils.rm_rf(dir)
          raise "pg_dump failed"
        end
      end

      assert_equal "pg_dump failed", error.message
      assert_not Dir.exist?(seen)
      assert_not File.exist?(lock_path)
    end

    test "keeps the directory of a live owner" do
      entered = Queue.new
      leave = Queue.new
      owner = Thread.new do
        Workdir.within(@run_id) do |dir|
          entered << dir
          leave.pop
        end
      end
      dir = entered.pop

      Workdir.remove_orphans { flunk "a locked directory is not legacy" }

      assert Dir.exist?(dir)
    ensure
      leave << true
      owner&.join
    end

    test "removes the directory of an owner that was killed" do
      reader, writer = IO.pipe
      pid = fork do
        reader.close
        Workdir.within(@run_id) do |dir|
          writer.puts(dir)
          writer.flush
          sleep
        end
      end
      writer.close
      dir = reader.gets.chomp
      Process.kill("KILL", pid)
      Process.wait(pid)

      Workdir.remove_orphans { flunk "a directory with a lock file is not legacy" }

      assert_not Dir.exist?(dir)
      assert_not File.exist?(lock_path)
    ensure
      reader&.close
    end

    test "leaves a directory without a lock file to the block" do
      kept = Dir.mktmpdir("vitapg-run-#{@run_id}-")
      asked = []

      Workdir.remove_orphans { |run_id, dir| asked << [ run_id, dir ] && false }
      assert Dir.exist?(kept)
      assert_includes asked, [ @run_id, kept ]

      Workdir.remove_orphans { |run_id, _dir| run_id == @run_id }
      assert_not Dir.exist?(kept)
    end

    private

    def lock_path
      File.join(Dir.tmpdir, "vitapg-run-#{@run_id}.lock")
    end
  end
end
