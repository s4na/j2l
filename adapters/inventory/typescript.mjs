import ts from "../typescript/node_modules/typescript/lib/typescript.js";
import { readFileSync } from "node:fs";
const file = process.argv[2];
const source = ts.createSourceFile(file, readFileSync(file, "utf8"), ts.ScriptTarget.Latest, true);
if (source.parseDiagnostics.length) throw Error("構文エラー");
const names = [];
for (const s of source.statements) {
  if (!s.modifiers?.some(m => m.kind === ts.SyntaxKind.ExportKeyword)) continue;
  if (ts.isFunctionDeclaration(s) && s.body) names.push(s.name?.text ?? "default");
  if (ts.isVariableStatement(s)) {
    for (const d of s.declarationList.declarations) {
      if (d.initializer && (ts.isArrowFunction(d.initializer) || ts.isFunctionExpression(d.initializer)))
        names.push(d.name.getText(source));
    }
  }
  if (ts.isClassDeclaration(s)) {
    for (const m of s.members) {
      if (ts.isMethodDeclaration(m) && m.body)
        names.push((s.name?.text ?? "default") + "." + m.name.getText(source));
    }
  }
}
console.log(JSON.stringify(names));
