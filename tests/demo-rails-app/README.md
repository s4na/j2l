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
