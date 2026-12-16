require "rails"
require "action_controller/railtie"
require "active_record/railtie"

class TicketApp < Rails::Application
  config.load_defaults 8.1
  config.api_only = true
  config.eager_load = false
  config.logger = Logger.new($stderr)
  config.log_level = :warn
  config.active_record.dump_schema_after_migration = false
end
