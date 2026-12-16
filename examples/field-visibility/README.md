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

| 応答の内容 | `std:response` | `カード.返却項目` | `refine-http` | `std:privacy` |
|---|---|---|---|---|
| 2人に契約どおりの項目を返す | 違反なし | 違反なし | 一致 | 違反なし |
| 管理者にメモを返し忘れる | 違反なし | 違反 | 実行しない | 実行しない |
| 共有相手に `internal_note` を返す | 違反 | 違反 | 不一致 | 実行しない |
| 共有相手の `title` にメモを混ぜる | 違反なし | 違反なし | 一致 | 違反 |

## 1. 標準ライブラリにカードのルールを加える

[カード.jpllib](カード.jpllib) で [出力.閲覧範囲](../../libraries/security/output.jpllib) を読み込みます。この例の2人はどちらもカードを読めるので、閲覧可の引数に `true` を渡します。

```text
ライブラリ カード
読込 std:security/output

# この例では有効な管理者と共有相手が同じカードを読む。
性質 返却項目(管理者 真偽値, 返却あり 真偽値, 許可項目 集合[文字列], 実際の項目 集合[文字列])
  適用 出力.閲覧範囲(true, 返却あり, 許可項目, 実際の項目)
  保証 含む(実際の項目, "id") && 含む(実際の項目, "title")
  保証 含む(実際の項目, "internal_note") == 管理者
```

`適用` で許可していない項目の返却を調べます。2行の `保証` で、全員に ID とタイトルを返すことと、管理者にだけメモを必ず返すことを指定します。

[検査計画](fields.json) で操作ごとに `管理者` に渡す値を決めます。管理者が読む操作には `=true`、共有相手が読む操作には `=false` を指定します。[fields.jq](fields.jq) は [HTTP 契約](contract.json) から許可項目を、[HTTP 記録](trace.json) から実際の返却項目を取り出します。

```sh
d=examples/field-visibility
jq --slurpfile contract "$d/contract.json" -f "$d/fields.jq" "$d/trace.json" > bin/card-events.json
bin/jpl audit std:response --events bin/card-events.json --require 管理者がカードを読む --require 一般利用者がカードを読む
bin/jpl audit "$d/fields.json" --events bin/card-events.json
bin/jpl refine-http "$d/contract.json" "$d/trace.json"
```

管理者にメモを返し忘れた場合も試せます。

```sh
jq 'map(if .operation == "管理者がカードを読む" then .fields -= ["internal_note"] else . end)' \
  bin/card-events.json > bin/missing-note.json
bin/jpl audit std:response --events bin/missing-note.json
bin/jpl audit examples/field-visibility/fields.json --events bin/missing-note.json
```

許可した項目しか返していないので、`std:response` は「違反 0」です。`カード.返却項目` では最後の保証が成立せず、「違反 1」と表示されて終了コード 1 が返ります。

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
