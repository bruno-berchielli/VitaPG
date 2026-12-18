ENV["RAILS_ENV"] ||= "test"
require_relative "../config/environment"
require "rails/test_help"

module ActiveSupport
  class TestCase
    # Run tests in parallel with specified workers
    parallelize(workers: :number_of_processors)

    # Workers share the system tmp dir but not the database, so one worker's
    # sweeper would take another worker's run directories for orphans.
    parallelize_setup { |worker| ENV["TMPDIR"] = Dir.mktmpdir("vitapg-test-worker-#{worker}-") }
    parallelize_teardown { |_worker| FileUtils.rm_rf(ENV["TMPDIR"]) }

    # Setup all fixtures in test/fixtures/*.yml for all tests in alphabetical order.
    fixtures :all

    # Add more helper methods to be used by all tests here...
  end
end

class ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers
end
