require "test_helper"

# Capybara 3.40 resets Chrome between tests by clearing storage for the origin
# "*", which Chrome 158 rejects as an invalid URL. The tests only ever visit
# the app's own server, so clearing that origin is the same reset.
module ClearAppOriginOnReset
  private

  def execute_cdp(cmd, params = {})
    return super unless cmd == "Storage.clearDataForOrigin" && params[:origin] == "*"

    super(cmd, params.merge(origin: Capybara.current_session.server.base_url))
  end
end
Capybara::Selenium::Driver::ChromeDriver.prepend(ClearAppOriginOnReset)

class ApplicationSystemTestCase < ActionDispatch::SystemTestCase
  include Warden::Test::Helpers
  # Pin the browser locale so assertions match I18n defaults regardless of the
  # machine's system language.
  driven_by :selenium, using: :headless_chrome, screen_size: [ 1400, 1400 ] do |options|
    options.add_preference("intl.accept_languages", "en-US")
  end
end
