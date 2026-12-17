# MySQL と PostgreSQL の保存結果を調べる

[集計用の SQL](integrity.sql) を実行すると、注文の行数、異なる注文番号の数、対応する顧客がいる行数が JSON で返ります。`std:integrity` で3つの件数を照合します。注文番号や顧客 ID は検査ツールに渡りません。

## 自分の表で調べる

リポジトリ直下で [CLI をビルド](../../README.md#試し方) し、`integrity.sql` をコピーして表名と列名を合わせます。読み取り専用の接続で次のどちらかを実行します。接続先と認証情報は DB クライアントで設定してください。

```sh
set -o pipefail
mysql -NB < integrity.sql | bin/j2l audit std:integrity --events -
psql -XqAt -v ON_ERROR_STOP=1 -f integrity.sql | bin/j2l audit std:integrity --events -
```

- 注文番号は必須で、表全体で一意とします。`COUNT(DISTINCT ...)` が行数を下回ると、重複または NULL があると分かります。文字列の比較には DB の照合順序が使われます。
- 顧客 ID は必須で、顧客の表では主キーです。左外部結合で注文をすべて残し、顧客の主キーを数えます。参照先が任意の列や、1件の注文に複数の顧客が一致する表には、この条件をそのまま使えません。
- 3つとも 0 なら空の表として通ります。[入力例](../profiles/integrity.json) の件数を1つ省くと「未確認」になります。検査対象は集計時点のデータです。DB に一意制約や外部キーが設定されているかは調べません。

## 一時表で再現する

MySQL 8.4 または PostgreSQL 17 を 127.0.0.1 で起動し、専用の空の DB `j2l_test` と、一時表を作成できるユーザー `j2l` を用意します。業務用の DB には接続しないでください。[CI の起動例](../../.github/workflows/databases.yml) も参照できます。

Bash、jq、対象 DB のクライアントと、ビルド済みの `bin/j2l` を使います。Go 経由では Go 1.22 以上、Rails 経由では Ruby 4.0、Bundler、MySQL クライアントの開発用ライブラリも必要です。次のコマンドはリポジトリ直下で実行してください。

```sh
read -rs -p 'テスト用パスワード ' J2L_DB_PASSWORD
export J2L_DB_PASSWORD
bash examples/database/test.sh mysql direct
bash examples/database/test.sh postgres direct
```

ポートは MySQL が 3306、PostgreSQL が 5432 です。変更した場合は `J2L_DB_PORT` を指定します。接続先ごとにパスワードが違う場合は、実行前に設定し直してください。次の例では全経路を検査します。末尾に `go` または `rails` を付けると経路を選べます。

```sh
(cd examples/demo-rails-app && BUNDLE_WITH=databases bundle install)
bash examples/database/test.sh mysql
bash examples/database/test.sh postgres
unset J2L_DB_PASSWORD
```

| 経路 | 正常な処理 | 違反として検出する処理 |
|---|---|---|
| DB クライアント、Go、Rails | 3件の注文が別々の番号を持ち、各注文に顧客がいる | 1件を別の注文と同じ番号にする。存在しない顧客を指定する |
| 同上 | 2件の追加を取り消すと3件に戻る | 1件目だけをトランザクションの外で保存し、取り消した後も4件残る |
| Go、Rails | 異なる ID を同じ SQL の引数で渡す | 3回目だけ ID を SQL に直接書く。検索は成功するが、引数の数と SQL が変わる |
| Rails | 本文の更新と空の本文の拒否 | [更新項目、保存結果、公開範囲、N+1 の7件](../demo-rails-app/README.md#更新と一覧で起きる誤りを検出する) |

[テスト](test.sh)では、[一時表](setup.sql)に注文番号の一意制約と顧客への外部キーを付けず、誤ったデータを保存できる状態を作ります。ロールバックの検査では `std:atomicity` で集計値を比較します。同じ件数のまま別の行が書き換わる問題は、この集計だけでは分かりません。

SQL の検査では [Go](main.go) の `database/sql` に渡した文と引数、[Rails](rails.rb) の `sql.active_record` に記録された文と引数を使います。`std:sql` に渡すのは入力例の識別子、文のハッシュ、引数の数、目的の ID が引数にあるかどうかです。アプリ全体の SQL インジェクション耐性は証明しません。既存の販売 API は引き続き SQLite を使います。
