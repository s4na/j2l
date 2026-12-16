import ts from "typescript";
import type { Mapping } from "./mapping.ts";
export type { Mapping };
import { loadCases, readCases, type Args, type Kind } from "./cases.ts";
export { loadCases };

const comparisons = new Set([
  "==", "===", "!=", "!==", "<", "<=", ">", ">=",
]);

// Parse the actual callable, including transpiler changes. Never eval source strings.
function inspect(fn: Function) {
  const source = Function.prototype.toString.call(fn);
  if (source.includes("[native code]")) throw Error("関数のソースがありません");
  const file = ts.createSourceFile("target.js", "const target = " + source,
    ts.ScriptTarget.Latest, true, ts.ScriptKind.JS);
  const first = file.statements[0];
  const expr = first && ts.isVariableStatement(first) &&
    first.declarationList.declarations[0].initializer;
  if (!expr || !(ts.isArrowFunction(expr) || ts.isFunctionExpression(expr))) {
    throw Error("関数またはアロー関数を指定してください");
  }
  const hints = new Set<string>();
  function visit(node: ts.Node) {
    if (ts.isBinaryExpression(node) && comparisons.has(node.operatorToken.getText(file))) {
      for (const side of [node.left, node.right]) {
        const negative = ts.isPrefixUnaryExpression(side) && side.operator === ts.SyntaxKind.MinusToken;
        const literal = negative ? side.operand : side;
        if (ts.isNumericLiteral(literal) && Number.isSafeInteger(Number(literal.text))) {
          hints.add(String((negative ? -1 : 1) * Number(literal.text)));
        }
      }
    }
    ts.forEachChild(node, visit);
  }
  visit(expr.body);
  return { hints: [...hints], expr };
}

/** Run a trusted callable against the verified specification, in input order. */
export async function check<const K extends readonly Kind[]>(
  binary: string, spec: string, action: string, kinds: K,
  fn: (...args: Args<K>) => number | Promise<number>,
): Promise<number> {
  return compare<K>(action, await loadCases(binary, spec, action, kinds, inspect(fn).hints), fn);
}

/** Kinds follow the implementation signature, regardless of DSL order. */
export async function checkMapped<const K extends readonly Kind[]>(
  binary: string, spec: string, mapping: Mapping, kinds: K,
  fn: (...args: Args<K>) => number | Promise<number>,
): Promise<number> {
  const { hints, expr } = inspect(fn);
  const name = expr.name?.text ?? fn.name;
  if (!mapping.action.trim() || !name || mapping.function !== name) {
    throw Error("操作 " + mapping.action + " の対応先 " + mapping.function + " と関数 " + name + " が一致しません");
  }
  const parameters = expr.parameters.map(p => {
    if (!ts.isIdentifier(p.name) || p.dotDotDotToken) throw Error("名前付きの引数を指定してください");
    return p.name.text;
  });
  const rows = await readCases(binary, spec, mapping.action, kinds, hints, { mapping, parameters });
  return compare<K>(mapping.action, rows, fn);
}

async function compare<K extends readonly Kind[]>(
  action: string, rows: { args: Args<K>; expected: number }[],
  fn: (...args: Args<K>) => number | Promise<number>,
): Promise<number> {
  for (const { args: values, expected: want } of rows) {
    const got = await fn(...values);
    if (!Number.isSafeInteger(got) || got !== want) {
      throw Error(action + " " + JSON.stringify(values) + ": 期待値 " + want + "、実測値 " + got);
    }
  }
  return rows.length;
}
