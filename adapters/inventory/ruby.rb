require "json"
require "ripper"
require "digest/sha2" if ARGV.include?("structure")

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

# Ripper's structural nodes lack positions. Anchor them at the first token
# of the condition or target, falling back to the method for empty literals.
def first_location(tree)
  stack = [tree]
  until stack.empty?
    node = stack.pop
    next unless node.is_a?(Array)
    return node[2] if node[0].is_a?(Symbol) && node[0].to_s.start_with?("@")
    node.reverse_each { |item| stack << item }
  end
end

def sites_in(body, name, location)
  sites = []
  stack = [body]
  until stack.empty?
    node = stack.pop
    next unless node.is_a?(Array)
    kind = node[0]
    next if [:def, :defs, :class, :module, :sclass].include?(kind)
    target = node[1]
    category = case kind
               when :if, :unless, :if_mod, :unless_mod, :ifop, :elsif, :when, :while, :until, :while_mod, :until_mod
                 "branch"
               when :assign, :opassign, :massign
                 "assignment"
               when :call, :command_call
                 target = node[3]
                 "call"
               when :vcall, :fcall, :command, :super, :zsuper, :yield, :yield0, :aref
                 "call"
               end
    if category
      line, column = first_location(target) || location
      sites << {method: name, kind: category, syntax: kind, line: line, column: column + 1}
    end
    node.reverse_each { |item| stack << item if item.is_a?(Array) }
  end
  sites
end

# Hash the complete definition, including arguments and guards. The parser
# tree is private to this scan. Strip token coordinates only after extracting
# all locations, so moving a method does not change its fingerprint.
def method_digest(definition)
  stack = [definition]
  until stack.empty?
    node = stack.pop
    next unless node.is_a?(Array)
    if node[0].is_a?(Symbol) && node[0].to_s.start_with?("@")
      node.pop if node.length == 3
    else
      node.each { |part| stack << part if part.is_a?(Array) }
    end
  end
  Digest::SHA256.hexdigest(JSON.generate(definition, max_nesting: false))
end

def methods_in(tree, details)
  definitions = Hash.new { |h, key| h[key] = [] }
  bodies = {}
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
      bodies[location] = node if details
    when :defs
      target = receiver_name(node[1], scope, singleton)
      if target
        _, method, location = node[3]
        definitions["#{target}.#{method}"] << location
        bodies[location] = node if details
      else
        unknown = true
      end
    else
      node.each { |part| stack << [part, scope, singleton] if part.is_a?(Array) }
    end
  end

  # Conditional definitions may declare the same method more than once.
  # Preserve ordinary operation keys and distinguish only ambiguous ones.
  sites = []
  names = definitions.flat_map do |name, locations|
    locations.map do |location|
      line, column = location
      key = locations.one? ? name : "#{name}@#{line}:#{column + 1}"
      if details
        definition = bodies.fetch(location)
        group = [{method: key, kind: "method", syntax: "def", line: line, column: column + 1}]
        group.concat(sites_in(definition.last(2), key, location))
        if ARGV.include?("structure")
          digest = method_digest(definition)
          group.each { |site| site[:methodSHA256] = digest }
        end
        sites.concat(group)
      end
      key
    end
  end
  names << "?" if unknown
  {names: names, sites: sites}
end

def inventory(file)
  parser = Ripper::SexpBuilderPP.new(File.read(file), file)
  tree = parser.parse
  return {error: "Ruby の構文を確認してください"} if parser.error? || !tree
  methods_in(tree, !ARGV.empty?)
rescue SystemCallError, ArgumentError, EncodingError, SystemStackError => e
  {error: e.class.name}
end

puts JSON.generate(JSON.parse(STDIN.read).map { |file| inventory(file) })
