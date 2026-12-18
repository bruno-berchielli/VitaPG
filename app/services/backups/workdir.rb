# frozen_string_literal: true

module Backups
  # A run's scratch directory, owned through an flock on a sibling lock file.
  # The kernel drops the lock when the owning process dies, however it dies
  # (SIGKILL, OOM, reboot), so the sweeper tells a live run's directory from
  # an orphan by trying the lock, without consulting the database or a clock.
  #
  # The lock is taken before the directory exists, so a directory is never
  # visible without its owner holding the lock.
  class Workdir
    PREFIX = "vitapg-run-"

    class << self
      # @param run_id [Integer]
      # @yieldparam dir [String] the run's work directory, removed afterwards
      def within(run_id)
        lock = acquire(run_id)
        dir = Dir.mktmpdir("#{PREFIX}#{run_id}-")
        yield dir
      ensure
        FileUtils.rm_rf(dir) if dir
        release(lock) if lock
      end

      # Removes the directories whose owner is gone. A directory from before
      # locks existed has no lock file; whether it is still in use is left to
      # the block.
      #
      # @yieldparam run_id [Integer]
      # @yieldparam dir [String]
      # @yieldreturn [Boolean] true to remove an unlocked legacy directory
      def remove_orphans(&legacy_orphan)
        Dir.glob(File.join(Dir.tmpdir, "#{PREFIX}*")).each do |dir|
          run_id = dir[/#{PREFIX}(\d+)-/o, 1]&.to_i
          next if run_id.nil? || !File.directory?(dir)

          if File.exist?(lock_path(run_id))
            remove_if_unlocked(run_id, dir)
          elsif legacy_orphan.call(run_id, dir)
            FileUtils.rm_rf(dir)
          end
        end
      end

      private

      def lock_path(run_id)
        File.join(Dir.tmpdir, "#{PREFIX}#{run_id}.lock")
      end

      # A sweeper may unlink the file between our open and our flock; a lock
      # on a file no longer at the path protects nothing, so start over.
      def acquire(run_id)
        path = lock_path(run_id)

        loop do
          lock = File.open(path, File::RDWR | File::CREAT, 0o600)
          lock.flock(File::LOCK_EX)
          return lock if File.stat(path).ino == lock.stat.ino

          lock.close
        rescue Errno::ENOENT
          lock&.close
        end
      end

      def remove_if_unlocked(run_id, dir)
        lock = File.open(lock_path(run_id), File::RDWR)
        return unless lock.flock(File::LOCK_EX | File::LOCK_NB)

        FileUtils.rm_rf(dir)
        release(lock)
      rescue Errno::ENOENT
        nil
      ensure
        lock&.close unless lock&.closed?
      end

      # Unlinking while still holding the lock means nobody can lock this
      # path again and later mistake the directory for an orphan.
      def release(lock)
        File.unlink(lock.path)
      rescue Errno::ENOENT
        nil
      ensure
        lock.close
      end
    end
  end
end
