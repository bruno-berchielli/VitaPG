require "test_helper"

module Backups
  class PgDumpCommandTest < ActiveSupport::TestCase
    setup do
      @routine = backup_routines(:nightly)
    end

    test "builds a custom-format command with compression" do
      argv = PgDumpCommand.new(@routine, output_path: "/tmp/x.dump").argv

      assert_equal "pg_dump", argv.first
      assert_includes argv, "--format=custom"
      assert_includes argv, "--file=/tmp/x.dump"
      assert_includes argv, "--compress=6"
      assert_not argv.any? { |a| a.start_with?("--jobs") }
    end

    test "directory format supports parallel jobs and per-table compression" do
      @routine.assign_attributes(format: "directory", parallel_jobs: 4, compression_level: 9)
      argv = PgDumpCommand.new(@routine, output_path: "/tmp/dir").argv

      assert_includes argv, "--format=directory"
      assert_includes argv, "--jobs=4"
      assert_includes argv, "--compress=9"
    end

    test "maps exclusion lists and flags" do
      @routine.assign_attributes(tables_to_exclude: "logs, temp_stuff", tables_to_exclude_data: "audits", no_owner: true, no_privileges: true)
      argv = PgDumpCommand.new(@routine, output_path: "/tmp/x.dump").argv

      assert_includes argv, "--exclude-table=logs"
      assert_includes argv, "--exclude-table=temp_stuff"
      # Excluded tables also exclude data so extension config tables
      # (pg_cron's cron.job) are actually skipped.
      assert_includes argv, "--exclude-table-data=logs"
      assert_includes argv, "--exclude-table-data=temp_stuff"
      assert_includes argv, "--exclude-table-data=audits"
      assert_includes argv, "--no-owner"
      assert_includes argv, "--no-privileges"
    end

    test "reads under row-level security only when the routine asks for it" do
      assert_not_includes PgDumpCommand.new(@routine, output_path: "/tmp/x.dump").argv, "--enable-row-security"

      @routine.enable_row_security = true

      assert_includes PgDumpCommand.new(@routine, output_path: "/tmp/x.dump").argv, "--enable-row-security"
    end

    test "a table listed in both exclusion fields produces no duplicate flags" do
      @routine.assign_attributes(tables_to_exclude: "cron.job", tables_to_exclude_data: "cron.job, audits")
      argv = PgDumpCommand.new(@routine, output_path: "/tmp/x.dump").argv

      assert_equal 1, argv.count("--exclude-table=cron.job")
      assert_equal 1, argv.count("--exclude-table-data=cron.job")
      assert_equal argv, argv.uniq
    end

    test "source size leaves out tables whose data is not dumped" do
      @routine.assign_attributes(tables_to_exclude: "cron.job", tables_to_exclude_data: "public.versions, audits")
      sql = PgDumpCommand.new(@routine, output_path: nil).source_size_sql

      assert_includes sql, "AND NOT (n.nspname LIKE 'cron' AND c.relname LIKE 'job')"
      assert_includes sql, "AND NOT (n.nspname LIKE 'public' AND c.relname LIKE 'versions')"
      assert_includes sql, "AND NOT (c.relname LIKE 'audits')"
    end

    test "source size follows pg_dump pattern rules" do
      @routine.assign_attributes(tables_to_exclude_data: %(Logs_*, "Mixed.Case"."it's"))
      sql = PgDumpCommand.new(@routine, output_path: nil).source_size_sql

      assert_includes sql, %q(c.relname LIKE 'logs\_%')
      assert_includes sql, %q(n.nspname LIKE 'Mixed.Case' AND c.relname LIKE 'it''s')
    end

    test "never contains credentials" do
      line = PgDumpCommand.new(@routine, output_path: "/tmp/x.dump").to_log_line

      assert_no_match(/secret/, line)
      assert_no_match(/backup_reader/, line)
    end

    test "file extension follows format and compression" do
      assert_equal ".dump", PgDumpCommand.new(@routine, output_path: nil).file_extension

      @routine.format = "plain"
      assert_equal ".sql.gz", PgDumpCommand.new(@routine, output_path: nil).file_extension

      @routine.compression_level = 0
      assert_equal ".sql", PgDumpCommand.new(@routine, output_path: nil).file_extension

      @routine.format = "directory"
      assert_equal "", PgDumpCommand.new(@routine, output_path: nil).file_extension
    end
  end
end
