# frozen_string_literal: true

module Backups
  # Cleans up after runs whose worker died without unwinding (SIGKILL, OOM,
  # reboot). Runner's own error handling never ran for those, so the run would
  # stay in progress forever and block every later run of its routine, its
  # work directory would keep its partial dump, and an upload could stay open.
  #
  # A live run bumps updated_at every few seconds while dumping or uploading
  # (BackupRun#progress!), so silence past STALE_AFTER means nobody is on it.
  class InterruptedRunSweeper < ApplicationService
    STALE_AFTER = 1.hour

    def call
      BackupRun.in_progress.where(updated_at: ...STALE_AFTER.ago).find_each { |run| fail_run(run) }
      remove_orphan_workdirs
    end

    private

    def fail_run(run)
      abort_upload(run) if run.uploading?

      if run.cancel_requested?
        run.update!(status: :canceled, finished_at: Time.current)
        run.log!(message: "Backup canceled", status: :warning)
        return
      end

      message = "Interrupted: no activity for over #{STALE_AFTER.inspect}, the worker stopped mid-run"
      run.update!(status: :failed, finished_at: Time.current, error_message: message)
      run.log!(message: message, status: :error)
      Notifications::Dispatcher.call(run)
    rescue => e
      Rails.error.report(e, context: { backup_run_id: run.id }, source: "backups")
    end

    def abort_upload(run)
      run.destination.adapter.abort_incomplete_uploads!(run.storage_key_stem)
    rescue => e
      Rails.error.report(e, context: { backup_run_id: run.id }, source: "backups")
    end

    # A directory without a lock file comes from a worker older than
    # Workdir's locks. Its run may have been created after the live ids were
    # read, so it also has to be older than STALE_AFTER.
    def remove_orphan_workdirs
      live = BackupRun.in_progress.pluck(:id).to_set

      Workdir.remove_orphans do |run_id, dir|
        !live.include?(run_id) && File.mtime(dir) < STALE_AFTER.ago
      rescue Errno::ENOENT
        false
      end
    end
  end
end
