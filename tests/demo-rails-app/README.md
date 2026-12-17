# Rails 版チケット販売 API

Rails 8.1、Puma、Active Record、SQLite を使います。[Go 版](../demo-go-app) と同じ購入・キャンセル API を提供し、画面は含みません。[Quint の共通テスト](../replay) がマイグレーション、サーバーの起動、HTTP と DB の検査を行います。

手動で試す場合は Ruby 4.0 と Bundler を用意し、このディレクトリで実行します。

```sh
bundle install
export RAILS_ENV=test
export TICKET_DB="$(mktemp -d)/tickets.sqlite"
bundle exec bin/rails db:migrate
bundle exec ruby server.rb
```

表示されたローカル URL の `/api/orders` を GET すると、残り 3 枚から始まる販売状態を取得できます。購入は `POST /api/orders?qty=1`、キャンセルは `DELETE /api/orders` です。どちらもヘッダーに `Idempotency-Key` で注文 ID を指定し、購入時には `Content-Type: application/json` を付けます。終了は Ctrl+C です。

## 更新と一覧で起きる誤りを検出する

リポジトリ直下で `make build` を実行してから、このディレクトリで次を実行します。

```sh
bundle install
bundle exec ruby records_test.rb
```

[テスト](records_test.rb)は一時的な SQLite に投稿を作り、テスト専用のコントローラーを Rack 経由で呼び出します。外部に公開するルートは追加しません。本文の更新と、空の本文を拒否する場合はどちらも正常です。

同じテストを [MySQL と PostgreSQL](../database/) でも実行できます。追加の DB アダプターは `databases` グループを指定したときだけインストールされます。

以下の変更を一つずつ加え、[std:rails](../../profiles/README.md#railsの更新と一覧を調べる) が該当する条件の違反を報告するかを調べます。

- `permit!` で著者も受け付ける。許可した項目とは別に、DB でメモまで更新する場合も試す。
- `update` が失敗しても成功を返す。または `update_column` で空の本文を保存する。
- 一覧の絞り込みを忘れて他人の投稿を返す。または `as_json` で非公開の項目まで返す。
- 一覧の ID を取得した後に各行を `find` で取り直す。3件で SQL が1回から4回に増える。
