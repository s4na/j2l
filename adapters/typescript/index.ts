import { execFile } from "node:child_process";
import { promisify } from "node:util";
import ts from "typescript";

type Kind = "bool" | "int";
type Args<K extends readonly Kind[]> = {
  -readonly [I in keyof K]: K[I] extends "bool" ? boolean : number
};
interface Suite {
  version: number;
  action: string;
  inputs: { kind: Kind }[];
  cases: { args: string[]; expected: string }[];
}

const comparisons = new Set([
  "==", "===", "!=", "!==", "<", "<=", ">", ">=",
]);

// Parse the actual callable, including transpiler changes. Never eval source strings.
function boundaries(fn: Function): string[] {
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
  return [...hints];
}

function integer(raw: string): number {
  if (typeof raw !== "string" || !/^-?\d+$/.test(raw) || !Number.isSafeInteger(Number(raw))) {
    throw RangeError("安全な整数ではありません " + raw);
  }
  return Number(raw);
}

/** Run a trusted callable against the verified specification, in input order. */
export async function check<const K extends readonly Kind[]>(
  binary: string, spec: string, action: string, kinds: K,
  fn: (...args: Args<K>) => number | Promise<number>,
): Promise<number> {
  const { stdout } = await promisify(execFile)(binary,
    ["cases", spec, action, ...boundaries(fn)], { maxBuffer: 16 * 1024 * 1024 });
  const suite: Suite = JSON.parse(stdout);
  if (suite.version !== 1 || suite.action !== action || !Array.isArray(suite.cases) ||
      !suite.cases.length || suite.inputs.length !== kinds.length ||
      suite.inputs.some((x, i) => x.kind !== kinds[i])) {
    throw Error("ケース形式、件数または引数型が不正です");
  }
  for (const { args, expected } of suite.cases) {
    if (args.length !== kinds.length) throw Error("引数の数が不正です");
    const values = args.map((raw, i) => {
      const n = integer(raw);
      if (kinds[i] === "int") return n;
      if (n !== 0 && n !== 1) throw Error("真偽値が不正です");
      return n === 1;
    }) as Args<K>;
    const want = integer(expected);
    const got = await fn(...values);
    if (!Number.isSafeInteger(got) || got !== want) {
      throw Error(action + " " + JSON.stringify(values) + ": 期待値 " + want + "、実測値 " + got);
    }
  }
  return suite.cases.length;
}
