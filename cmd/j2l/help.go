package main

const generalHelp = `j2l は日本語で書いた仕様を Lean で検証します。
使い方  j2l コマンド [引数...]

最初に試す
  リポジトリの直下で make build を実行し、lean にパスを通します。
  bin/j2l check examples/チケット購入.j2l     仕様の各条件と検証結果を読む
  bin/j2l explore examples/systems/販売.j2l   操作列とその結果を JSON で見る
  bin/j2l explore --help                      JSON の読み方と反例の調べ方を確認する

仕様を書く
  discover [--ask|--json] FILE     業務要件から検査候補を探す（--ask で対話）
  discover --ask --save NEW FILE   回答を新しい JSON ファイルに保存する
  check FILE                       仕様またはシステムを検証する
  mutate FILE                      単独の仕様の操作を変えて保証が見逃す誤りを探す
  html FILE                        単独の仕様の検証結果を HTML で出力する
  lint FILE...                     仕様の記述を検査する
  fmt FILE                         整形結果を標準出力に書く
  fmt [-w|-check] FILE...          -w で上書き、-check で整形の要否を確認する
  cases FILE ACTION [INT...]       操作のテストケースを生成する

システムの動きを調べる
  explore MODEL                    到達できる状態と遷移を調べる
  coverage PLAN [--json]           要件と実装、モデル、保証の対応を集計する
  coverage --ruby PLAN [--json]    Ruby の構文とモデルの対応漏れや変更を調べる
  assess MODEL [TRACE.json]        モデルの変更を各条件が検出できるか調べる
  induct MODEL                     帰納法で検証する
  replay MODEL TRACE.json          操作の記録を再生する
  refine MODEL MACHINE.json        実装側の状態遷移と照合する
  refine-http CONTRACT.json TRACE.json  HTTP の仕様と記録を照合する
  quint MODEL                      Quint のモデルを出力する
  verify MODEL [tlc|apalache|veil|all]  外部の検証ツールも使う

実装や記録を検査する
  story FILE TRACE.json            中断した手続きの確定と結果表示を経路ごとに照合する（- で標準入力）
  libraries [FILE...]              ライブラリを一覧する
  profiles [std:NAME]              標準の検査計画を調べる
  inventory [--ruby-sites] PATH... 検査対象を列挙する
  expand PLAN                      検査計画を展開する
  audit (PLAN|FILE.j2llib|std:NAME) [--events FILE | --terraform FILE]
        [--require OP] [--source PATH] [--json]
  例  bin/j2l audit std:rails --events examples/profiles/rails.json

詳しい入力例は https://github.com/s4na/j2l#試し方 を参照してください。`

const exploreHelp = `使い方  j2l explore MODEL.j2l

「システム」で始まるモデルを指定します。単独の仕様には j2l check を使います。
リポジトリの直下で次のコマンドを実行すると、販売モデルの経路を確認できます。

  bin/j2l explore examples/systems/販売.j2l

成功すると標準出力に JSON 配列を返します。次は配列の先頭の要素です。
  {"state":["2","1"],"steps":["購入"]}
  steps は初期状態からの操作列です。各到達状態への最短経路の一つに
  次の遷移を一つ加えます。すべての履歴を列挙するわけではありません。
  state は操作後の値を初期宣言順に並べた文字列の配列です。
  この例では購入後の在庫が2枚、販売済みが1枚です。

終了コードと標準エラーの読み方
  0  検証に成功しました。標準出力を JSON として読み取れます。
  1  標準エラーを確認してください。「反例あり」なら、示された条件と
     操作を初期状態から順にたどります。初期状態の違反やループもあります。
     「探索未完了」「到達不能」「未証明」は反例と区別してください。
  2  ファイルの場所、構文、Lean の実行環境を確認してください。

スクリプトから使う場合は標準出力と標準エラーを分けて保存し、
終了コードが 0 のときだけ経路を読み取ってください。
  bin/j2l explore examples/systems/販売.j2l >paths.json 2>diagnostics.txt
  echo $?`
