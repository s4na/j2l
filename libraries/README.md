# 性質のライブラリ

性質は「どんな値を受け取り、何が成り立つべきか」を表します。たとえば、販売枚数と残席を足すと定員になることを `販売.在庫` として定義しています。入力をどのモデルやアプリから取るかは、[フレームワークの検査計画](../framework/README.md) で指定します。

## 使いたい性質を探す

[準備](../README.md#試し方)を済ませ、リポジトリ直下で実行します。`bin/jpl libraries` は組み込みの性質を一覧表示します。名前を指定すると、読み込んだ依存先も含めて引数の型、前提、保証、定義位置を表示します。

```sh
make build
bin/jpl libraries
bin/jpl libraries std:commerce/sales
```

| 検査計画の `imports` に書く名前 | 性質の例 | 確認すること |
|---|---|---|
| [std:stdlib/base](stdlib/base.jpllib) | `基本.保存` | 使用済みの量と残りが負にならず、合計が総量と一致する |
| [std:web/access](web/access.jpllib) | `Web.利用履歴` | 許可された操作で、本人に発行された有効なセッションが使われている |
| [std:commerce/sales](commerce/sales.jpllib) | `販売.返金履歴` | 返金番号が重複せず、決済ごとの返金合計が入金額を超えない |
| [std:database/transaction](database/transaction.jpllib) | `DB.一括更新` | 成功時は期待した値が残り、失敗時は変更前の値が残る |
| [std:distributed/events](distributed/events.jpllib) | `非同期.再送` | 再送しても結果が同じで、確定は1回に限られる |
| [std:infrastructure/resources](infrastructure/resources.jpllib) | `基盤.削除保護` | 保護対象が削除されない |
| [std:infrastructure/cloud](infrastructure/cloud.jpllib) | `クラウド.CloudflareのDNS更新` | TTL がチームの指定した範囲に収まる |

## アプリ固有の条件を作る

定員3人の観察会では、[販売.jpllib](../examples/framework/販売.jpllib) で `販売.在庫` の第1引数を 3 に固定しています。

```text
ライブラリ 観察会
読込 std:commerce/sales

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
