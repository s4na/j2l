# Quint の操作列を販売 API で再生する

[販売モデル](../../systems/販売.jpl) に [検査計画](../../examples/framework/model.json) の条件を追加し、Lean で検証して Quint に変換し、TLC で不変条件と事後条件を検査します。次に同じファイルを `quint run --mbt` に渡します。出力した ITF（Informal Trace Format）には、選ばれた操作名と各操作の直後の状態が入ります。[共通テスト](replay_test.go) はこのファイルを一度読み、[Go](../demo-go-app) と [Rails](../demo-rails-app) のサーバーをそれぞれ新しい SQLite ファイルで起動します。

## 実行

[ルートの手順](../../README.md) にある Lean、Go、CGO、C コンパイラー、Node.js 24、JDK 21、Ruby 4.0、Bundler、Bash、curl、shasum、tar を用意してください。リポジトリ直下で実行します。

```sh
make build
(cd adapters/quint && npm ci --ignore-scripts)
bash adapters/quint/setup.sh
(cd tests/demo-rails-app && bundle install)
bash tests/replay/test.sh
```

GitHub Actions では `Quint / tlc` ジョブで実行します。失敗した場合、ログのアプリ名、ステップ番号、操作、期待状態を確認してください。乱数シードは 42 です。80 操作の中に、操作前の在庫と操作の組み合わせが全 12 通りそろわない場合も失敗します。

## 操作の対応

販売モデルの初期宣言順で `v0` が在庫、`v1` が販売済み枚数です。1 注文を 1 枚とし、キャンセルには直近の有効な注文 ID を使います。モデルの宣言順を変更した場合は以下の対応も確認してください。

| ITF の操作 | 実際のリクエスト | 期待する応答 |
|---|---|---|
| move0、残り 3 枚 | 新しい ID で購入 | 201 |
| move0、残り 2 枚 | 同じ ID で 2 件を並行送信 | 新規 201 と再送 200 が 1 件ずつ |
| move0、残り 1 枚 | 異なる ID で 2 件を並行送信 | 成功 201 と在庫不足 409 が 1 件ずつ |
| move1 | 購入時に注文の INSERT 直後に失敗 | 500、変更なし |
| move2 | キャンセル | 200 |
| move3 | キャンセル時に注文の UPDATE 直後に失敗 | 500、変更なし |

障害の注入には SQLite の AFTER トリガーで `RAISE(FAIL, ...)` を使います。それまでの変更をアプリのトランザクションが巻き戻せるかを検査します。各ステップで GET し、さらに別の接続から在庫、全注文の ID、枚数、キャンセル状態を読み取ります。競合で負けた注文や失敗した注文が残っていれば失敗します。

Quint が扱うのは確定とロールバックを単位とする状態遷移です。並行リクエストへの展開、注文 ID と HTTP ステータスの検査はデモ固有の規則です。両リクエストのどちらが先に確定しても構いません。テストで実行した順序以外の並行処理や、実装とモデルの完全な同値性は保証しません。

## 標準の検査計画で照合する内容

[SQLite の読み取り結果](concurrency_test.go) から、`std:atomicity` で成功後の期待値と失敗後の復元を調べます。合計だけでなく、各注文の状態も比較します。並行して購入した区間では、`std:concurrency` が新規受理と保存を注文 ID ごとに照合します。

[再送テスト](retry_test.go) は別の DB で注文の追加回数を数え、`std:retry` と `std:write` で再送前後の状態を調べます。SQL の引数については、[Rails のテスト](../demo-rails-app/sql_bindings_test.rb) をこの手順で、[Go のテスト](../demo-go-app/sql_bindings_test.go) を `make test` で実行します。[標準の検査計画の一覧](../../profiles/README.md) に必要な記録をまとめています。
