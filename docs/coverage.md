# 要件から実装とモデルの対応を調べる

モデルに書き忘れた処理は、モデル内の操作だけを変更しても発見できません。先に要件や実装から振る舞いを列挙し、レビューした対応表を集計します。集計に LLM は不要です。

対応表を作るときは、同梱の [j2l-model-coverage](../.agents/skills/j2l-model-coverage/README.md) も使えます。会話を引き継がないサブエージェントが実装と要件を別々に読み、別のサブエージェントがモデルの操作と保証を照合します。

```sh
make build
bin/j2l inventory examples/demo-rails-app/app/models/order.rb
bin/j2l coverage examples/coverage.json
bin/j2l coverage examples/coverage.json --json
```

[例](../examples/coverage.json)は Ruby が必要です。購入後の在庫にはモデルと保証があります。同じ注文を再送する処理はモデルにありません。要件2件のうち1件に対応するため、両方の率が50%になります。要件にひも付かない Order.cancel も別に表示し、終了コード1を返します。

## 対応表を作る

- model は1つの .j2l ファイル、sources は inventory に渡すファイルやディレクトリの配列です。相対パスは対応表の場所が基準です。入力には信頼できるローカルファイルを使います。
- items の1行に要件を1つ記録します。id は重複しない識別子、requirement は条件と観測結果、operation は対応表のディレクトリから inventory を実行したときの操作名です。同じ操作に複数の要件を対応付けられます。
- modelLine と guaranteeLine は空行を含めて1から数えます。単独の仕様では操作と保証の各節の式を指定します。システムでは初期、操作、トランザクション、更新をモデル行に、不変、確定後、ロールバック後、常にいずれを保証行に指定します。

| status | 必要な根拠 |
|---|---|
| COVERED | operation、modelLine、guaranteeLine |
| UNGUARDED | operation、modelLine。対応する保証が未記載 |
| MISSING | モデルへの対応なし |
| UNKNOWN | 対応が判断できない理由を reason に記録 |
| OUT_OF_SCOPE | 除外理由を reason に記録 |

最後の3種類も実装が分かれば operation を付けます。モデル行や保証行は表で指定した場合だけ記載します。機械的に確認するのは操作名の存在、行の区分と判定の整合性です。行の意味や実装との一致はレビューで確認します。コードや行番号が変わったら対応を見直してください。モデルの証明には check、状態モデルの検出力の確認には assess を使います。

## 数字の読み方

分母 total は OUT_OF_SCOPE を除いた要件数で、UNKNOWN も含みます。モデル対応率 modelPercent は COVERED と UNGUARDED の合計、保証対応率 guaranteePercent は COVERED の件数をそれぞれ分母で割った百分率です。分母が0なら両方とも null です。操作の未対応一覧 unmapped は件数に混ぜません。実行カバレッジや全分岐の対応率は測定しません。

終了コードは全対象が COVERED で未対応操作がなければ0、対応漏れ、保留、保証不足、分母0のいずれかで1、入力不備や解析エラーで2です。出力を保存する場合は、要件や操作名が含まれることに注意してください。
