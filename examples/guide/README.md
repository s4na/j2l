# 学習ガイドの例を手元で試す

[はじめての j2l](https://s4na.github.io/j2l/) では、仕様と実行結果を並べて読めます。ブラウザで例を選ぶと説明が切り替わります。手元で仕様を書き換えて確かめるときは、次の手順で試してください。

## 雨の日の約束を調べる

[リポジトリ](https://github.com/s4na/j2l) を取得し、[試し方](../../README.md#試し方)に従って Lean、Lake、Go、make を用意します。各記事のコマンドはリポジトリの直下から実行します。

```sh
make build
bin/j2l check examples/guide/umbrella.j2l
```

[雨の日の登校](umbrella.j2l) では、雨の日か日傘が必要な日に傘を持ちます。11行目に「証明済み」と表示されます。[逆向きの主張](../intro/雨と傘.j2l) も試してください。

```sh
bin/j2l check examples/intro/雨と傘.j2l
```

雨が降っていないのに傘をさす場合が「反例あり」と表示されます。コマンドの終了コードは、前の例が 0、こちらが 1 です。意図的に失敗する例も掲載しています。終了コードだけで判断せず、各コマンドの判定を読んでください。たとえば `story` では 0 が実行確認、1 が違反、指定した経路の記録が足りない例では 2 が未確認です。

## 置き配の判定を変える

[希望しか見ない仕様](delivery-bad.j2l) と [冷凍品も調べる仕様](cold.j2l) を比べます。変えたのは操作の条件です。保証は両方とも「冷凍品があるならば、置き配にする = 0」です。

```sh
bin/j2l check examples/guide/delivery-bad.j2l
bin/j2l check examples/guide/cold.j2l
bin/j2l html examples/guide/cold.j2l > bin/cold.html
lake env lean examples/guide/Delivery.lean
```

`bin/cold.html` を開くと、保証の検証用に生成された Lean の式を読めます。最後の [Delivery.lean](Delivery.lean) は同じ約束を説明するために別に書いたものです。生成された式を再検査する手順は [掲載用のスクリプト](../../scripts/guide-runs.mjs) にあります。`node` を含む例では Node.js 24 を使います。

## 注文の再開を調べる

[注文の仕様](orders.j2l) と [保存した4経路の記録](runs.json) を照合します。記事では読みやすいように JSON の出力を改行して表示します。

```sh
bin/j2l story examples/guide/orders.j2l examples/guide/runs.json
bin/j2l story examples/guide/orders.j2l examples/guide/swap.json
bin/j2l story examples/guide/orders.j2l examples/guide/duplicate.json
bin/j2l story examples/guide/orders.j2l examples/guide/missing.json
```

最後の3件は、注文番号の入れ替わり、重複、経路の記録漏れを再現するために作った入力です。ここまでのコマンドで注文アプリは起動されません。

### Go と Rails の注文画面を動かす

Node.js 24、npm、Google Chrome、CGO 用の C コンパイラーを用意します。Rails の例では Ruby 4.0 と Bundler も使います。リポジトリ直下で `make build` を済ませてから、次を実行します。

```sh
(cd examples/demo-rails-app && bundle install)
cd examples/demo-go-app
npm ci --ignore-scripts
npm run build
node --test --test-name-pattern=アイス購入の再開 e2e.test.ts
J2L_STORY_API=rails node --test --test-name-pattern=アイス購入の再開 e2e.test.ts
```

[テスト](../demo-go-app/e2e.test.ts) では、[バニラアイスの画面](shop.html) と既存の販売デモの注文処理を使います。注文の確定前に要求を止める場合と、確定後に応答だけを止める場合を分けます。画面に表示された番号と SQLite に保存された番号が照合されます。各経路で実際の番号を検査してから、同じ番号を A と表記して [記事の記録](runs.json) と比較します。外部の決済や実際の配送は含みません。

### エレベーターを TLC で調べる

新しいターミナルでリポジトリの直下に戻ります。Node.js 24、npm、Java 21 と [Quint の実行環境](../../adapters/quint/) を使います。

```sh
(cd adapters/quint && npm ci --ignore-scripts)
bash adapters/quint/setup.sh
bin/j2l verify examples/guide/elevator.j2l tlc
```

注文画面と TLC の記事には成功時のログから必要な箇所だけを載せています。[GitHub Actions](https://github.com/s4na/j2l/actions/workflows/verify.yml) で実際の実行結果を確認できます。
