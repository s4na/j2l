# 検証フレームワーク

検証フレームワークは、[ライブラリ](../libraries/README.md) に書いた性質と、調べたいモデルやアプリのデータを結び付けます。たとえば「販売済みの枚数と残席の合計は定員に等しい」という性質を、販売モデルの証明と、注文を保存した後の在庫の照合で共有できます。

## 保存結果を照合する

[準備](../README.md#試し方)を済ませ、リポジトリ直下で実行します。定員3人の観察会で、2枚売れた後に1席残っている例です。

```sh
make build
bin/jpl audit examples/framework/tickets.json --events - <<'JSON'
[{"operation":"注文の保存状態","orders":{"sold":2},"inventory":{"stock":1}}]
JSON
```

結果は「実行確認」です。`stock` を 2 に変えると合計が4になり、「違反」と表示されます。`stock` を省くと「未確認」です。どちらも終了コードは 1 です。

[検査計画 tickets.json](../examples/framework/tickets.json) が、次の対応を指定しています。

| 計画の項目 | この例での役割 |
|---|---|
| `imports` | 計画と同じディレクトリの [販売.jpllib](../examples/framework/販売.jpllib) を読み込む |
| `operations` | 「注文の保存状態」の記録を必須にする |
| `checks[].operation` | 同名の記録すべてを調べる。`*` なら全操作が対象 |
| `checks[].property` | `観察会.残席` を適用する |
| `checks[].args` | `販売済み` に `orders.sold` を、`在庫` に `inventory.stock` を渡す |

自分のアプリでは、テストで応答や保存結果を読み取り、JSON 配列にして渡します。操作ごとに複数の性質を指定できます。`--json` を付けると、記録の番号、操作名、判定、違反した条件を機械処理できます。入力形式や計画の誤りは終了コード 2 です。

## 同じ条件をモデルで証明する

[モデル用の計画](../examples/framework/model.json) では、同じ `観察会.残席` を [販売モデル](../systems/販売.jpl) の `不変` に指定します。購入直後とロールバック後の条件も追加しています。

```sh
bin/jpl expand examples/framework/model.json
bin/jpl audit examples/framework/model.json
```

`expand` は条件を追加した日本語の仕様を出力します。`audit` はその仕様を Lean で検証します。証明の対象はモデルです。実装については、実際に渡した記録の範囲で判定します。

## アプリに組み込む

| いつ調べるか | 方法と実例 |
|---|---|
| DB のコミット直前 | Go では起動時に `framework.NewGuard` で性質を読み込みます。トランザクション内で保存結果を読み直し、`Validate` がエラーを返したら呼び出し側でロールバックします。[Go の実装](../tests/demo-go-app/main.go) |
| 操作のたびに | [Go と Rails のテスト](../tests/replay/replay_test.go) では、Quint の操作列を再生して SQLite の値を収集し、`framework.Load` で読み込んだ計画の `Audit` に渡します。 |
| 画面を表示した後 | [Solid のテスト](../tests/demo-go-app/privacy/privacy.test.mjs) では Chrome 上の表示と期待値を [検査計画](../examples/framework/solid.json) に渡します。 |
| インフラの変更前 | `bin/jpl audit examples/framework/cloud.json --terraform examples/framework/cloud-plan.json` で変更計画を調べます。適用後の状態は別途確認してください。 |

## 検査漏れを見つける

計画に `sources` を指定すると、ソースから抽出した定義も検査対象に含めます。記録や性質がない操作は「未確認」です。抽出できる定義は言語ごとに異なり、全経路の実行は保証しません。[ソース解析の対象範囲](../docs/framework.md#検査漏れを調べる)を確認してください。

実装を変更するときは、[計画の読み込みと展開](plan.go)、[結果の集計](audit.go)、[保存前の検査](guard.go) を参照してください。リポジトリ直下で `go test ./framework` を実行できます。
