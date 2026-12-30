require "uri"

module HergaDatabaseSecurity
  HOST = "10.1.10.7".freeze
  PORT = 5432

  DATABASES = {
    "development" => {
      "primary" => "herga_portal_development",
      "queue" => "herga_portal_development_queue"
    }.freeze,
    "test" => {
      "primary" => "herga_portal_isolated_test",
      "queue" => "herga_portal_isolated_queue_test"
    }.freeze
  }.freeze

  ROLES = {
    "runtime" => "herga_portal_runtime",
    "migrator" => "herga_portal_migrator",
    "test" => "herga_portal_test_runner"
  }.freeze

  def self.kind(environment)
    return "test" if environment == "test"

    unless environment == "development"
      raise "Unsupported protected database environment"
    end

    return "runtime" unless Rails.env.development?

    mode = ENV.fetch("HERGA_DATABASE_MODE", "runtime")

    unless %w[runtime migrator].include?(mode)
      raise "Invalid HERGA_DATABASE_MODE"
    end

    mode
  end

  def self.username(environment)
    ROLES.fetch(kind(environment))
  end

  def self.password(environment)
    return "inactive-environment" unless
      Rails.env.to_s == environment

    directory = File.join(
      Dir.home, ".config", "herga_portal", "database"
    )

    directory_stat = File.lstat(directory)

    unless directory_stat.directory? &&
           directory_stat.uid == Process.uid &&
           (directory_stat.mode & 0o777) == 0o700
      raise "Unsafe database credential directory"
    end

    path = File.join(directory, "#{kind(environment)}.password")
    file_stat = File.lstat(path)

    unless file_stat.file? &&
           file_stat.uid == Process.uid &&
           (file_stat.mode & 0o777) == 0o600
      raise "Unsafe database credential file"
    end

    secret = File.read(path).strip

    unless secret.match?(/\A[0-9a-f]{96}\z/)
      raise "Invalid database credential format"
    end

    secret
  end

  def self.url(environment, connection)
    database = DATABASES.fetch(environment).fetch(connection)

    user = URI.encode_www_form_component(
      username(environment)
    )

    secret = URI.encode_www_form_component(
      password(environment)
    )

    "postgresql://#{user}:#{secret}@#{HOST}:#{PORT}/#{database}"
  end

  def self.verify_configuration!(environment)
    expected = DATABASES.fetch(environment)

    configurations =
      ActiveRecord::Base.configurations.configs_for(
        env_name: environment,
        include_hidden: true
      )

    unless configurations.map(&:name).sort == expected.keys.sort
      raise "Unexpected protected database configuration population"
    end

    configurations.each do |configuration|
      settings = configuration.configuration_hash

      unless configuration.adapter == "postgresql" &&
             configuration.database == expected.fetch(configuration.name) &&
             settings[:host] == HOST &&
             settings[:port].to_i == PORT &&
             settings[:username] == username(environment) &&
             settings[:password] == password(environment)
        raise "Unsafe protected database configuration: #{configuration.name}"
      end
    end

    true
  end
end
