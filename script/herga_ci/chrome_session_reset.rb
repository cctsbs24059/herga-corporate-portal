# frozen_string_literal: true

# Test worker only: Capybara 3.40.0 issue #2865, Chrome >= 158.
# Retire the entire ChromeDriver session instead of dropping the failing cleanup
# command. ChromeDriver owns its temporary profile; external profiles are banned.
require "bundler/setup"
require File.join(ENV.fetch("WP1C_WORKSPACE"), "socket_runtime_guard")
Wp1cSocketRuntimeGuard.verify!
raise "Browser reset correction is test-only" unless ENV["RAILS_ENV"] == "test" && ENV["RACK_ENV"] == "test"

require "capybara"
require "capybara/selenium/driver"
require "selenium-webdriver"
require "capybara/selenium/driver_specializations/chrome_driver"
require "tmpdir"
require "json"
require "digest"

module HergaCiChromeSessionReset
  def self.profile(browser)
    chrome = JSON.parse(JSON.generate(browser.capabilities.as_json)).fetch("chrome")
    path = File.realpath(chrome.fetch("userDataDir"))
    roots = [ Dir.tmpdir, "/tmp" ].map { |root| File.realpath(root) }.uniq
    unless roots.any? { |root| path.start_with?("#{root}/") } && File.directory?(path) && File.stat(path).uid == Process.uid
      raise "ChromeDriver did not provide an owned temporary profile"
    end
    path
  end

  # Selenium 4.52.0 local Chrome does not expose the Remote::Driver
  # session_id extension. Its pinned bridge owns the actual W3C session ID.
  # Hash in memory only; never emit the underlying identifier.
  def self.session_identity(browser)
    identifier = browser.send(:bridge).session_id
    raise "Missing WebDriver session identity" unless identifier.is_a?(String) && !identifier.empty?

    Digest::SHA256.hexdigest(identifier)
  end

  def self.affected?(browser)
    version = browser.capabilities.browser_version.to_s
    raise "Unknown Chrome browser version" unless version.match?(/\A\d+\.\d+\.\d+\.\d+\z/)
    version.split(".").first.to_i >= 158
  end

  module ProfileAuthority
    def browser
      if options[:browser] == :chrome
        chrome_options = options.fetch(:options)
        raw = JSON.parse(JSON.generate(chrome_options.as_json)).fetch("goog:chromeOptions")
        arguments = raw.fetch("args", [])
        if chrome_options.profile || raw["detach"] || raw["debuggerAddress"] || arguments.any? { |arg| arg.match?(/\A(?:--?)?(?:user-data-dir|profile-directory)(?:=|\z)/) }
          raise "Explicit Chrome profile or detached session is not permitted in this isolated reset contract"
        end
      end
      result = super
      if options[:browser] == :chrome && HergaCiChromeSessionReset.affected?(result)
        profile = HergaCiChromeSessionReset.profile(result)
        if Array(@herga_retired_profiles).include?(profile) || Array(@herga_retired_sessions).include?(HergaCiChromeSessionReset.session_identity(result))
          raise "Chrome session or profile was reused after reset"
        end
      end
      result
    end
  end

  module Reset
    def reset!
      return super unless @browser && HergaCiChromeSessionReset.affected?(@browser)

      profile = HergaCiChromeSessionReset.profile(@browser)
      session = HergaCiChromeSessionReset.session_identity(@browser)
      # Direct quit is intentional: unlike the Capybara convenience quit,
      # failures here are not rescued. No session can proceed after a failed quit.
      @browser.quit
      @browser = nil
      @frame_handles.clear
      (@herga_retired_profiles ||= []) << profile
      (@herga_retired_sessions ||= []) << session
      puts "HERGA fresh Chrome session reset: PASS"
    end
  end
end

raise "Capybara reset correction requires exact version 3.40.0" unless Gem.loaded_specs.fetch("capybara").version.to_s == "3.40.0"
raise "Selenium reset correction requires exact version 4.52.0" unless Gem.loaded_specs.fetch("selenium-webdriver").version.to_s == "4.52.0"

Capybara::Selenium::Driver.prepend(HergaCiChromeSessionReset::ProfileAuthority)
Capybara::Selenium::Driver::ChromeDriver.prepend(HergaCiChromeSessionReset::Reset)
