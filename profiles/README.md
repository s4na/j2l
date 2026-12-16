# 標準の検査計画

アプリのテストで集めた記録を、認証、応答、保存結果などの観点から検査します。たとえば「非公開の項目を応答に含めていないか」を調べるには `std:response` を使います。検査計画や日本語の仕様ファイルを自分で書かずに試せます。

## 応答に余分な項目がないか調べる

[準備](../README.md#試し方)を済ませてから、リポジトリ直下で実行してください。

```sh
make build
bin/jpl profiles
bin/jpl audit std:response --require 一覧 --require 詳細 --events examples/profiles/response.json
```

[入力例](../examples/profiles/response.json) は、本文だけを一覧で読める人と、詳細を読めない人の記録です。次は、本文と一緒に本人用のメモを返してしまった例です。

```sh
bin/jpl audit std:response --events - <<'JSON'
[{"operation":"一覧","allowed":true,"present":true,"allowedFields":["body"],"fields":["body","memo"]}]
JSON
```

`出力.閲覧範囲` の違反で終了コード 1 が返ります。テストでは、`allowed` と `allowedFields` を権限表やモデルから決め、`present` と `fields` を実際の応答から取ります。両方を同じ応答から作ると、実装の誤りを見逃します。[Go と Rails の応答を照合する例](../tests/demo-go-app/privacy/privacy.test.mjs)では、モデルが示す閲覧範囲と、アプリが返した一覧・詳細を比較しています。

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
| [std:sql](sql.json)・[入力例](../examples/profiles/sql.json) | 入力例のラベル `sample`、SQL 文の識別子 `shape`、引数の数 `bindings`、調べたい値を引数として渡したかを示す `bound` を使う。下記参照 |
| [std:text](text.json)・[入力例](../examples/profiles/text.json) | 文字列専用の表示先で、元の文字列 `expected` と DOM の `displayed` が一致し、子要素数 `children` が 0 |
| [std:atomicity](atomicity.json)・[入力例](../examples/profiles/atomicity.json) | `success` が真なら `after` が `expected` と、偽なら `before` と一致する。3つの状態は整数の写像で、比較する項目をすべて含める |
| [std:concurrency](concurrency.json)・[入力例](../examples/profiles/concurrency.json) | 追加だけを行う区間で、2件以上の要求 ID `attempts`、新規受理した ID `accepted`、新規保存した ID `committed` を配列で渡す。受理と保存の ID が重複なく一致し、件数が `before` から保存件数分だけ増えて `after` になる |
| [std:retry](retry.json)・[入力例](../examples/profiles/retry.json) | 同じ要求を再送しても初回と再送後の整数値 `first` と `retry` が一致し、処理の確定回数 `commits` が 1 |

### SQL の引数を確かめる

```sh
bin/jpl audit std:sql --events examples/profiles/sql.json --json
```

[入力例](../examples/profiles/sql.json)では同じ検索に2種類の入力を渡しています。各回で引数が1個以上あり、対象の値が引数に含まれたことを確認します。同じ操作の2件目以降は、初回と入力例のラベルが異なり、SQL 文の識別子と引数の数が一致することも調べます。操作ごとに2件以上必要です。SQL 文の構造が変わる検索条件は操作名を分けてください。

[Go](../tests/demo-go-app/sql_bindings_test.go) では SQLite ドライバーに渡る SQL と引数、[Rails](../tests/demo-rails-app/sql_bindings_test.rb) では Active Record の SQL イベントを観測します。どちらも文の SHA-256 を `shape` に使います。入力が実際に異なるか、調べたい値が正しい引数に入っているかは観測側で確認します。

この検査で確認できるのは、記録した呼び出しでの値の渡し方です。`std:text` もテストした表示先だけが対象です。アプリ全体で SQL インジェクションや XSS が起きないことや、[OWASP ASVS](https://owasp.org/www-project-application-security-verification-standard/) の全要件への適合を証明するものではありません。検査する箇所を選ぶ際は OWASP の [SQL の引数化](https://cheatsheetseries.owasp.org/cheatsheets/SQL_Injection_Prevention_Cheat_Sheet.html) と [出力先に応じた XSS 対策](https://cheatsheetseries.owasp.org/cheatsheets/Cross_Site_Scripting_Prevention_Cheat_Sheet.html) も参照してください。

## 検査漏れを CI で見つける

標準の計画は、渡されたすべての操作に適用されます。記録のない操作も検査対象に含めるには、次のいずれかを指定します。

- `--require 操作名` を繰り返すと、必須の操作ごとに記録があるか確認できます。
- `--source パス` を繰り返すと、[ソースから抽出した関数](../docs/framework.md#検査漏れを調べる)と照合できます。標準の計画で使う場合、`operation` には同じ場所から実行した `bin/jpl inventory パス` の出力を使います。関数の実行と記録の収集はアプリ側で行います。検査条件を共有する関数が入ったファイルを選んでください。

[CLI テスト](../tests/profiles.sh)では関数を追加して記録を取らなかった場合に「未確認」になることを確かめます。空の記録、項目の欠落、型の不一致も未確認です。違反または未確認があれば終了コード 1、JSON の重複キーや計画の誤りは 2、すべて確認できたときは 0 です。`--json` で各判定を取得できます。

## 自分のアプリに合わせる

```sh
bin/jpl profiles std:response > bin/my-response.json
bin/jpl audit bin/my-response.json --events examples/profiles/response.json
```

出力した JSON の `args` をアプリの記録に合わせて変更できます。特定の操作だけに適用したい場合は `operation` の `*` を操作名に置き換えます。複数の性質を組み合わせる場合は [検証フレームワーク](../framework/README.md)、条件そのものを書く場合は [ライブラリ](../libraries/README.md) を参照してください。
