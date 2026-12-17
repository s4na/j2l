# 予約処理の構造カバレッジ

Ruby とビルド済みの j2l を使います。リポジトリのルートで次のコマンドを実行します。

```sh
make build
bin/j2l check examples/structure/reserve.j2l
bin/j2l coverage --ruby examples/structure/plan.json --json
```

[実装](reservation.rb)は希望席数が残席を超えると予約を断ります。[モデル](reserve.j2l)は予約が成立する場合だけを扱います。[対応表](plan.json)には予約後の残席を計算する操作とメソッドの対応だけを記録しています。

モデルの保証は証明できますが、分岐は未対応なので最後のコマンドは終了コード1を返します。メソッドは1件中1件、分岐は1件中0件が対応します。対応表の更新方法は[構造カバレッジの説明](../../docs/coverage.md)を参照してください。
