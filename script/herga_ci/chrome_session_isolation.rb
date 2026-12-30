# frozen_string_literal: true

# Synthetic Rack application in the already verified test-only namespace.
# No Rails boot, external site, credentials or application database activity.
require "bundler/setup"
require File.join(ENV.fetch("WP1C_WORKSPACE"), "socket_runtime_guard")
Wp1cSocketRuntimeGuard.verify!
require "capybara"
require "capybara/selenium/driver"
require "selenium-webdriver"
require "json"

mode = ARGV.fetch(0)
raise "Unexpected browser proof mode" unless %w[reproduce verify].include?(mode)
require_relative "chrome_session_reset" if mode == "verify"

app = lambda do |env|
  cookie = env.fetch("HTTP_COOKIE", "").include?("herga_wp1h9_auth=synthetic")
  headers = { "content-type" => "text/html", "cache-control" => "no-store" }
  headers["set-cookie"] = "herga_wp1h9_auth=synthetic; Path=/; HttpOnly; SameSite=Lax" if env["PATH_INFO"] == "/set"
  state = cookie ? "authenticated" : "anonymous"
  [ 200, headers, [ "<html><title>HERGA private proof</title><body>#{state}</body></html>" ] ]
end
Capybara.server = :puma, { Silent: true }
Capybara.server_host = "127.0.0.1"
Capybara.register_driver(:herga_wp1h9_chrome) do |rack_app|
  opts = Selenium::WebDriver::Chrome::Options.new
  opts.add_argument("--headless")
  opts.add_argument("--disable-dev-shm-usage")
  Capybara::Selenium::Driver.new(rack_app, browser: :chrome, options: opts)
end

session = Capybara::Session.new(:herga_wp1h9_chrome, app)
begin
  session.visit("/set")
  browser = session.driver.browser
  version = browser.capabilities.browser_version.to_s
  if mode == "reproduce"
    # Reproduce the exact rejected command on the exact browser line.
    begin
      session.reset!
      raise "Expected uncorrected Capybara Chrome reset failure was not observed"
    rescue Selenium::WebDriver::Error::InvalidArgumentError => e
      raise unless e.message.lines.first.strip == "invalid argument: * is not a valid URL"
      raise unless e.backtrace.any? { |frame| frame.include?("chrome_driver.rb:54") && frame.include?("reset!") }

      puts JSON.generate({ status: "REPRODUCED", browser: version, command: "Storage.clearDataForOrigin", origin: "*",
                           exception: e.class.name, message: e.message.lines.first.strip })
    end
  else
    raise "Browser proof needs Chrome 158 or newer" unless version.split(".").first.to_i >= 158
    2.times do
      session.visit("/set")
      session.visit("/check")
      raise "Synthetic authentication was not established" unless session.has_text?("authenticated", exact: true)
      session.execute_script("localStorage.setItem('herga_wp1h9','synthetic'); sessionStorage.setItem('herga_wp1h9','synthetic'); document.cookie='herga_wp1h9_js=synthetic; Path=/'")
      result = session.evaluate_async_script(<<~JS)
        const done = arguments[arguments.length - 1];
        const req = indexedDB.open('herga_wp1h9', 1);
        req.onupgradeneeded = () => req.result.createObjectStore('proof');
        req.onerror = () => done(false);
        req.onsuccess = () => { req.result.close(); caches.open('herga_wp1h9').then(() => done(true), () => done(false)); };
      JS
      raise "Synthetic IndexedDB/cache state not established" unless result
      raise "Synthetic storage was not established" unless session.evaluate_script("localStorage.getItem('herga_wp1h9') === 'synthetic' && sessionStorage.getItem('herga_wp1h9') === 'synthetic' && document.cookie.includes('herga_wp1h9_js=synthetic')")

      old = session.driver.browser
      old_id = HergaCiChromeSessionReset.session_identity(old)
      old_profile = HergaCiChromeSessionReset.profile(old)
      session.reset!
      session.visit("/check")
      fresh = session.driver.browser
      raise "New Chrome session/profile was not observed" if old_id == HergaCiChromeSessionReset.session_identity(fresh) || old_profile == HergaCiChromeSessionReset.profile(fresh)
      raise "Authentication cookie survived reset" unless session.has_text?("anonymous", exact: true)
      raise "Browser storage survived reset" unless session.evaluate_script("localStorage.getItem('herga_wp1h9') === null && sessionStorage.getItem('herga_wp1h9') === null && !document.cookie.includes('herga_wp1h9_js')")
      result = session.evaluate_async_script(<<~JS)
        const done = arguments[arguments.length - 1];
        Promise.all([indexedDB.databases(), caches.keys()]).then(([dbs, keys]) =>
          done(!dbs.some(db => db.name === 'herga_wp1h9') && !keys.includes('herga_wp1h9')), () => done(false));
      JS
      raise "IndexedDB/cache survived reset" unless result
    end
    puts JSON.generate({ status: "PASS", browser: version, reset_cycles: 2, fresh_session: true, fresh_profile: true,
                         http_only_auth_cookie_cleared: true, js_cookie_cleared: true, local_storage_cleared: true,
                         session_storage_cleared: true, indexeddb_cleared: true, cache_storage_cleared: true })
  end
ensure
  # The proof process owns the session; do not silently rescue quit errors.
  if (active = session.driver.instance_variable_get(:@browser))
    active.quit
    session.driver.instance_variable_set(:@browser, nil)
  end
end
