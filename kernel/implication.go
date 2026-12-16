package kernel

import (
	"go/scanner"
	"go/token"
	"strings"
)

// Each parenthesized expression or function argument can contain one
// implication. Wrap the whole argument so that && and || bind more tightly.
func expandImplications(src, loc string) string {
	if !strings.Contains(src, "ならば、") {
		return src
	}
	// Go reads Aならば as a single identifier. Locate the punctuation outside
	// strings and comments, then split off the suffix. ParseExpr validates the
	// resulting expression and we keep the original text for diagnostics.
	file := token.NewFileSet().AddFile("", -1, len(src))
	var scan scanner.Scanner
	scan.Init(file, []byte(src), func(token.Position, string) {}, scanner.ScanComments)

	// Reserve a slot for the opening negation at the start of each argument.
	parts := []string{""}
	stack := []int{0}
	start := 0
	for {
		pos, tok, lit := scan.Scan()
		i := file.Offset(pos)
		if tok == token.COMMENT && strings.HasPrefix(lit, "//") {
			tok = token.EOF // Close the expression before a trailing comment.
		}
		depth := len(stack) - 1
		slot := stack[depth]
		switch tok {
		case token.ILLEGAL:
			if lit != "、" || !strings.HasSuffix(src[:i], "ならば") {
				continue
			}
			if parts[slot] != "" {
				fail("%s 「ならば、」を重ねる場合は括弧で条件を区切ってください", loc)
			}
			if strings.TrimSpace(src[start:i-len("ならば")]) == "" {
				fail("%s 「ならば、」の前に条件が必要です", loc)
			}
			// A ⇒ B is !A || B. Both operands must be Boolean, even when a
			// library defines its own function named ならば for other types.
			parts[slot] = "(!("
			parts = append(parts, src[start:i-len("ならば")], ") || (")
			start = i + len("、")
		case token.LPAREN:
			parts = append(parts, src[start:i+1], "")
			stack = append(stack, len(parts)-1)
			start = i + 1
		case token.COMMA, token.RPAREN, token.EOF:
			if parts[slot] != "" {
				if strings.TrimSpace(src[start:i]) == "" {
					fail("%s 「ならば、」の後に条件が必要です", loc)
				}
				parts = append(parts, src[start:i], "))")
				start = i
			}
			switch tok {
			case token.EOF:
				return strings.Join(append(parts, src[start:]), "")
			case token.RPAREN:
				if depth == 0 {
					fail("%s 閉じ括弧が多すぎます", loc)
				}
				stack = stack[:depth]
			case token.COMMA:
				parts = append(parts, src[start:i+1], "")
				stack[depth] = len(parts) - 1
				start = i + 1
			}
		}
	}
}
