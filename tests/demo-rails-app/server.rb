require_relative "config/environment"
require "puma"

server = Puma::Server.new(Rails.application, nil, min_threads: 0, max_threads: 5)
server.add_tcp_listener("127.0.0.1", 0)
thread = server.run
puts "http://127.0.0.1:#{server.connected_ports.first}"
$stdout.flush
thread.join
