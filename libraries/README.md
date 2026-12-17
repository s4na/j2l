# 性質のライブラリ

標準ライブラリには、複数のアプリに同じ定義で適用できる性質を収めています。たとえば `基本.保存` は、使用済みの量と残りの合計が総量に一致することを調べます。ストレージの使用量と空き容量にも、観察会の販売枚数と残席にも使えます。どのデータを渡すかは [検査計画](../framework/README.md) で指定します。

[標準の検査計画](../profiles/README.md) には、性質と実行記録の項目の対応があらかじめ書かれています。すぐに試すには `bin/jpl audit std:response --events examples/profiles/response.json` を実行します。

## 使いたい性質を探す

[準備](../README.md#試し方)を済ませ、リポジトリ直下で実行します。`bin/jpl libraries` は組み込みの性質を一覧表示します。名前を指定すると、読み込んだ依存先も含めて引数の型、前提、保証、定義位置を表示します。

```sh
make build
bin/jpl libraries
bin/jpl libraries std:web/access
```

| 検査計画の `imports` に書く名前 | 性質の例 | 確認すること |
|---|---|---|
| [std:commerce/settlement](commerce/settlement.jpllib) | 取引.定期課金、取引.在庫の引き当て、取引.返金上限 | 契約ごとの入金、注文後の在庫、返金の残額 |
| [std:stdlib/base](stdlib/base.jpllib) | `基本.保存` | 使用済みの量と残りが負にならず、合計が総量と一致する |
| [std:web/access](web/access.jpllib) | `Web.利用履歴` | 許可された操作で、本人に発行された有効なセッションが使われている |
| [std:web/roles](web/roles.jpllib) | `権限.役割による判定` | 指定した範囲で対象者が必要な役割のいずれかを持つときに限り、操作を許可する |
| [std:security/sql](security/sql.jpllib) | `SQL.文の一致` | 入力例を変えても SQL 文の識別子と引数の数が変わらない |
| [std:security/output](security/output.jpllib) | `出力.閲覧範囲` | 読めない対象や項目を返していない |
| [std:security/write](security/write.jpllib) | `書込.更新範囲` | 許可していない項目が追加・変更・削除されていない |
| [std:rails/records](rails/records.jpllib) | `Rails.更新項目` と `Rails.保存結果` | 入力と保存先の変更が許可した項目に収まり、保存結果が応答と一致する |
| [std:rails/records](rails/records.jpllib) | `Rails.一覧の公開範囲` と `Rails.一覧のSQL回数` | 返した行と項目が閲覧範囲に収まり、SQL の実行回数が指定した上限を超えない |
| [std:concurrency/updates](concurrency/updates.jpllib) | `並行.追加の整合性` | 並行して受理した要求の ID と新たに保存した ID が重複なく一致する |
| [std:database/transaction](database/transaction.jpllib) | `DB.一括更新` | 成功時は期待した値が残り、失敗時は変更前の値が残る。3つの写像がすべて空なら違反 |
| [std:database/transaction](database/transaction.jpllib) | `DB.更新記録` と `DB.更新の連続性` | 各回の保存結果を調べ、連番と前後の状態がつながることを確かめる |
| [std:distributed/events](distributed/events.jpllib) | `非同期.再送` と `非同期.再送履歴` | 初回と再送の結果が一致し、確定は1回に限られる。履歴では入力の一致も調べる |
| [std:infrastructure/resources](infrastructure/resources.jpllib) | `基盤.削除保護` | 保護対象が削除されない |

どの記録を比較するかは検査計画で指定します。たとえば [std:history](../profiles/history.json) は同じ対象の直前の記録を、[std:redelivery](../profiles/redelivery.json) は同じ対象と要求 ID の初回の記録を選びます。

## アプリ固有の条件を作る

観察会の定員や返金の単位はアプリ側で決めます。次の例では、観察会の [販売.jpllib](../examples/framework/販売.jpllib) が同じディレクトリの [sales.jpllib](../examples/framework/sales.jpllib) を読み込み、定員を3人に固定しています。

```text
ライブラリ 観察会
読込 sales.jpllib

性質 残席(販売済み 整数, 在庫 整数)
  適用 販売.在庫(3, 販売済み, 在庫)
```

`観察会.残席` を適用すると、`販売.在庫` が呼び出す `基本.保存` の条件も検査されます。定員が異なる催しには、定員も引数で受け取る `販売.在庫` を直接使えます。

- `前提` には呼び出し側が満たす条件を書きます。前提を満たさない記録は違反です。モデルでは前提も証明の対象になります。
- `保証` には真偽値を返す式を書きます。`適用` で既存の性質を組み合わせられます。
- 計算を共有するときは `関数` と `返す` を使います。範囲の判定は [基本.範囲内](stdlib/base.jpllib) が一例です。

モデルへの展開は整数の線形式と論理式に対応します。列、集合、写像などを使う条件は実行記録で照合します。[型と式の書き方](../docs/framework.md#自分の性質を書く)と[履歴の入力例](../examples/framework/history-events.json)を参照してください。

## 作った性質を確かめる

```sh
bin/jpl fmt -check examples/framework/販売.jpllib
bin/jpl lint examples/framework/販売.jpllib
bin/jpl libraries examples/framework/販売.jpllib
bin/jpl audit examples/framework/model.json
```

アプリ独自のファイルは検査計画の `imports` に相対パスで指定できます。編集後の再ビルドは不要です。組み込みの定義は [files.go](files.go) がビルド時に読み込むため、変更したら `make build` を実行してください。

組み込みの性質を追加するときは、[評価のテスト](../kernel/kernel_test.go) や [CLI のテスト](../tests/framework.sh) に、条件を満たす例と違反する例を追加します。値が欠けた場合に「未確認」になることも確認してください。

## 販売とクラウドの検査計画を移行する

販売や特定のクラウドサービスに関する定義は、[利用例](../examples/framework/) に移しました。必要なファイルを検査計画と同じディレクトリにコピーし、`imports` を次のように書き換えてください。性質の名前と引数はそのまま使えます。

| 旧指定 | コピーするファイルと新しい指定 | 検査計画の例 |
|---|---|---|
| `std:commerce/sales` | [sales.jpllib](../examples/framework/sales.jpllib) | [決済ごとの返金額を調べる](../examples/framework/history.json) |
| `std:infrastructure/cloud` | [cloud.jpllib](../examples/framework/cloud.jpllib) | [AWS の環境タグと Cloudflare の TTL を調べる](../examples/framework/cloud.json) |

別の `.jpllib` から `読込` する場合は、そのファイルからの相対パスで指定します。
