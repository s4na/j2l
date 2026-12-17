# 標準の検査計画

アプリのテストで集めた記録を、認証、応答、保存結果などの観点から検査します。たとえば「非公開の項目を応答に含めていないか」を調べるには `std:response` を使います。検査計画や日本語の仕様ファイルを自分で書かずに試せます。

## 業務要件から検査項目を探す

まず「誰が何をできるか」「どんな結果を約束するか」を普段の言葉で書いてください。失敗時の扱いや禁止したいことも、決まっていれば書き添えます。検査計画の名前や j2l の文法は不要です。

[準備](../README.md#試し方)を済ませ、リポジトリの直下で実行します。

```sh
make build
echo '注文をキャンセルできる。' | bin/j2l discover -
bin/j2l discover independent/requirements.md
bin/j2l discover --json independent/requirements.md
bin/j2l discover --ask independent/requirements.md
```

「キャンセル」という語から、返金額の上限、再送、失敗時の変更、操作できる人について質問が表示されます。たとえば返金を扱う場合は、一部返金後に元の全額を返そうとする操作を試せます。入金額、返金済みの金額、今回の返金額があれば、返金の合計が入金額を超えないかを検査できます。キャンセル料や返金期限はこの検査の対象外です。

- `--json` は候補と行の組ごとに `profile`、`line`（1始まり）、`word`（登録順で最初に一致した語）、`question`、`scenario` を配列で返します。該当なしは `[]` です。検査は実行しません。
- 通常は候補ごとに、根拠となる行と語、質問、試す操作、検査項目、記録例を試すコマンドが表示されます。
- `--ask` では質問に「はい」「いいえ」「保留」（`y`、`n`、`?`）で答えます。「はい」を選んだ候補だけに検査項目とコマンドが表示されます。既定では回答を保存しません。標準入力を回答に使うため、要件はファイルで渡してください。
- `bin/j2l discover --ask --save answers.json independent/requirements.md` は最後まで回答すると新規ファイルに保存します。既存のファイルは上書きしません。途中で入力が終わると保存しません。
- `sourceSHA256` は要件ファイルのバイト列の SHA-256 です。`decisions` は `--json` の各行に `answer`（はい、いいえ、保留）を加えた配列です。候補ごとに1回質問し、同じ候補の全行に同じ回答を記録します。該当なしは空配列です。回答は検査結果とは別に扱います。
- 表示された `audit` コマンドは同梱の記録例を検査します。自分のアプリを調べるときは、例に合わせて実行記録を作り、`--events` のファイルを差し替えます。

`discover` は入力を外部へ送信せず、登録語の部分一致で候補を探します。否定や文脈は判別できないため、「返金しない」でも返金の候補が表示されます。候補の有無から仕様の正しさや網羅性は判断できません。標準検査で扱えない条件は[別の担当者に要件から考えてもらう](../docs/assess.md#要件から別の条件を考える)方法もあります。

候補がない場合も正常終了します。空の要件、UTF-8 以外の入力、回答途中の入力終了などでは終了コード 2 が返ります。

## 応答に余分な項目がないか調べる

[準備](../README.md#試し方)を済ませてから、リポジトリ直下で実行してください。

```sh
make build
bin/j2l profiles
bin/j2l audit std:response --require 一覧 --require 詳細 --events examples/profiles/response.json
```

[入力例](../examples/profiles/response.json) は、本文だけを一覧で読める人と、詳細を読めない人の記録です。次は、本文と一緒に本人用のメモを返してしまった例です。

```sh
bin/j2l audit std:response --events - <<'JSON'
[{"operation":"一覧","allowed":true,"present":true,"allowedFields":["body"],"fields":["body","memo"]}]
JSON
```

`出力.閲覧範囲` の違反で終了コード 1 が返ります。テストでは、`allowed` と `allowedFields` を権限表やモデルから決め、`present` と `fields` を実際の応答から取ります。両方を同じ応答から作ると、実装の誤りを見逃します。[Go と Rails の応答を照合する例](../examples/demo-go-app/privacy/privacy.test.mjs)では、モデルが示す閲覧範囲と、アプリが返した一覧・詳細を比較しています。

## 課金と在庫を仕様とは別に検査する

`bin/j2l audit std:renewal --events examples/profiles/renewal.json` で、更新と再処理の両方を検査できます。契約額や処理前の状態は契約台帳や在庫記録から、処理後の値は実際の結果から渡してください。[Go のテスト](../adapters/goimpl/settlement_test.go)では同じ記録形式で二重課金と過剰販売を検出します。

| 検査計画 | 必要な記録と検査範囲 |
|---|---|
| [std:renewal](../examples/profiles/renewal.json) | 同一契約・同一期間の解約状況 `cancelled`、処理前の入金状況 `alreadyPaid`、決済結果 `paid`、契約額 `fee` と今回の入金額 `charged` を照合します。全額を一度に受け取る契約が対象です。 |
| [std:checkout](../examples/profiles/checkout.json) | 注文前の在庫 `stock`、注文数 `quantity`、決済結果 `paid` と注文後の在庫 `remaining` を照合します。分納や取り置きは扱いません。 |
| [std:refund](../examples/profiles/refund.json) | 同じ取引の入金額 `received` から返金済みの累計 `refunded` を引き、今回の返金額 `refund` が残額以内か検査します。 |

各行を独立に扱います。並行処理で複数の要求が同じ古い入金状況を読んだ場合は、確定した台帳の件数も別途確認してください。

## 何を記録するか

[各計画の入力例](../examples/profiles/)はそのまま CLI に渡せます。入力は JSON 配列です。各行には、操作名を表す文字列 `operation` と下表の項目が必要です。記録に実際のセッションの秘密値や個人情報を含めないでください。検査対象の ID はテスト用の一貫した識別子に置き換えられます。

| 検査計画 | 項目と判定条件 |
|---|---|
| [std:access](access.json)・[入力例](../examples/profiles/access.json) | 保護された操作の `allowed` が真なら `authenticated` が真で、`owner` または `delegated` が真。時刻は `session.start ≤ now < session.end` で `session.revoked` が偽。本人か委任先に限る操作に使う |
| [std:session](session.json)・[入力例](../examples/profiles/session.json) | 発行履歴 `issued`、失効履歴 `revoked`、操作履歴 `requests` を ID と時刻で照合。許可された操作の本人、期限、失効を調べる。[記録例](../examples/profiles/session.json)を参照 |
| [std:tenant](tenant.json)・[入力例](../examples/profiles/tenant.json) | `allowed` が真なら、`user.id` と対象の `tenant` の組が `memberships` にある。所属は `{"利用者":"a","組織":"x"}` の配列 |
| [std:roles](roles.json)・[入力例](../examples/profiles/roles.json) | `user` が `scopes` のいずれかで `roles` のいずれかを持つかを `grants` から求め、許可・拒否の結果 `allowed` と照合する |
| [std:response](response.json)・[入力例](../examples/profiles/response.json) | `present` が真なら `allowed` も真で、`fields` が `allowedFields` の範囲内。応答に対象が含まれない場合は `fields` が空 |
| [std:write](write.json)・[入力例](../examples/profiles/write.json) | 文字列の写像 `before` と `after` の間で、追加・削除・変更があった項目はすべて `allowedFields` に含まれる |
| [std:privacy](privacy.json)・[入力例](../examples/profiles/privacy.json) | 非公開の値だけを変えた2回の実行で、他人から見える結果 `before` と `after` が一致する。文字列や比較用のハッシュを渡す |
| [std:security](security.json)・[入力例](../examples/profiles/security.json) | SQL の引数化、本人または委任先への応答、テキスト表示をまとめて検査する。下記参照 |
| [std:rails](rails.json)・[入力例](../examples/profiles/rails.json) | Rails で受け付けた項目、DB の変更、保存の成否、一覧の行と項目、SQL の実行回数を検査する |
| [std:sql](sql.json)・[入力例](../examples/profiles/sql.json) | 入力例のラベル `sample`、SQL 文の識別子 `shape`、引数の数 `bindings`、調べたい値を引数として渡したかを示す `bound` を使う。下記参照 |
| [std:text](text.json)・[入力例](../examples/profiles/text.json) | 文字列専用の表示先で、元の文字列 `expected` と DOM の `displayed` が一致し、子要素数 `children` が 0 |
| [std:integrity](integrity.json)・[入力例](../examples/profiles/integrity.json) | 必須のキーと参照先を持つ表で、行数 `rows`、異なるキーの数 `distinctKeys`、参照先がある行数 `linkedRows` がすべて等しく、0以上になる。[MySQL と PostgreSQL の集計例](../examples/database/) |
| [std:atomicity](atomicity.json)・[入力例](../examples/profiles/atomicity.json) | `success` が真なら `after` が `expected` と、偽なら `before` と一致する。3つの状態は整数の写像で、すべて空なら違反 |
| [std:history](history.json)・[入力例](../examples/profiles/history.json) | `std:atomicity` の各状態に1項目以上を記録し、対象の ID `stream` と正の整数 `step` を加える。前回の `after` と今回の `before` が一致し、`step` が1ずつ増える |
| [std:concurrency](concurrency.json)・[入力例](../examples/profiles/concurrency.json) | 追加だけを行う区間で、2件以上の要求 ID `attempts`、新規受理した ID `accepted`、新規保存した ID `committed` を配列で渡す。受理と保存の ID が重複なく一致し、件数が `before` から保存件数分だけ増えて `after` になる |
| [std:retry](retry.json)・[入力例](../examples/profiles/retry.json) | 1件の記録に初回と再送の整数値 `first` と `retry` をまとめる。両者が一致し、確定回数 `commits` が 1。`requestId` を付けると記録間でも結果を照合する |
| [std:redelivery](redelivery.json)・[入力例](../examples/profiles/redelivery.json) | 成功するたびに記録する。同じ `stream` と `requestId` で入力と結果の識別子 `input`、`result` が初回と一致し、累計の確定回数 `commits` が毎回 1 |

### 役割の継承を確かめる

`std:roles` の `scopes` には対象と権限の継承元、`roles` には操作を許可する役割を列挙します。どちらも配列に1件以上の文字列を重複なく指定します。`grants` には `{"利用者":"u1","範囲":"org:a","役割":"editor"}` のように、操作時点の付与記録を並べます。継承関係や役割の上下関係は、テスト側で展開してください。

[入力例](../examples/profiles/roles.json)の `u1` は組織から編集権限を継承しています。`allowed` を偽にすると、本来できる編集を拒否したため違反になります。逆に `user` を権限のない `u3` に変えて許可した場合も違反です。

### 更新と再送を追う

```sh
bin/j2l audit std:history --events examples/profiles/history.json
bin/j2l audit std:redelivery --events examples/profiles/redelivery.json
```

履歴は `stream` ごとに入力順で調べます。操作名が「完了する」から「再開する」に変わっても同じ対象なら連番を続けます。対象ごとに2件以上なければ、連続性は未確認です。

[更新の例](../examples/profiles/history.json)では、最初に `v` を 1 から 2 に更新し、続く更新に失敗して 2 に戻ります。2件目の `before` と `after` を両方とも `{"v":1}` に変えると、その更新だけを調べる `std:atomicity` は通ります。`std:history` では前回の保存結果と一致しないため違反になります。

再送は操作名ごとに調べます。`std:redelivery` には入力と結果を比較できる空でない文字列を渡し、`commits` は要求ごとの保存件数などから集計してください。1件だけでも必須項目と確定回数を調べますが、再送時の挙動を確かめるには同じ要求を実際に再送して記録します。

`stream` と `requestId` には前後に空白のない、空でない文字列を使います。`std:retry` では同じ操作の全件で `requestId` を省略できます。1件でも指定したら全件で必要です。

### SQLと応答と画面表示をまとめて調べる

```sh
bin/j2l audit std:security --events examples/profiles/security.json --json
```

[入力例](../examples/profiles/security.json)のように、次の3種類の記録を同じ配列に入れます。いずれかを省くと「未確認」になります。検査項目を絞るには `std:sql`、`std:access`、`std:response`、`std:text` などを個別に使います。

| `operation` | 何を確かめるか |
|---|---|
| `SQL` | 同じ検索を表す `query` ごとに `std:sql` と同じ比較をする。さらに、毎回の `shape` と `bindings` が、あらかじめ決めた `expectedShape` と `expectedBindings` に一致することを求める |
| `応答` | 本人か委任先に限定した応答を扱う。`allowed` が真なら `authenticated` が真で、`owner` または `delegated` が真であることを求める。`present`、`allowedFields`、`fields` は `std:response` と同じ条件で調べる |
| `テキスト表示` | `std:text` と同じ条件で、文字列専用の領域に余計な要素がなく、元の文字列がそのまま表示されることを調べる |

SQL インジェクション対策の確認には、入力値を引数として渡す検索を使います。検索ごとに異なる入力で2件以上記録してください。列名や並び順を切り替える場合は、許可する文ごとに `query` を分けます。入力例の2件とも `shape` だけを同じ別の値に変えると、入力間の比較には合格しますが、登録した文との照合で2件とも違反になります。

期待値は、テスト側でレビュー済みの SQL 文と引数の数から決めます。実際に発行された文から期待値も作ると、意図しない文への変更を検出できません。[Go のテスト](../examples/demo-go-app/sql_bindings_test.go)では、テストに固定した SQL 文の SHA-256 と引数の数を `SQL.登録した文の実行` に渡して、ドライバーで観測した値と照合しています。

`std:security` は渡された記録を検査します。記録自体の正しさ、未記録の検索、セッションの期限、HTML を許可した領域の安全性は確認しません。成功しても、アプリ全体に SQL インジェクションや XSS がないとは断定できません。

次のテストでは、注文 ID を SQL 文に直接書いた場合や、別の ID を引数に渡した場合に、SQLite の検索が成功しても違反が報告されることを確かめます。応答とテキスト表示にはテスト用の記録を使い、委任先への返却やタグを文字として表示する場合は違反にならないことも確認します。

```sh
go test -count=1 -v -run '^TestSecurity' ./profiles ./examples/demo-go-app
```

### Railsの更新と一覧を調べる

1件を同期的に更新する操作と、全行で同じ項目を公開する一覧を対象にします。[入力例](../examples/profiles/rails.json)のように `更新` と `一覧` の両方を記録します。どちらかが欠けると「未確認」になります。片方だけ使うときは、[検査計画](rails.json)から必要な `checks` を選びます。

```sh
bin/j2l audit std:rails --events examples/profiles/rails.json --json
```

| 操作 | テスト側で決める条件 | 実装から記録する値 |
|---|---|---|
| 更新 | `allowedFields` は利用者が更新できる項目名 | `permittedFields` は Strong Parameters を通ったキー、`changedFields` は保存前と `reload` 後で値が変わった項目名 |
| 更新 | 保存に成功した場合だけ成功応答を返す | `saved` は保存の戻り値、`successResponse` は応答が成功か、`validAfter` は再読込後の `valid?` の結果。保存成功後は値が有効で、失敗後は変更がないことも調べる |
| 一覧 | `allowedIds` は閲覧できるレコードの ID、`allowedFields` は返してよい項目名 | `returnedIds` は応答内の全行の ID、`fields` は全行の項目名を重複なく集めた配列 |
| 一覧 | `maxQueries` は一覧の SQL 実行回数の上限 | `queries` は一覧を取得して JSON を返すまでの SQL 実行回数 |

許可範囲はテストの権限表や作成したレコードから決めます。ID はテスト用の空でない文字列にそろえ、本文やメモの値は渡しません。自動更新される `updated_at` などを検査対象から外す場合は、あらかじめ対象の列を決めて差分を取ります。

[Rails のテスト](../examples/demo-rails-app/records_test.rb)では、著者欄に元と同じ値を送っても、本文以外の入力を受け付けると違反になります。一覧は3件を1回の SQL で取得できる例です。ID ごとに取得し直すと4回になり、上限を超えます。回数だけで原因を N+1 と断定することはできません。

この検査で分かるのは記録した入力、保存先、応答の範囲です。ネストした項目を検査するには、入力と許可範囲の両方で同じ形式のパスを記録してください。未実行のコードは検査されません。

### SQL の引数を確かめる

```sh
bin/j2l audit std:sql --events examples/profiles/sql.json --json
```

[入力例](../examples/profiles/sql.json)では同じ検索に2種類の入力を渡しています。各回で引数が1個以上あり、対象の値が引数に含まれたことを確認します。同じ操作の2件目以降は、初回と入力例のラベルが異なり、SQL 文の識別子と引数の数が一致することも調べます。操作ごとに2件以上必要です。SQL 文の構造が変わる検索条件は操作名を分けてください。

[Go](../examples/demo-go-app/sql_bindings_test.go) では SQLite ドライバーに渡る SQL と引数、[Rails](../examples/demo-rails-app/sql_bindings_test.rb) では Active Record の SQL イベントを観測します。どちらも文の SHA-256 を `shape` に使います。入力が実際に異なるか、調べたい値が正しい引数に入っているかは観測側で確認します。

この検査で確認できるのは、記録した呼び出しでの値の渡し方です。`std:text` もテストした表示先だけが対象です。アプリ全体で SQL インジェクションや XSS が起きないことや、[OWASP ASVS](https://owasp.org/www-project-application-security-verification-standard/) の全要件への適合を証明するものではありません。検査する箇所を選ぶ際は OWASP の [SQL の引数化](https://cheatsheetseries.owasp.org/cheatsheets/SQL_Injection_Prevention_Cheat_Sheet.html) と [出力先に応じた XSS 対策](https://cheatsheetseries.owasp.org/cheatsheets/Cross_Site_Scripting_Prevention_Cheat_Sheet.html) も参照してください。

## 検査漏れを CI で見つける

`operation` に固定の操作名を指定した計画は、`--source` で関数名と直接照合できません。例えば `std:rails` の「更新」「一覧」や `std:security` の「SQL」「応答」「テキスト表示」が該当します。関数ごとに検査する場合は、[独自の計画](#自分のアプリに合わせる)に書き出し、`sources` と各条件の `operation` にパスと対応する関数名を指定してください。

すべての `operation` が `*` の標準の計画は、渡されたすべての操作に適用されます。記録のない操作も検査対象に含めるには、次のいずれかを指定します。

- `--require 操作名` を繰り返すと、必須の操作ごとに記録があるか確認できます。
- `--source パス` を繰り返すと、[ソースから抽出した関数](../docs/framework.md#検査漏れを調べる)と照合できます。標準の計画で使う場合、`operation` には同じ場所から実行した `bin/j2l inventory パス` の出力を使います。関数の実行と記録の収集はアプリ側で行います。検査条件を共有する関数が入ったファイルを選んでください。

[CLI テスト](../tests/profiles.sh)では関数を追加して記録を取らなかった場合に「未確認」になることを確かめます。空の記録、項目の欠落、型の不一致も未確認です。違反または未確認があれば終了コード 1、JSON の重複キーや計画の誤りは 2、すべて確認できたときは 0 です。`--json` で各判定を取得できます。

## 自分のアプリに合わせる

```sh
bin/j2l profiles std:response > bin/my-response.json
bin/j2l audit bin/my-response.json --events examples/profiles/response.json
```

出力した JSON の `args` をアプリの記録に合わせて変更できます。特定の操作だけに適用したい場合は `operation` の `*` を操作名に置き換えます。複数の性質を組み合わせる場合は [検証フレームワーク](../framework/README.md)、条件そのものを書く場合は [ライブラリ](../libraries/README.md) を参照してください。

## 中断した操作が再開するか調べる

```sh
echo 'パスワード変更後は連携先へ戻る。' | bin/j2l discover -
bin/j2l audit std:continuation --events examples/profiles/continuation.json
```

テスト側で同じ手続きの前後を対応付け、1回分を1行にまとめます。各ファイルは行を並べた JSON 配列です。期待値は実際の応答から作らず、開始時に記録した目的や業務要件から決めてください。行先や状態には空でない架空の識別子を使います。

| 検査と入力例 | 必要な記録と判定 |
|---|---|
| [std:continuation](../examples/profiles/continuation.json) | 追加手続きの成功後に再開したかを resumed に記録し、実際の行先 actual と予定 expected を照合します。メニューに逸れた場合もその行先を記録します。 |
| [std:completion](../examples/profiles/completion.json) | 開始からの elapsed が0以上で同じ単位の limit 以内、到達状態 state が allowed に含まれるかを確認します。期限時点で未完了なら pending などの状態も記録します。 |
| [std:preservation](../examples/profiles/preservation.json) | 引き継ぐ情報の識別子 before と after が一致するかを確認します。 |
| [std:recovery](../examples/profiles/recovery.json) | 失敗後にやり直せる手続きに使います。復旧先 actual が expected と一致し、canRetry が真である必要があります。 |
| [std:consistency](../examples/profiles/consistency.json) | 同じ前提で異なる経路 left と right を試し、leftResult と rightResult を比較します。 |

これらは渡した行だけを検査します。開始したのに記録自体がない処理や、未実行の経路の完了は判定できません。値が欠けた行は未確認です。
