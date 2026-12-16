require "json"
require "ripper"

# Read method declarations without loading application files.
def methods_in(node, scope, output)
  return unless node.is_a?(Array)
  case node.first
  when :class, :module
    name = node[1]
    parts = []
    while name[0] == :const_path_ref
      parts.unshift(name[2][1])
      name = name[1]
    end
    parts.unshift(name[1][1])
    methods_in(node.last, scope + parts, output)
  when :def
    output << (scope + [node[1][1]]).join("#")
  when :defs
    output << scope.join("::") + "." + node[3][1]
  else
    node.each { |child| methods_in(child, scope, output) }
  end
end
names = []
tree = Ripper.sexp(File.read(ARGV.fetch(0))) or abort "構文エラー"
methods_in(tree, [], names)
puts JSON.generate(names)
