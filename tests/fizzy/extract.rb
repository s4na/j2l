# frozen_string_literal: true

require "digest"
require "json"
require "ripper"

# Read syntax only. Card associations are fresh, the card is published and
# each track_event appends one record. Persistence succeeds on commit. A
# rollback discards all writes. Routing, callbacks, caching and concurrent
# changes are outside this projection of a single card.
class CardExtractor
  class Unsupported < StandardError; end

  MODEL = "app/models/card/closeable.rb"
  POSTPONABLE = "app/models/card/postponable.rb"
  CONTROLLER = "app/controllers/cards/closures_controller.rb"
  VIEW = "app/views/cards/_card.json.jbuilder"

  # Fingerprint the surrounding syntax *after* removing only the nodes
  # interpreted below. Changed parameters, added instructions in controller
  # actions and alternate writes to the JSON field require a fresh review.
  SURROUNDINGS = {
    MODEL => "5cc574f8e49f3177ea37207bf0bad8251f046e18922e63a5ea4d38f803495aca",
    POSTPONABLE => "4671bc208e9e2306317852bcd44cb6dee26f68d0c7789da9130fde0c5ca86a0a",
    CONTROLLER => "4e1e4598261b8f1012291daa98b1eaf34808ac3068a60653fa18fed880b47ff8",
    VIEW => "c95dc986cf8e0ff873aebc8be5839febd7a6d904f5d38f6dc81270643773f89b"
  }.freeze

  STATES = {
    "postponed" => {"closure" => false, "not_now" => true},
    "open" => {"closure" => false, "not_now" => false},
    "closed" => {"closure" => true, "not_now" => false}
  }.freeze
  OPERATIONS = {"create" => "完了する", "destroy" => "再開する"}.freeze
  EVENTS = {"closed" => "完了履歴", "reopened" => "再開履歴"}.freeze
  COUNTERS = [*EVENTS.values, "履歴合計"].freeze

  def extract
    methods = model_methods(MODEL, %w[closed? open? close reopen])
    methods.merge!(model_methods(POSTPONABLE, %w[postponed?]))
    dispatch = controller_calls
    display = projection
    actions = methods.slice("close", "reopen").transform_values { |body| transaction(body) }
    states = {}
    transitions = []
    STATES.each do |name, storage|
      facts = storage.merge("published?" => true)
      %w[closed? open? postponed?].each do |predicate|
        facts[predicate] = evaluate(only(methods.fetch(predicate), predicate), facts)
      end
      states[name] = {"完了" => storage["closure"] ? 1 : 0, "完了表示" => facts.fetch(display) ? 1 : 0}
      OPERATIONS.each do |endpoint, operation|
        guard, condition, effects = actions.fetch(dispatch.fetch(endpoint))
        enabled = evaluate(condition, facts) == (guard == :if)
        transitions << transition(name, operation, enabled ? effects : [])
        transitions << transition(name, "#{operation}（取消）", [])
      end
    end
    {initial: "postponed", states: states, counters: COUNTERS, transitions: transitions}
  end

  private

  def normalize(node)
    return node unless node.is_a?(Array)
    return node[1] if node.first.is_a?(Symbol) && node.first.to_s.start_with?("@")
    node.map { |child| normalize(child) }
  end

  def parse(path)
    tree = normalize(Ripper.sexp(File.read(path), path))
    raise Unsupported, "invalid Ruby in #{path}" unless tree
    result = yield tree
    fingerprint = Digest::SHA256.hexdigest(JSON.generate(tree))
    unless fingerprint == SURROUNDINGS.fetch(path)
      raise Unsupported, "unexpected surrounding syntax in #{path} (#{fingerprint})"
    end
    result
  end

  def only(nodes, context)
    raise Unsupported, "expected exactly one #{context}" unless nodes.size == 1
    nodes.first
  end

  def method_body(tree, name)
    case tree
    in [:program, [[:class | :module, *, [:bodystmt, members, nil, nil, nil]]]]
      definitions = members.select { |member| member[0] == :def && member[1] == name }
      body = only(definitions, name).last
      return body[1] if body in [:bodystmt, Array, nil, nil, nil]
    end
    raise Unsupported, "unexpected body for #{name}"
  end

  def model_methods(path, names)
    parse(path) do |tree|
      names.to_h do |name|
        body = method_body(tree, name)
        [name, body.shift(body.size)]
      end
    end
  end

  def controller_calls
    parse(CONTROLLER) do |tree|
      OPERATIONS.keys.to_h do |name|
        calls = method_body(tree, name).select do |statement|
          statement in [:call, [:var_ref, "@card"], ".", "close" | "reopen"]
        end
        call = only(calls, "card dispatch in #{name}")
        [name, call.pop]
      end
    end
  end

  def projection
    parse(VIEW) do |tree|
      tree => [:program, [[:method_add_block, _, [:do_block, nil, [:bodystmt, statements, nil, nil, nil]]]]]
      fields = statements.select { |s| s in [:command_call, [:vcall, "json"], ".", "closed", _] }
      args = only(fields, "closed field").pop
      args => [:args_add_block, [[:call, [:vcall, "card"], ".", "closed?" | "postponed?" => predicate]], false]
      predicate
    end
  end

  # Evaluate both operands, even when a value is already determined. An
  # unsupported call hidden in a short-circuit branch must fail extraction.
  def evaluate(expression, facts)
    case expression
    in [:call, [:vcall, "closure" | "not_now" => association], ".", "present?"]
      facts.fetch(association)
    in [:method_add_arg, [:fcall, name], []]
      facts.fetch(name) { raise Unsupported, "unknown predicate #{name}" }
    in [:unary, :!, argument]
      !evaluate(argument, facts)
    in [:binary, left, :"&&" | :"||" => operator, right]
      a = evaluate(left, facts)
      b = evaluate(right, facts)
      operator == :"&&" ? a && b : a || b
    else
      raise Unsupported, "unsupported card predicate"
    end
  end

  def transaction(body)
    body => [[:if | :unless => guard, condition, [block], nil]]
    block => [:method_add_block, [:method_add_arg, [:fcall, "transaction"], []],
      [:do_block, nil, [:bodystmt, statements, nil, nil, nil]]]
    [guard, condition, statements.map { |statement| effect(statement) }]
  end

  def effect(statement)
    case statement
    in [:call, [:vcall, "closure" | "not_now" => association], "&.", "destroy"]
      [:remove, association]
    in [:command, "create_closure!", [:args_add_block,
        [[:bare_assoc_hash, [[:assoc_new, "user:", [:var_ref, "user"]]]]], false]]
      [:create, "closure"]
    in [:command, "track_event", [:args_add_block, [[:symbol_literal, [:symbol, name]],
        [:bare_assoc_hash, [[:assoc_new, "creator:", [:var_ref, "user"]]]]], false]]
      [:event, EVENTS.fetch(name) { raise Unsupported, "unknown event #{name}" }]
    else
      raise Unsupported, "unsupported transaction statement"
    end
  end

  def transition(from, operation, effects)
    storage = STATES.fetch(from).dup
    delta = COUNTERS.to_h { |counter| [counter, 0] }
    effects.each do |kind, target|
      case kind
      when :remove then storage[target] = false
      when :create then storage[target] = true
      when :event
        delta[target] += 1
        delta["履歴合計"] += 1
      end
    end
    to = STATES.key(storage) || raise(Unsupported, "card cannot be both postponed and closed")
    {from: from, operation: operation, to: to, delta: delta}
  end
end

begin
  puts JSON.generate(CardExtractor.new.extract)
rescue CardExtractor::Unsupported, SystemCallError, EncodingError, ArgumentError => e
  warn "Unsupported Fizzy source: #{e.message}"
  exit 2
rescue NoMatchingPatternError
  warn "Unsupported Fizzy syntax"
  exit 2
end
