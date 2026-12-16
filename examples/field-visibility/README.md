# japanese2lean で管理用メモの漏えいを検出する

カードの共有相手に管理用メモを見せないために、[標準の検査計画](../../profiles/)を2つ使います。`std:response` で返却項目を調べ、`std:privacy` でメモだけを変更したときに共有相手が見る内容を比べます。

[HTTP の記録](trace.json)は、同じチームの2人が `GET /cards/7` を呼び、どちらにも 200 が返った架空の例です。

| 読む人 | JSON 本文 |
|---|---|
| 管理者（ID 10） | `{"id":7,"title":"会議の準備","internal_note":"確認中"}` |
| 共有相手（ID 11） | `{"id":7,"title":"会議の準備"}` |

## 一度に試す

[ビルドに必要なツール](../../README.md#試し方)と Bash、jq を用意し、リポジトリ直下で実行します。

```sh
make build
bash examples/field-visibility/run.sh
```

[run.sh](run.sh) は一時ファイルに誤りを加えて、次の違いを再現します。想定した「違反」「不一致」「反例あり」をすべて検出できると、終了コード 0 で終わります。

| 共有相手への応答 | `std:response` | `refine-http` | `std:privacy` |
|---|---|---|---|
| 本来のタイトルを返す | 違反なし | 一致 | 違反なし |
| `internal_note` を追加する | 違反 | 不一致 | 実行しない |
| `title` にメモを混ぜる | 違反なし | 一致 | 違反 |

## 1. 許可した項目と実際の返却項目を照合する

```sh
d=examples/field-visibility
jq -f "$d/fields.jq" "$d/trace.json" |
  bin/jpl audit std:response --events - --require 管理者がカードを読む --require 一般利用者がカードを読む
bin/jpl refine-http "$d/contract.json" "$d/trace.json"
```

[fields.jq](fields.jq) は HTTP の記録を [std:response](../../profiles/response.json) の入力に変換します。共有相手の1件はこうなります。

```json
{
  "operation": "一般利用者がカードを読む",
  "allowed": true,
  "present": true,
  "allowedFields": ["id", "title"],
  "fields": ["id", "title"]
}
```

`allowedFields` はテストで決めた利用者 ID ごとの許可項目、`fields` は実際の JSON 本文のキーです。[出力.閲覧範囲](../../libraries/security/output.jpllib) は許可していないキーが1つでもあれば違反と判定します。`--require` を付けると、どちらかの操作の記録がない場合は「未確認」になります。

管理者にメモを返し忘れても、許可項目の範囲には収まります。そこで `refine-http` で[HTTP 契約](contract.json)とも照合します。管理者には `internal_note` が必須で、共有相手にこのキーがあると `unexpected_key` と表示されます。

## 2. メモだけを変更して、共有相手に見える内容を比べる

管理者が見るメモを「確認中」から「完了」に書き換えた記録を作ります。共有相手が見るタイトルは同じなので、結果は「違反 0」です。

```sh
d=examples/field-visibility
jq '(.exchanges[] | select(.request.actor == 10) | .response.body.json).internal_note = "完了"' \
  "$d/trace.json" > bin/after-note.json
jq -s -f "$d/privacy.jq" "$d/trace.json" bin/after-note.json |
  bin/jpl audit std:privacy --events - --require 共有相手への応答
```

[privacy.jq](privacy.jq) は共有相手の HTTP ステータス、カード ID、タイトルを文字列にまとめ、変更前を `before`、変更後を `after` に入れます。[std:privacy](../../profiles/privacy.json) はこの2つを [Web.機密情報](../../libraries/web/access.jpllib) に渡して、一致するか調べます。

`run.sh` の手順4では、変更前後それぞれのタイトルにメモを連結します。「会議の準備確認中」と「会議の準備完了」は、どちらも HTTP 契約どおりの文字列です。値を比べると `変更前 == 変更後` が成立せず、違反になります。

自分のアプリでは、メモだけを更新する前後に同じ共有相手で API を呼び、2回の記録を渡します。画面に表示する項目が増えたら、[privacy.jq](privacy.jq) の比較対象にも加えてください。検査結果が当てはまるのは、記録した組み合わせと比較した値です。

## 3. 日本語で書いた権限の条件を検証する

```sh
bin/jpl check examples/field-visibility/管理用メモ.jpl
```

[管理用メモ.jpl](管理用メモ.jpl) では、アカウントが有効か、同じチームか、管理者か、作成者か、共有相手かの全32通りについて、6つの保証を検証します。`run.sh` の手順6で管理者の確認を外すと、管理者ではない共有相手にもメモを返す反例が見つかります。

この検証の対象は仕様に書いた判定です。アプリの応答は手順1と2で別に確認します。実際のアプリから記録を集める例は [Fizzy の結合テスト](../../tests/fizzy/)を参照してください。
