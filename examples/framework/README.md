# 注文と在庫の記録を検証フレームワークに渡す

定員3人の観察会で、2席を販売しました。注文と在庫を別々に保存した後、販売済みの席と残席の合計が定員に合うかを調べます。[準備](../../README.md#試し方)を済ませ、リポジトリ直下で実行してください。

```sh
bin/j2l audit examples/framework/tickets.json --events examples/framework/ticket-events.json
```

[実行記録](ticket-events.json)は次の1件です。2席を販売して1席が残ったので、結果は `全条件を確認 1　違反 0　未確認 0` です。

```json
[
  {"operation":"注文の保存状態","orders":{"sold":2},"inventory":{"stock":1}}
]
```

## 1. 検査計画で記録の項目を引数に割り当てる

[検査計画](tickets.json)には、使うライブラリと、どの操作でどの性質を確かめるかを書きます。「性質」は、データが満たすべき条件に名前を付けたものです。

```json
{
  "imports": ["販売.j2llib"],
  "operations": ["注文の保存状態"],
  "checks": [{
    "operation": "注文の保存状態",
    "property": "観察会.残席",
    "args": {"販売済み": "orders.sold", "在庫": "inventory.stock"}
  }]
}
```

`operations` で「注文の保存状態」の記録を必須にします。`args` の左側は性質の引数名、右側は記録から値を読むパスです。たとえばアプリが残席を `{"seats":{"available":1}}` と記録するなら、`"在庫": "seats.available"` に変えます。

## 2. 標準ライブラリに定員を渡す

[販売.j2llib](販売.j2llib) で、観察会の定員を3人に固定します。`imports` にはファイル名を書き、`property` にはファイル内のライブラリ名と性質名を使います。

```text
ライブラリ 観察会
読込 sales.j2llib

性質 残席(販売済み 整数, 在庫 整数)
  適用 販売.在庫(3, 販売済み, 在庫)
```

[販売.在庫](sales.j2llib) は `読込 std:stdlib/base` で読み込んだ [基本.保存](../../libraries/stdlib/base.j2llib) に、定員、販売済み、在庫を渡します。今回の記録では、販売済みの2席が0席以上3席以下で、残席の1席が0席以上であり、合計が3席になることを確認します。

催しごとに定員が違う場合は、記録に `capacity` を加えます。検査計画の `imports` を `["sales.j2llib"]`、`property` を `販売.在庫` に変え、`args` に `"定員": "capacity"` を追加すると、同じ性質を使えます。

## 3. 違反と記録不足を見分ける

`--events -` で標準入力から別の記録を渡せます。次のコマンドはどちらも終了コードが 1 になります。

```sh
bin/j2l audit examples/framework/tickets.json --events - <<'JSON'
[{"operation":"注文の保存状態","orders":{"sold":2},"inventory":{"stock":2}}]
JSON
```

2席を販売したのに2席が残っています。「違反」と、標準ライブラリで成立しなかった式 `使用済み + 残り == 総量` が表示されます。

```sh
echo '[]' | bin/j2l audit examples/framework/tickets.json --events -
```

こちらは「未確認」です。必須の記録がないので、テストで注文を保存し、その後の値を記録しているか確認します。

## 4. 同じ性質を販売モデルにも使う

```sh
bin/j2l expand examples/framework/model.json
bin/j2l audit examples/framework/model.json
```

`expand` で、ライブラリの条件を追加した日本語の仕様を読めます。出力の `不変 販売済 は 3 以下` や `不変 販売済 + 在庫 は 3 と等しい` が、残席のルールから追加された条件です。`audit` でその仕様を検証します。

[モデル用の検査計画](model.json)では `model` に[販売モデル](../../systems/販売.j2l)を指定します。`operation` を `不変` にして、`観察会.残席` の引数にモデルの変数 `販売済` と `在庫` を割り当てます。購入を取り消したときの在庫には、別の標準ライブラリの [DB.ロールバック](../../libraries/database/transaction.j2llib) を使い、変更前の値と比べます。

## ほかの検査計画を試す

| 調べること | 検査計画と入力 |
|---|---|
| 編集権限、セッション、組織の分離 | [web.json](web.json) と [events.json](events.json) |
| セッションの利用履歴と決済ごとの返金 | [history.json](history.json) と [history-events.json](history-events.json) |
| Terraform で予定している削除や設定変更 | [cloud.json](cloud.json) と [cloud-plan.json](cloud-plan.json) |

```sh
bin/j2l audit examples/framework/web.json --events examples/framework/events.json
bin/j2l audit examples/framework/history.json --events examples/framework/history-events.json
bin/j2l audit examples/framework/cloud.json --terraform examples/framework/cloud-plan.json
```

[ライブラリ一覧](../../libraries/)から使いたい性質を選び、[検証フレームワークの説明](../../framework/)で記録の渡し方を確認できます。
