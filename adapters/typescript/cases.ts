import { parameterOrder, type Mapping } from "./mapping.ts";
import { execFile } from "node:child_process";
import { promisify } from "node:util";

export type Kind = "bool" | "int";
export type Args<K extends readonly Kind[]> = {
  -readonly [I in keyof K]: K[I] extends "bool" ? boolean : number
};
interface Suite {
  version: number;
  action: string;
  inputs: { name: string; kind: Kind }[];
  cases: { args: string[]; expected: string }[];
}

function integer(raw: string): number {
  if (typeof raw !== "string" || !/^-?\d+$/.test(raw) || !Number.isSafeInteger(Number(raw))) {
    throw RangeError("安全な整数ではありません " + raw);
  }
  return Number(raw);
}

/** Load the verified input/output pairs for a single DSL operation. */
export async function loadCases<const K extends readonly Kind[]>(
  binary: string, spec: string, action: string, kinds: K, hints: string[] = [],
): Promise<{ args: Args<K>; expected: number }[]> {
  return readCases(binary, spec, action, kinds, hints);
}

export async function readCases<const K extends readonly Kind[]>(
  binary: string, spec: string, action: string, kinds: K, hints: string[],
  names?: { mapping: Mapping; parameters: string[] },
): Promise<{ args: Args<K>; expected: number }[]> {
  const { stdout } = await promisify(execFile)(binary,
    ["cases", spec, action, ...hints], { maxBuffer: 16 * 1024 * 1024 });
  const suite: Suite = JSON.parse(stdout);
  if (suite.version !== 1 || suite.action !== action || !Array.isArray(suite.cases) ||
      !suite.cases.length || suite.inputs.length !== kinds.length) {
    throw Error("ケース形式、件数または引数の数が不正です");
  }
  const order = names
    ? parameterOrder(names.mapping, names.parameters, suite.inputs.map(x => x.name))
    : suite.inputs.map((_, i) => i);
  if (order.some((idx, i) => suite.inputs[idx].kind !== kinds[i])) {
    throw Error("ケース形式、件数または引数型が不正です");
  }
  return suite.cases.map(({ args, expected }) => {
    if (args.length !== kinds.length) throw Error("引数の数が不正です");
    const values = order.map((idx, i) => {
      const n = integer(args[idx]);
      if (kinds[i] === "int") return n;
      if (n !== 0 && n !== 1) throw Error("真偽値が不正です");
      return n === 1;
    }) as Args<K>;
    return { args: values, expected: integer(expected) };
  });
}
