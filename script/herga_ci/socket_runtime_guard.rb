# CI-only analogue of the accepted WP1C5 socket restriction. A newly created
# network namespace allows only loopback for browser tests. PostgreSQL uses a
# private Unix socket, never TCP. No application guard outside the disposable
# CI workspace is changed.
require "json"
require "open3"
module Wp1cSocketRuntimeGuard
  def self.verify!
    abort "CI runner identity required" unless ENV["GITHUB_ACTIONS"] == "true" && ENV["RUNNER_ENVIRONMENT"] == "github-hosted" && ENV["CI"] == "true" && Process.uid != 0
    abort "Test mode required" unless ENV["RAILS_ENV"] == "test" && ENV["RACK_ENV"] == "test"
    current = File.readlink("/proc/self/ns/net")
    parent = ENV.fetch("HERGA_CI_PARENT_NS")
    abort "New network namespace required" unless current.match?(/\Anet:\[\d+\]\z/) && parent.match?(/\Anet:\[\d+\]\z/) && current != parent
    links, status = Open3.capture2("/usr/sbin/ip", "-j", "link", "show")
    abort "Unexpected network interface" unless status.success? && JSON.parse(links).map { |x| x.fetch("ifname") } == [ "lo" ]
    addresses, status = Open3.capture2("/usr/sbin/ip", "-j", "addr", "show")
    abort "Unexpected address" unless status.success? && JSON.parse(addresses).all? { |x| x.fetch("ifname") == "lo" && x.fetch("addr_info", []).all? { |a| a.fetch("local") == "127.0.0.1" || a.fetch("local") == "::1" } }
    abort "Foreign DB environment present" if ENV.keys.any? { |k| k.end_with?("DATABASE_URL") || k.start_with?("HERGA_DB_", "PG") }
    true
  end
end
