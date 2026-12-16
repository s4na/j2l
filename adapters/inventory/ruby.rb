require "json"
require "ripper"

# Ripper wraps the receiver in an expression for def (self).foo and
# a statement list for class << (self). Only unwrap a single expression.
def unparenthesize(node)
  while node[0] == :paren
    node = node[1]
    node = node.first if node.size == 1 && node.first.is_a?(Array)
  end
  node
end

# Resolve lexical constant names only. No constant lookup, Rails boot, or
# evaluation of application code is needed to enumerate def declarations.
def constant_name(node, scope, receiver: false)
  node = unparenthesize(node)
  case node[0]
  when :var_ref, :const_ref
    return unless node[1][0] == :@const
    name = node[1][1]
    return [scope, name].compact.join("::") unless receiver && scope

    # A receiver references a constant; it does not declare a new one.
    # In A::B, B.foo and (A::B).foo share the same receiver. An unrelated
    # constant could be local or inherited, so leave that case unresolved.
    parts = scope.split("::")
    index = parts.rindex(name)
    parts.take(index + 1).join("::") if index
  when :top_const_ref
    node[1][1]
  when :const_path_ref
    outer = constant_name(node[1], scope, receiver: receiver)
    "#{outer}::#{node[2][1]}" if outer
  end
end

def receiver_name(node, scope, singleton)
  node = unparenthesize(node)
  if node[0] == :var_ref && node[1][0] == :@kw && node[1][1] == "self"
    return scope || "self" unless singleton
  else
    constant_name(node, scope, receiver: true)
  end
end

def methods_in(tree)
  definitions = Hash.new { |h, key| h[key] = [] }
  unknown = false
  stack = [[tree, nil, false]]
  until stack.empty?
    node, scope, singleton = stack.pop
    case node[0]
    when :class, :module, :sclass
      eigen = node[0] == :sclass
      target = eigen ? receiver_name(node[1], scope, singleton) : constant_name(node[1], scope)
      if target
        stack << [node.last, target, eigen]
      else
        unknown = true
      end
    when :def
      _, method, location = node[1]
      name = scope ? "#{scope}#{singleton ? '.' : '#'}#{method}" : method
      definitions[name] << location
    when :defs
      target = receiver_name(node[1], scope, singleton)
      if target
        _, method, location = node[3]
        definitions["#{target}.#{method}"] << location
      else
        unknown = true
      end
    else
      node.each { |part| stack << [part, scope, singleton] if part.is_a?(Array) }
    end
  end

  # Conditional definitions may declare the same method more than once.
  # Preserve ordinary operation keys and distinguish only ambiguous ones.
  names = definitions.flat_map do |name, locations|
    next [name] if locations.one?
    locations.map { |line, column| "#{name}@#{line}:#{column + 1}" }
  end
  names << "?" if unknown
  names
end

def inventory(file)
  parser = Ripper::SexpBuilderPP.new(File.read(file), file)
  tree = parser.parse
  return {error: "Ruby の構文を確認してください"} if parser.error? || !tree
  {names: methods_in(tree)}
rescue SystemCallError, ArgumentError, EncodingError, SystemStackError => e
  {error: e.class.name}
end

puts JSON.generate(JSON.parse(STDIN.read).map { |file| inventory(file) })
