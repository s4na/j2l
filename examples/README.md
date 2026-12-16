# japanese2lean でアプリの仕様と実行記録を照合する

アプリのテストで集めた記録を `bin/jpl audit` に渡すと、どの操作がどのルールに違反したか分かります。まずは付属の記録で試します。[必要なツール](../README.md#試し方)を用意し、リポジトリ直下で実行してください。

```sh
make build
bin/jpl audit std:response --events examples/profiles/response.json --require 一覧 --require 詳細
```

## 標準の検査計画を使う

[応答の記録](profiles/response.json)には、一覧で本文だけを返した例と、閲覧できない詳細を返さなかった例があります。上のコマンドでは `全条件を確認 2　違反 0　未確認 0` と表示されます。

- [標準の検査計画 `std:response`](../profiles/response.json) は、記録の `allowedFields` を許可項目、`fields` を実際の返却項目として[ライブラリの `出力.閲覧範囲`](../libraries/security/output.jpllib) に渡します。
- `--require` で、テストに必要な操作を指定します。一覧の `fields` にだけ `"memo"` を加えると「違反」、詳細の記録を丸ごと除くと「未確認」になります。

自分のアプリで試すときは、テストで期待する許可項目と、応答から取り出した項目を別々に記録し、`--events` のパスを差し替えます。再送や一括更新には[ほかの標準の検査計画](../profiles/README.md)を使えます。

## アプリの項目名やルールに合わせる

[観察会のチケット販売](framework/README.md)では、注文と在庫の記録をそのまま使います。検証フレームワークの検査計画で `orders.sold` と `inventory.stock` を日本語の引数に対応付け、標準ライブラリの `基本.保存` に「定員は3人」という条件を加えます。

```sh
bin/jpl audit examples/framework/tickets.json --events examples/framework/ticket-events.json
bin/jpl audit examples/framework/model.json
```

1行目はテストで記録した時点の残席を調べます。2行目は同じルールを[販売モデル](../systems/販売.jpl)に適用し、購入やキャンセルを繰り返しても成立するかを調べます。モデルの検証だけでは、アプリが実際に保存した値までは分かりません。

## 仕様や HTTP 応答を直接調べる

| 使うコマンド | 試す例 |
|---|---|
| `bin/jpl check examples/チケット購入.jpl` | [日本語の仕様](チケット購入.jpl)に入力、前提、購入後の計算、保証を書く |
| `bin/jpl check systems/投稿の公開範囲.jpl` | [状態モデル](../systems/投稿の公開範囲.jpl)に共有や解除の操作を書く |
| `bash examples/field-visibility/run.sh` | [管理用メモ](field-visibility/)で `jpl check` と `jpl refine-http` を試し、権限の判定ミスと応答に混じった余分な項目を見つける |
