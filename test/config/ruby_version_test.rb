require "test_helper"

class RubyVersionTest < ActiveSupport::TestCase
  test "the Docker image builds on the Ruby that .ruby-version names" do
    version = Rails.root.join(".ruby-version").read.strip.delete_prefix("ruby-")

    assert_match(/^ARG RUBY_VERSION=#{Regexp.escape(version)}$/, Rails.root.join("Dockerfile").read)
  end
end
