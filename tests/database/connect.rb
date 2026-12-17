ENV.delete("DATABASE_URL")
ENV["RAILS_ENV"] = "test"
ENV["TICKET_DB"] = ":memory:"
require_relative "../demo-rails-app/config/environment"

adapter = { "mysql" => "mysql2", "postgres" => "postgresql" }.fetch(ENV.fetch("J2L_DB"))
ENV["PGHOSTADDR"] = "127.0.0.1" if adapter == "postgresql"
ActiveRecord::Base.establish_connection(
  adapter: adapter, host: "127.0.0.1", port: Integer(ENV.fetch("J2L_DB_PORT"), 10),
  database: "j2l_test", username: "j2l", password: ENV.fetch("J2L_DB_PASSWORD"),
  prepared_statements: true
)
