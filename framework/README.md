# 検証フレームワーク

検証フレームワークは、[ライブラリ](../libraries/README.md) に書いた性質と、調べたいモデルやアプリのデータを結び付けます。たとえば「販売済みの枚数と残席の合計は定員に等しい」という性質を、販売モデルの証明と、注文を保存した後の在庫の照合で共有できます。

## 検査計画を選ぶ

[標準の検査計画](../profiles/README.md) を選ぶと、検査計画の JSON を作らずに照合できます。リポジトリ直下で `make build` を実行した後、次の例を試してください。

```sh
bin/j2l profiles
bin/j2l audit std:atomicity --events examples/profiles/atomicity.json
```

Go のテストでは、`profiles.Load("std:atomicity")` が返す計画の `Audit` に実行記録を渡します。[SQLite から変更前後の状態を集める例](../examples/replay/concurrency_test.go)を参照してください。

## 保存結果を照合する

[準備](../README.md#試し方)を済ませ、リポジトリ直下で実行します。定員3人の観察会で、2枚売れた後に1席残っている例です。

```sh
make build
bin/j2l audit examples/framework/tickets.json --events - <<'JSON'
[{"operation":"注文の保存状態","orders":{"sold":2},"inventory":{"stock":1}}]
JSON
```

結果は「実行確認」です。`stock` を 2 に変えると合計が4になり、「違反」と表示されます。`stock` を省くと「未確認」です。どちらも終了コードは 1 です。

[検査計画 tickets.json](../examples/framework/tickets.json) が、次の対応を指定しています。

| 計画の項目 | この例での役割 |
|---|---|
| `imports` | 計画と同じディレクトリの [販売.j2llib](../examples/framework/販売.j2llib) を読み込む |
| `operations` | 「注文の保存状態」の記録を必須にする |
| `checks[].operation` | 同名の記録すべてを調べる。`*` なら全操作が対象 |
| `checks[].property` | `観察会.残席` を適用する |
| `checks[].args` | `販売済み` に `orders.sold` を、`在庫` に `inventory.stock` を渡す |

自分のアプリでは、テストで応答や保存結果を読み取り、JSON 配列にして渡します。操作ごとに複数の性質を指定できます。`--json` を付けると、記録の番号、操作名、判定、違反した条件を機械処理できます。入力形式や計画の誤りは終了コード 2 です。

### 複数回の実行を比較する

たとえば、1回目の更新で保存した値が2回目の更新前に消えても、各回の保存結果だけでは見落とすことがあります。[履歴の計画](../profiles/history.json)は、各回の保存結果に加えて、直前の保存結果と今回の変更前の値を照合します。

```sh
bin/j2l audit std:history --events examples/profiles/history.json --json
```

| `checks[].scope` | 比較する記録 | 計画の例 |
|---|---|---|
| 省略 | 1件ずつ検査する | [1回の更新](../profiles/atomicity.json) |
| `adjacent` | 直前の `previous` と今回の `current` | [更新の連続性](../profiles/history.json) |
| `compare` | 初回の `first` と今回の `current` | [同じ要求の再送](../profiles/redelivery.json) |

`adjacent` で `"operation":"*"` と `"groupBy":["stream"]` を指定すると、「完了する」「再開する」のように操作名が変わっても、同じ対象の記録を入力順に追えます。`compare` は操作名ごとに初回を選びます。比較結果の `baseline` と `row` は、入力配列の先頭を1とした位置です。[比較の設定](../docs/framework.md#記録の順序とグループを指定する)では、1件だけのグループの扱いも説明しています。

### 記録の欠落や重複を調べる

`--require 操作名` で必須の操作を追加できます。すべての `operation` が `*` の標準の検査計画では、`--source パス` で関数の定義も検査対象に含められます。[操作名が固定の計画](../profiles/README.md#検査漏れを-ci-で見つける)では関数名との対応を指定してください。独自の計画では `sources` にパスを書きます。

同じ JSON オブジェクトに重複するキーがある場合は、どの値を使うか決められないため読み込みを中止します。検査計画の項目名は大文字と小文字を区別します。実行記録では、計画が参照しない項目を含めることもできます。

## 同じ条件をモデルで証明する

[モデル用の計画](../examples/framework/model.json) では、同じ `観察会.残席` を [販売モデル](../examples/systems/販売.j2l) の `不変` に指定します。購入直後とロールバック後の条件も追加しています。

```sh
bin/j2l expand examples/framework/model.json
bin/j2l audit examples/framework/model.json
```

`expand` は条件を追加した日本語の仕様を出力します。`audit` はその仕様を Lean で検証します。証明の対象はモデルです。実装については、実際に渡した記録の範囲で判定します。

## アプリに組み込む

| いつ調べるか | 方法と実例 |
|---|---|
| DB のコミット直前 | Go では起動時に `framework.NewGuard` で性質を読み込みます。トランザクション内で保存結果を読み直し、`Validate` がエラーを返したら呼び出し側でロールバックします。[Go の実装](../examples/demo-go-app/main.go) |
| 操作のたびに | [Go と Rails のテスト](../examples/replay/replay_test.go) では、Quint の操作列を再生して SQLite の値を収集し、`framework.Load` で読み込んだ計画の `Audit` に渡します。 |
| 画面を表示した後 | [Solid のテスト](../examples/demo-go-app/privacy/privacy.test.mjs) では Chrome 上の表示と期待値を [検査計画](../examples/framework/solid.json) に渡します。 |
| インフラの変更前 | `bin/j2l audit examples/framework/cloud.json --terraform examples/framework/cloud-plan.json` で変更計画を調べます。適用後の状態は別途確認してください。 |

## 検査漏れを見つける

計画に `sources` を指定すると、ソースから抽出した定義も検査対象に含めます。記録や性質がない操作は「未確認」です。抽出できる定義は言語ごとに異なり、全経路の実行は保証しません。[ソース解析の対象範囲](../docs/framework.md#検査漏れを調べる)を確認してください。

実装を変更するときは、[計画の読み込みと展開](plan.go)、[結果の集計](audit.go)、[保存前の検査](guard.go) を参照してください。リポジトリ直下で `go test ./framework` を実行できます。
