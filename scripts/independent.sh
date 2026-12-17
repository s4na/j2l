#!/usr/bin/env bash
# Print one assignment. Input is only the business requirement, never source or tests.
set -euo pipefail
case "${1:-}" in
  spec)
    echo '業務要件から日本語の .jpl 仕様を書いてください。入力、操作と保証を区別し、拒否する入力を前提で除外しないでください。保証は操作をそのまま繰り返さず、正常時と拒否時に分けてください。'
    echo '使える文法は「仕様「題名」」「入力」「操作」「保証」です。入力は「項目 は 真偽値」「項目 は 整数」「項目 は 0以上の整数」、操作は「結果 = もし 条件 なら 整数式 それ以外 整数式」、保証は「条件ならば、結果 = 式」の形式です。'
    ;;
  cases)
    echo '業務要件を破る実装を見分けるための入力と、正しい結果を考えてください。真偽値だけなら全組合せ、整数なら境界の前後と異常系を含めてください。仕様や実装を生成せず、関数名をキーに、引数名と期待値 want を含むオブジェクトの配列を JSON で返してください。'
    ;;
  implementation)
    echo '業務要件から指定された関数を実装してください。実装だけを返してください。'
    ;;
  *) echo '使い方  bash scripts/independent.sh spec|cases|implementation < 要件ファイル' >&2; exit 2 ;;
esac
printf '\n他の担当者の出力や既存ファイルを参照せず、以下の業務要件だけを使ってください。曖昧な条件は推測せず質問してください。\n\n'
cat
