# frozen_string_literal: true

require "digest"
require "json"
require "ripper"

# Read syntax only. Each operation and subsequent JSON read starts with a
# fresh published card. Each track_event appends one record. Persistence
# succeeds on commit, and rollback discards all writes. Routing, callbacks,
# response caching and concurrent changes are outside this projection.
class CardExtractor
  class Unsupported < StandardError; end

  MODEL = "app/models/card/closeable.rb"
  POSTPONABLE = "app/models/card/postponable.rb"
  CONTROLLER = "app/controllers/cards/closures_controller.rb"
  TRIAGE = "app/models/card/triageable.rb"
  NOT_NOWS = "app/controllers/cards/not_nows_controller.rb"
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
  LIFECYCLE = SURROUNDINGS.merge(
    POSTPONABLE => "e975b0c995b71fa5c3b0184211a23f179633c7ab47d3b0ab945d0753ea091f82",
    TRIAGE => "756e1b18da521fe848d14e7cef4f35bfda3eed40a24ab9131cb839c3cf80646b",
    NOT_NOWS => "843f85ede30bbc3d14d5868302d62728a937a38c3dcb0931e7909fcb0d0a17f9",
    VIEW => "9a89ee8609d009a97009420a846c226e78f5363d390f1f4df7ef90db886b6502"
  ).freeze

  STATES = {
    "postponed" => {"closure" => false, "not_now" => true},
    "open" => {"closure" => false, "not_now" => false},
    "closed" => {"closure" => true, "not_now" => false}
  }.freeze
  OPERATIONS = {"create" => "完了する", "destroy" => "再開する"}.freeze
  EVENTS = {"closed" => "完了履歴", "reopened" => "再開履歴"}.freeze
  PREDICATES = %w[closed? open? postponed?].freeze

  def initialize(lifecycle: false)
    @lifecycle = lifecycle
    @events = lifecycle ? EVENTS.merge("postponed" => "保留履歴") : EVENTS
    @counters = [*@events.values, "履歴合計"]
  end

  # Both consumers start with the same checked syntax. The program retains
  # predicate references, control flow and calls for Lean to interpret.
  def program
    @methods = model_methods(MODEL, %w[closed? open? close reopen])
    @actions = @methods.slice("close", "reopen").transform_values { |body| [transaction(body)] }
    dispatch = controller_calls(CONTROLLER, OPERATIONS)
    if @lifecycle
      load_postpone
      dispatch.merge!(controller_calls(NOT_NOWS, "create" => "保留にする"))
    else
      @methods.merge!(model_methods(POSTPONABLE, %w[postponed?]))
    end
    @predicates = {}
    PREDICATES.each do |name|
      @predicates[name] = expression(only(@methods.fetch(name), name), @predicates.keys)
    end
    {mode: @lifecycle ? "lifecycle" : "history", predicates: @predicates,
      actions: @actions, dispatch: dispatch, display: projection}
  end

  def extract
    source = program
    dispatch = source.fetch(:dispatch)
    display = source.fetch(:display)
    states = {}
    transitions = []
    STATES.each do |name, storage|
      facts = predicates(storage)
      states[name] = {"完了" => storage["closure"] ? 1 : 0, "完了表示" => facts.fetch(display.fetch("完了表示")) ? 1 : 0}
      if @lifecycle
        states[name]["保留"] = storage["not_now"] ? 1 : 0
        states[name]["保留表示"] = facts.fetch(display.fetch("保留表示")) ? 1 : 0
      end
      dispatch.each do |operation, action|
        transitions << transition(name, operation, @actions.fetch(action))
        transitions << transition(name, "#{operation}（取消）", [])
      end
    end
    {initial: @lifecycle ? "open" : "postponed", states: states, counters: @counters, transitions: transitions}
  end

  private

  def predicates(storage)
    facts = storage.merge("published?" => true)
    @predicates.each do |name, condition|
      facts[name] = evaluate(condition, facts)
    end
    facts
  end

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
    unless fingerprint == (@lifecycle ? LIFECYCLE : SURROUNDINGS).fetch(path)
      raise Unsupported, "unexpected surrounding syntax in #{path} (#{fingerprint})"
    end
    result
  end

  def only(nodes, context)
    raise Unsupported, "expected exactly one #{context}" unless nodes.size == 1
    nodes.first
  end

  def definition(tree, name)
    case tree
    in [:program, [[:class | :module, *, [:bodystmt, members, nil, nil, nil]]]]
      definitions = members.select { |member| member[0] == :def && member[1] == name }
      return only(definitions, name)
    end
  end

  def method_body(tree, name)
    definition(tree, name).last => [:bodystmt, Array => statements, nil, nil, nil]
    statements
  end

  def model_methods(path, names)
    parse(path) do |tree|
      names.to_h do |name|
        body = method_body(tree, name)
        [name, body.shift(body.size)]
      end
    end
  end

  def controller_calls(path, operations)
    parse(path) do |tree|
      operations.to_h do |name, operation|
        calls = method_body(tree, name).select do |statement|
          statement in [:call, [:var_ref, "@card"], ".", "close" | "reopen" | "postpone"]
        end
        call = only(calls, "card dispatch in #{name}")
        target = call.pop
        raise Unsupported, "unknown card action" unless %w[close reopen].include?(target) ||
          (@lifecycle && target == "postpone")
        [operation, target]
      end
    end
  end

  def projection
    parse(VIEW) do |tree|
      tree => [:program, [[:method_add_block, _, [:do_block, nil, [:bodystmt, statements, nil, nil, nil]]]]]
      names = {"完了表示" => "closed"}
      names["保留表示"] = "postponed" if @lifecycle
      names.transform_values do |name|
        fields = statements.select { |s| s in [:command_call, [:vcall, "json"], ".", ^name, _] }
        args = only(fields, "#{name} field").pop
        args => [:args_add_block, [[:call, [:vcall, "card"], ".", "closed?" | "postponed?" => predicate]], false]
        predicate
      end
    end
  end

  # Validate both operands and reject unresolved references even in guards
  # that no concrete execution visits. Never fold or inline an expression.
  def expression(node, available = PREDICATES)
    case node
    in [:call, [:vcall, "closure" | "not_now"], ".", "present?"]
      # Association reads are primitive expressions.
    in [:method_add_arg, [:fcall, name], []]
      unless name == "published?" || available.include?(name)
        raise Unsupported, "unknown predicate #{name}"
      end
    in [:unary, :!, argument]
      expression(argument, available)
    in [:binary, left, :"&&" | :"||", right]
      expression(left, available)
      expression(right, available)
    else
      raise Unsupported, "unsupported card predicate"
    end
    node
  end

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
    [guard, expression(condition), statements([block]).map { |statement| effect(statement) }]
  end

  def statements(body)
    body => [block]
    block => [:method_add_block, [:method_add_arg, [:fcall, "transaction"], []],
      [:do_block, nil, [:bodystmt, statements, nil, nil, nil]]]
    statements
  end

  # Keep the nested call graph, arguments and transaction boundaries in
  # the fingerprint. Only the event name, event calls, predicate and one
  # explicit reload between triage and reopen can vary.
  def load_postpone
    parse(TRIAGE) do |tree|
      body = statements(method_body(tree, "send_back_to_triage"))
      @actions["send_back_to_triage"] = body.map { |s| nested_effect(s) }
    end
    parse(POSTPONABLE) do |tree|
      predicate = method_body(tree, "postponed?")
      @methods["postponed?"] = predicate.shift(predicate.size)
      params = definition(tree, "postpone")[2]
      params => [:paren, [:params, nil, nil, nil, nil,
        [_, ["event_name:", [:symbol_literal, [:symbol, String] => symbol]]], nil, nil]]
      event = @events.fetch(symbol.pop) { raise Unsupported, "unknown postpone event" }
      @actions["resume"] = statements(method_body(tree, "resume")).map { |s| nested_effect(s) }
      body = statements(method_body(tree, "postpone"))
      reload = body[1] == [:vcall, "reload"] && body[2] == [:vcall, "reopen"]
      body.delete_at(1) if reload
      @actions["postpone"] = body.map { |s| event_call?(s) ? [:event, event] : nested_effect(s) }
      @actions["postpone"].insert(1, [:reload]) if reload
      body.delete_if { |s| event_call?(s) }
    end
  end

  def event_call?(statement)
    statement in [:command, "track_event", [:args_add_block, [[:var_ref, "event_name"],
      [:bare_assoc_hash, [[:assoc_new, "creator:", [:var_ref, "user"]]]]], false]]
  end

  def nested_effect(statement)
    case statement
    in [:vcall, "reopen" | "resume" => name]
      [:call, name]
    in [:method_add_arg, [:fcall, "send_back_to_triage"], [:arg_paren,
        [:args_add_block, [[:bare_assoc_hash, [[:assoc_new, "skip_event:", [:var_ref, "true"]]]]], false]]]
      [:call, "send_back_to_triage"]
    in [:unless_mod, condition, [:method_add_arg, [:fcall, "create_not_now!"], [:arg_paren,
        [:args_add_block, [[:bare_assoc_hash, [[:assoc_new, "user:", [:var_ref, "user"]]]]], false]]]]
      [:unless, expression(condition), [[:create, "not_now"]]]
    in [:unless_mod, [:var_ref, "skip_event"], [:command, "track_event", _]]
      # The only accepted caller above explicitly skips this event.
      [:skip]
    in [:call, [:vcall, "activity_spike"], "&.", "destroy"] |
       [:command, "update!", [:args_add_block, [[:bare_assoc_hash, [[:assoc_new, "column:", [:var_ref, "nil"]]]]], false]]
      # Neither the activity spike nor the board column is observed.
      [:skip]
    else
      effect(statement)
    end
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
      [:event, @events.fetch(name) { raise Unsupported, "unknown event #{name}" }]
    else
      raise Unsupported, "unsupported transaction statement"
    end
  end

  def transition(from, operation, effects)
    storage = STATES.fetch(from).dup
    associations = storage.dup
    delta = @counters.to_h { |counter| [counter, 0] }
    apply(effects, storage, associations, delta)
    to = STATES.key(storage) || raise(Unsupported, "card cannot be both postponed and closed")
    {from: from, operation: operation, to: to, delta: delta}
  end

  # For these has_one calls, destroy removes the row but leaves the loaded
  # target present on this card instance. Nested calls test that same target
  # until reload or the next request. Only persisted rows determine the next state.
  def apply(effects, storage, associations, delta)
    effects.each do |instruction|
      case instruction
      in [:if | :unless => guard, condition, nested]
        if evaluate(condition, predicates(associations)) == (guard == :if)
          apply(nested, storage, associations, delta)
        end
      in [:call, method] then apply(@actions.fetch(method), storage, associations, delta)
      in [:skip] then next
      in [:reload] then associations.replace(storage)
      in [:remove, target] then storage[target] = false
      in [:create, target]
        storage[target] = true
        associations[target] = true
      in [:event, target]
        delta[target] += 1
        delta["履歴合計"] += 1
      end
    end
  end
end

begin
  unless ARGV.uniq == ARGV && (ARGV - %w[--lifecycle --program]).empty?
    raise CardExtractor::Unsupported, "usage: extract.rb [--lifecycle] [--program]"
  end
  extractor = CardExtractor.new(lifecycle: ARGV.include?("--lifecycle"))
  puts JSON.generate(ARGV.include?("--program") ? extractor.program : extractor.extract)
rescue CardExtractor::Unsupported, SystemCallError, EncodingError, ArgumentError, JSON::NestingError => e
  warn "Unsupported Fizzy source: #{e.message}"
  exit 2
rescue NoMatchingPatternError
  warn "Unsupported Fizzy syntax"
  exit 2
end
