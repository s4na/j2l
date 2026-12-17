# j2l - japanese2lean

japanese2lean は、日本語で書いた業務仕様を Lean で数学的に検証できるツールです。

初めての方は [はじめての j2l](https://s4na.github.io/j2l/) で、[雨の日の傘](https://s4na.github.io/j2l/#/intro)や[アイスの置き配](https://s4na.github.io/j2l/#/guarantee)を例に、日本語の仕様、コマンド、実行結果を順に読めます。後半ではネットスーパーで注文中に通信が切れたとき、抽象 Lean で定めた目的、具体 Lean で証明したこと、Go と Rails の画面と DB で確認したことを区別します。[手元で試す手順](examples/guide/)も掲載しています。[j2l でできることと限界](https://s4na.github.io/j2l/#/scope) から目的別に記事を探せます。

決まった文法で前提と保証したい条件を書くと、その前提のもとで条件が必ず成り立つかを Lean が検証します。検証結果と具体例は HTML で共有できます。実装のテストで集めた記録から、権限のない項目の返却、再送による二重登録、ロールバック後の書き残しも調べられます。

## このリポジトリにあるもの

| やりたいこと | 最初に見る場所 |
|---|---|
| ユーザーストーリーから証明と E2E の関係を知る | [購入の再開を追う設計図](docs/architecture.md) |
| 反例と証明の違いを知る | [雨と傘、ペンギン、Rails のパスワード再設定の例](#使用例) |
| ユーザーストーリーを検証する | [購入の再開](examples/purchase-story/)で、目的を満たす条件をLeanで証明し、Go・Railsの画面とDBの実測を `j2l story` で照合する |
| 業務要件から検査項目を探す | [discover の使い方](profiles/README.md#業務要件から検査項目を探す)で、確認したいルールを質問に答えて選ぶ |
| 日本語で仕様を書いて試す | [計算の例](examples/チケット購入.j2l) と [購入やキャンセルを繰り返す状態モデル](examples/systems/) |
| 操作を誤って変えたときに保証が見逃す例を探す | [ミューテーションテスト](docs/mutate.md)を `bin/j2l mutate examples/チケット購入.j2l` で試す |
| Ruby の実装を変更したときに対応漏れを調べる | [構造カバレッジ](docs/coverage.md#ruby-の構造カバレッジを-ci-で調べる)でメソッド・分岐・代入・呼び出しを毎回集計する |
| 実装とモデルの対応漏れを調べる | [coverage の使い方](docs/coverage.md)で要件ごとの対応と、一覧から漏れた操作を確認する。[j2l-model-coverage](.agents/skills/j2l-model-coverage/README.md) で実装と要件を別々に読み、対応表を作る |
| 状態モデルの変更をどの条件が検出できるか調べる | [assess の使い方](docs/assess.md)で検出率と未検出の操作列を確認する |
| 仕様と実装が同じ誤りを含む場合を調べる | [二重課金を見逃す例と、別の担当が作った期待値による検出](docs/independent.md) |
| サブスクの二重課金や商品の過剰販売を検出する | [正常な処理と誤った実装を照合する例](docs/runtime.md#サブスクの更新と商品の購入) |
| 日本語の操作名・入力名を英語の関数名・引数名に対応づける | [対応表の使い方](docs/runtime.md#名前の対応表)と[Go・TypeScript 共通の JSON](examples/payment.names.json) |
| 更新手順を書かずに業務上の制約を検査する | [予約の例](examples/framework/予約.j2llib)で、残席数と注文を取り消せる人の条件を宣言する |
| SQL、閲覧権限、画面表示をまとめて検査する | [std:security](profiles/README.md#sqlと応答と画面表示をまとめて調べる) でテストの実行記録を照合する |
| Rails の更新と一覧を検査する | [std:rails](profiles/README.md#railsの更新と一覧を調べる) で入力項目、保存結果、公開範囲、SQL の実行回数を照合する |
| MySQL と PostgreSQL で保存結果を検査する | [SQL、Go、Rails から実行する例](examples/database/)で、注文番号の重複、参照先の欠落、ロールバック後の書き残しを検出する |
| 利用者の権限で返す項目を変える | [カードの管理用メモ](examples/field-visibility/)で、`std:response` と `std:privacy` を使い、余分な項目とタイトルに混じったメモを検出する |
| Web アプリのテスト結果を検査する | [標準の検査計画](profiles/README.md) から目的に合うものを選ぶ。[実行記録の例](examples/profiles/) で試せる |
| 認証や一括更新などの条件を使う | [性質のライブラリ](libraries/README.md) で条件を選び、アプリ固有のルールを追加する |
| 仕様と実装を照合する | [japanese2lean の使い方](examples/)で標準の検査計画を試し、[検証フレームワーク](framework/README.md)でアプリの項目名に合わせる |
| アプリで動きを確かめる | [Go と Solid のデモ](examples/demo-go-app/)、[Rails のデモ](examples/demo-rails-app/)、[Quint の操作列を再生するテスト](examples/replay/) |
| 実行していない操作列も検証する | [refine の使い方](docs/refinement.md) で、実装の遷移表と仕様が各手で一致する条件を確認する |
| HTTP 応答に余計な項目が混じっていないか調べる | [refine-http の使い方](docs/http.md) で、リクエスト、応答、DB の変化を一緒に照合する |
| 実際の Rails アプリで試す | [37signals の Fizzy を使う結合テスト](tests/fizzy/) で、ボードの共有と解除、カードの完了と再開、ロールバックを確認する |
| 外部ツールや言語と連携する | [アダプター](adapters/) で Go、TypeScript、Ruby のソース解析や Terraform の変更計画、[Quint](adapters/quint/) を扱う |
| 検証の仕組みを読む | [CLI](cmd/j2l/)、[性質の型検査と評価](kernel/)、[Lean による証明と状態探索](Japanese2Lean/) |
| 開発に参加する | [作業ルール](AGENTS.md)、[日本語の仕様を推敲するスキル](.agents/skills/j2l-japanese-writing/README.md)、[開発計画](docs/roadmap.md) |

## 使用例

[試し方](#試し方)に従ってリポジトリの直下で `make build` を実行してください。最初の2例は反例が見つかるため、終了コードは 1 です。

### 1. ☂️ 傘をさしていたら、雨がふっている？

「雨がふっていたら、傘をさす」と約束しました。では、傘をさしている人を見たら、雨がふっていると言えるでしょうか？

[雨と傘](examples/intro/雨と傘.j2l)では、約束を「前提」に、確かめたいことを「保証」に書きます。

```text
仕様「雨と傘」

  入力
    雨がふっている は 真偽値
    傘をさしている は 真偽値

  前提
    雨がふっているならば、傘をさしている

  保証
    傘をさしているならば、雨がふっている
```

```sh
bin/j2l check examples/intro/雨と傘.j2l
```

```text
雨と傘　反例あり
  11行目　反例あり　傘をさしているならば、雨がふっている
    雨がふっている = 偽、傘をさしている = 真
```

晴れた日に日傘をさしていても、約束は守っています。こんなふうに、前提を満たしても保証が成り立たない例を**反例**といいます。

### 2. 🐧 羽があれば、みんな空を飛べる？

今度は、[ペンギン](examples/intro/ペンギン.j2l)について知っていることと、鳥に共通するルールを組み合わせてみましょう。

```text
仕様「ペンギン」

  事実
    ペンギン は 鳥 である
    ペンギン は 空を飛べない

  規則
    鳥 には 羽がある

  保証
    羽があるもの は 空を飛べる
```

```sh
bin/j2l check examples/intro/ペンギン.j2l
```

```text
ペンギン　反例あり
  11行目　反例あり　羽があるもの は 空を飛べる
    鳥である = 真、空を飛べる = 偽、羽がある = 真
```

🐧「ぼく、羽があるけど飛べないよ？」

「ペンギンは鳥」と「鳥には羽がある」を組み合わせると、ペンギンにも羽があるとわかります。だから、ペンギンが反例になります。

もう一つ試すなら、[空と海は同じもの？](examples/README.md#-空と海は同じもの) もどうぞ。

### 3. 🔑 Rails でパスワードを変更したら、前の再設定リンクは使えなくなる？

ログイン中にパスワードの再設定メールを取り寄せました。メールのリンクを使わずに、ログインしたままパスワードを変更します。さっきのメールにあるリンクを開くと、もう一度パスワードを変えられるでしょうか？

このアプリでは、パスワードを変更したら、それまでに発行したリンクを無効にするのがルールです。

[Rails の実装](examples/rails-password/app.rb)、[日本語の仕様](examples/rails-password/パスワード認証.j2l)、[テスト](examples/rails-password/app_test.rb)を同じディレクトリに置いています。Ruby 4.0 と Bundler に加え、[試し方](#試し方)にあるビルド環境を使います。初回は Bundler が不足している gem をインストールします。DB はメモリ上の SQLite で、再設定メールはテスト用の受信箱に届きます。外部にメールは送りません。

```sh
make build
ruby examples/rails-password/app_test.rb
```

修正前のモデルはパスワードだけを更新するため、再設定リンクが残ります。修正後は同じ更新でリンクの照合に使う値も消します。

```diff
 def change!(value)
-  update!(password: value)
+  update!(password: value, link_digest: nil)
 end
```

日本語の仕様では、この操作を次のように書いています。パスワードは A と B の2種類で、それぞれ 0 と 1 で表します。ログイン中なら A と B を切り替え、リンクを無効にします。ログインしていないときはどちらも変えません。

```text
操作「パスワードを変更する」
  更新 パスワード = もし ログイン中 = 1 なら 1 - パスワード それ以外 パスワード
  更新 リンクが有効 = もし ログイン中 = 1 なら 0 それ以外 リンクが有効
```

実行結果

```text
修正前　不一致　Aでログイン → 再設定メールを送る → パスワードを変更する
修正後　条件付きで証明済み（8状態、48遷移）
```

修正前は、パスワードを変更した時点でリンクがまだ有効なので、仕様と食い違います。修正後は、変更前のリンクや一度使ったリンクから再設定を試みると、Rails がどちらも拒否します。

テストではコントローラーにリクエストを送り、モデルに保存された値、セッション、ERB が出力した本人用メモと再設定フォームを調べます。各状態で A と B のログイン、ログアウト、メール発行、通常の変更、最後のリンクによる再設定の6操作を試し、結果を遷移表にまとめます。

[`j2l refine`](docs/refinement.md) は、**遷移表がアプリの動きを正しく表しているという条件で**、これらの操作をどんな順序で何回繰り返しても仕様と一致することを証明します。対象は利用者1人、ブラウザ1つ、最後に発行したリンク1件です。同時操作、リンクの有効期限、暗号の強度は検証に含めていません。

## 試し方

[Lean と Lake](https://lean-lang.org/install/) と Go 1.22 以上、make を使います。Lean のバージョンは `lean-toolchain` で指定しています。`make test` には、SQLite デモ用の CGO と C コンパイラー、管理用メモの例で使う jq も必要です。検証時にも `lean` コマンドが必要です。リポジトリの直下で実行してください。

```sh
make build
bin/j2l --help
bin/j2l explore --help
bin/j2l check examples/チケット購入.j2l
bin/j2l html examples/チケット購入.j2l > ticket.html
make test
```

ブラウザで `ticket.html` を開くと、入力条件、操作、保証ごとの判定、具体例、Lean の検証式を確認できます。

### 旧版からの移行

状態モデルは `systems/` から `examples/systems/` に移りました。デモと関連テストも `tests/` から `examples/` に移りました。スクリプトで `demo-go-app`、`demo-rails-app`、`replay`、`database` を参照している場合は、パスの先頭を更新してください。

プロジェクト名 japanese2lean に合わせて、略称を `jpl` から `j2l` に統一しました。旧名のコマンドはビルドされません。`make build` を実行し、スクリプトや CI も更新してください。

- 仕様ファイルの拡張子を `.jpl` から `.j2l` に、ライブラリの拡張子を `.jpllib` から `.j2llib` に変更します。仕様の `読込` と JSON の `imports`、`model` でも参照先を更新します。
- たとえば、`bin/jpl check examples/チケット購入.jpl` は `bin/j2l check examples/チケット購入.j2l` に書き換えます。
- 環境変数の接頭辞は `JPL_` から `J2L_` に、Lean の名前空間は `Jpl` から `J2l` に変更します。[データベースの結合テスト](examples/database/README.md)を実行する場合は、テスト用のユーザー名とデータベース名も確認してください。

## 業務上の制約を宣言する

[予約の例](examples/framework/予約.j2llib)では、チケットの販売枚数と残席数の関係を定義します。購入やキャンセルの手順は省けます。

```text
ライブラリ 予約
読込 std:stdlib/base

概念 チケット
  属性 定員 整数
  属性 販売枚数 整数
  属性 残席数 整数
  適用 基本.上限(販売枚数, 定員)
  制約 残席数 >= 0
  制約 販売枚数 + 残席数 == 定員
```

```sh
bin/j2l audit examples/framework/予約.j2llib --events examples/framework/reservations.json
bin/j2l audit examples/framework/reservation-model.json
```

1行目では、[実行記録](examples/framework/reservations.json)の販売枚数が2枚、定員が3枚なので、残席数を2枚に変えると違反になります。2行目では、同じ制約が[販売モデル](examples/systems/販売.j2l)の不変条件として Lean で検証されます。[概念の書き方と検証範囲](docs/framework.md#概念と制約を書く)も参照してください。

条件付きの制約は `Aならば、B` と書きます。例えば `制約 取り消しを許可ならば、操作者 == 購入者` は、購入者以外に取り消しを許可したときに違反になります。

## Web アプリの記録を検査する

`std:security` では、登録した SQL 文と引数、保護された応答の閲覧権限と返却項目、画面上のテキストをまとめて調べます。返却項目だけを調べる場合は `std:response` を使えます。

```sh
bin/j2l profiles
bin/j2l audit std:security --events examples/profiles/security.json
bin/j2l audit std:rails --events examples/profiles/rails.json
bin/j2l audit std:response --events examples/profiles/response.json --require 一覧 --require 詳細
```

[入力例](examples/profiles/response.json) の先頭で、返却項目 `fields` に `"memo"` を足すと違反です。詳細の記録を丸ごと削ると未確認になります。いずれも終了コードは 1 です。

[標準の検査計画](profiles/README.md) は CLI に組み込まれています。自分のアプリで使うときは、テストから実際の応答、SQL の引数、保存結果などを取得して渡します。検査できる範囲は記録した操作と項目に限られます。

同じ対象に続けて操作するときは、[更新履歴の検査](profiles/README.md#更新と再送を追う)を使えます。たとえばカードの完了時には履歴が残っていても、再開する直前に消えていたら、`std:history` は2つの操作の間で状態が変わったことを報告します。

```sh
bin/j2l audit std:history --events examples/profiles/history.json --json
```

[Fizzy の結合テスト](tests/fizzy/)では、[日本語で書いたカードの仕様](tests/fizzy/cards.j2l)から操作列を生成し、Rails の応答と SQLite の保存結果を照合します。Fizzy は検証時だけ一時ディレクトリに取得します。Lean で証明するのはモデルの性質です。アプリについて確認できるのは、実際に試した操作と記録した項目です。

## 共通の性質を使う

[検証フレームワークと性質のライブラリ](docs/framework.md) を使うと、認証、アクセス制御、一括更新などの条件を複数のアプリで共有できます。たとえば、ログアウト後の編集許可をモデルで検証し、実行記録では失効時刻と利用者も調べられます。

```sh
bin/j2l libraries
bin/j2l audit examples/framework/web-model.json
bin/j2l audit examples/framework/history.json --events examples/framework/history-events.json
bin/j2l audit examples/framework/cloud.json --terraform examples/framework/cloud-plan.json
```

モデルの証明、実行記録との照合、変更計画の検査は別々に判定します。検査対象に記録がないときは「未確認」として CI を失敗させます。

### 既存の実行記録を使うときの注意点

- `std:atomicity` で `before`、`after`、`expected` がすべて空の写像なら違反になります。件数が 0 のときも `{"件数":0}` のように観測した値を記録してください。
- `std:retry` で同じ操作の記録に `requestId` を1件でも含めると、全件に ID が必要です。ID を記録していない場合は従来どおり1件ずつ検査します。
- Ruby の分岐、代入、呼び出しの位置は [inventory --ruby-sites](docs/framework.md#ruby-のメソッド内の確認箇所を探す) で列挙できます。
- Ruby で同じファイルに同名のメソッド定義が複数あるときは、[操作名の末尾に行と列](docs/framework.md)が付きます。以前の操作名を指定している場合は `bin/j2l inventory` の結果と照合してください。

### 販売とクラウドの検査計画を移行する

通貨や返金の規則、環境タグや TTL の基準はアプリごとに決まるため、標準ライブラリから利用例へ移しました。既存の計画では [sales.j2llib](examples/framework/sales.j2llib) または [cloud.j2llib](examples/framework/cloud.j2llib) を読み込み元と同じディレクトリに置き、`imports` や `読込` の `std:commerce/sales` を `sales.j2llib`、`std:infrastructure/cloud` を `cloud.j2llib` に変更してください。性質の名前と引数はそのまま使えます。

## 利用の流れ

一度の計算を確認するときは `仕様`、購入やキャンセルを繰り返した後の状態を確認するときは `システム` を書きます。まず `check` で仕様を検証し、その後で実装を動かして結果を照合します。

```mermaid
sequenceDiagram
    actor User as 仕様を書く人
    participant CLI as j2l
    participant Engine as Lean 共通エンジン
    participant Q as Quint
    participant Test as 各言語のテスト
    participant App as 対象アプリ
    opt 実装を照合する
        User->>CLI: profiles で標準の検査計画を選ぶか、独自の計画を指定
        Test->>App: 対象の操作を実行
        App-->>Test: 応答・保存結果・表示
        Test->>CLI: audit に実行記録を渡す
        CLI-->>User: 照合結果と未確認の操作
    end
    opt 操作列と保存結果を照合する
        User->>CLI: induct で不変条件と事後条件の証明を依頼
        CLI->>Engine: 初期状態と各遷移を帰納法で検証
        Engine-->>User: 証明済みまたは未証明
        Test->>App: 対象の操作列を実行
        App-->>Test: 各操作後の状態
        Test->>CLI: replay にモデルと実行記録を渡す
        CLI->>Engine: 操作ごとに状態を計算して実測値と比較
        Engine-->>Test: 一致、最初の不一致、またはエラー
    end
    opt 実装から遷移表を作れる場合
        opt Fizzy の検証
            Test->>Engine: Ruby から取り出した命令列と遷移表を渡す
            Engine-->>Test: 関連のキャッシュを考慮して全行を照合
        end
        Test->>CLI: refine にモデルと実装の遷移表を渡す
        CLI->>Engine: 全状態の各操作と任意の件数について照合
        Engine-->>Test: 条件付きで証明済み、不一致、未証明、またはエラー
        Test->>App: 表の各遷移を実行
        App-->>Test: 応答と保存結果を表と照合
    end
    opt HTTP の入出力を照合する
        Test->>App: 状態と操作の組ごとにリクエストを送る
        App-->>Test: HTTP 応答と保存結果
        Test->>CLI: refine-http に仕様と全組の記録を渡す
        CLI->>Engine: 入出力の全項目と DB の変化を照合
        Engine-->>Test: 一致、不一致の項目、またはエラー
    end
    opt モデルに性質を追加する
        User->>CLI: .j2llib とモデル用の計画を指定
        CLI-->>User: expand で条件を追加した .j2l を出力
    end
    User->>CLI: .j2l を作成して fmt と lint
    CLI->>Engine: 構文・名前・型を検査
    Engine-->>User: 診断結果を CLI で表示
    User->>CLI: check で保証を検証
    CLI->>Engine: 反例を探索し、命題を証明
    alt 反例あり、未証明、探索未完了
        Engine-->>User: 入力や操作列、未確認の理由を表示
        User->>User: 前提と保証を見直す
    else 検証に成功
        opt システムを別の検査器でも調べる
            User->>CLI: verify で検査器を選択
            CLI->>Engine: 同じ入力を再検証し Quint に変換
            CLI->>Q: 生成したモデルを検査
            Q-->>User: 検査器ごとの結果を CLI で表示
        end
        opt 販売モデルをデモで再生する
            User->>Test: bash examples/replay/test.sh
            Test->>CLI: 販売モデルを検証して書き出す
            Test->>Q: TLC で検査後、Quint で操作列を生成
            Q-->>Test: 操作名と各ステップの期待状態
            loop Go 版と Rails 版に同じ操作列を送る
                Test->>App: HTTP で購入・キャンセル、SQLite で障害を注入
                App-->>Test: HTTP 応答と保存した状態
                Test->>Test: 操作ごとに在庫と注文を照合
            end
        end
        User->>Test: make test またはデモの npm test
        Test->>CLI: cases または explore
        CLI->>Engine: 対象の仕様を再検証
        Engine-->>Test: CLI 経由で入力・操作列と期待値を JSON で返す
        loop ケースごと
            Test->>App: 関数呼び出し、ブラウザ操作、DB 更新
            App-->>Test: 戻り値、画面、保存した状態
            Test->>Test: 期待値と実測値を照合
        end
        Test-->>User: 一致した件数または失敗したケースを報告
    end
```

例えば「購入後に売り越さない」を調べる場合は、[販売モデル](examples/systems/販売.j2l) を開いて初期在庫と不変条件を確認します。次のコマンドでモデルを検証し、最後に実際の SQLite に対して同じ操作列を実行できます。

```sh
make build
bin/j2l fmt -check examples/systems/販売.j2l
bin/j2l lint examples/systems/販売.j2l
bin/j2l check examples/systems/販売.j2l
bin/j2l explore examples/systems/販売.j2l
go test -count=1 -v ./examples/demo-go-app -run TestReplay
```

## アーキテクチャ

```mermaid
flowchart TB
    File["日本語の .j2l"] --> CLI["bin/j2l ・ Go CLI"]
    Lib["libraries ・ 共通の性質"] --> Kernel["kernel ・ 型検査と性質の合成"]
    Kernel --> FW["framework ・ 操作と性質の対応付け"]
    Examples["examples ・ アプリ固有の性質"] --> Kernel
    Profiles["profiles ・ 標準の検査計画"] --> FW
    Plan["独自の検査計画 JSON"] --> FW
    Source["関数一覧・実行記録・Terraform の変更計画"] --> FW
    FW -->|"expand ・ 条件を追加"| File
    FW --> Audit["audit ・ 照合結果と未確認の操作"]
    FW --> Guard["Guard ・ 保存直前の検査"]
    CLI -->|"検査・証明"| Core["bin/j2l-core ・ Main.lean"]
    CLI --> Format["Go ・ 整形と重複検査"]
    subgraph LeanCore["共通エンジン"]
        Core --> HTTP["Http ・ 入出力と状態遷移の照合"]
        Core --> Parser["Parser / Model ・ 型付きの式"]
        Parser --> Spec["仕様 ・ Verifier"]
        Parser --> Machine["システム ・ Machine / Explore"]
        Spec -->|"保証ごとの命題"| Lean["Lean 4 ・ omega"]
        Machine -->|"到達可能性の帰納法と事後条件"| Lean
        Machine --> Refine["Refinement ・ 各手の一致と任意の有限操作列の証明"]
        Machine --> Graph["幅優先探索・循環検査"]
        Spec --> Html["HTML レポート"]
        Spec --> Cases["cases ・ 入力と期待値"]
        Graph --> Paths["explore ・ 操作列と期待状態"]
    end
    Contract["HTTP の仕様と実行記録"] -->|"refine-http"| CLI
    Implementation["実装のソース"] --> Extract["アプリごとの構文解析"]
    Extract -->|"遷移表"| Refine
    Extract -->|"Fizzy の命令列と遷移表"| Assoc["AssociationTable ・ 関連と履歴を照合"]
    Machine --> Export["Quint.lean ・ .qnt の生成"]
    Export --> Quint["Quint CLI"]
    Quint --> TLC["TLC ・ 到達状態の列挙"]
    Quint --> Apalache["Apalache ・ 有界検査"]
    Quint --> Veil["Veil ・ Lean でモデル検査"]
    Cases --> Go["adapters/goimpl"]
    Cases --> TS["adapters/typescript"]
    Go --> Func["実際の Go / TS 関数"]
    TS --> Func
    TS --> Browser["Playwright ・ Chrome と Solid"]
    Paths --> Replay["Go ・ TestReplay"]
    Quint --> ITF["操作名と状態の列 ・ ITF"]
    ITF --> Harness["examples/replay ・ HTTP と DB の照合"]
    Harness --> API
    Harness --> Rails["デモの Rails API ・ Active Record"]
    Rails --> RailsDB[(SQLite)]
    Browser --> API["デモの Go HTTP API"]
    API --> Tx["在庫と注文の更新処理"]
    Replay --> Tx
    Tx --> DB[(SQLite)]
```

| 変更したい箇所 | 最初に読むファイル |
|---|---|
| コマンド、整形、検査 | [Go CLI](cmd/j2l/main.go)、[Lean の入口](Main.lean) |
| 日本語の式と型、評価 | [Parser](Japanese2Lean/Parser.lean)、[Model](Japanese2Lean/Model.lean)、[条件式の証明](Japanese2Lean/Semantics.lean) |
| 単独の仕様の証明、具体例 | [Verifier](Japanese2Lean/Verifier.lean)、[Cases](Japanese2Lean/Cases.lean) |
| 状態遷移と帰納法、反例と活性 | [Machine](Japanese2Lean/Machine.lean)、[Explore](Japanese2Lean/Explore.lean) |
| HTTP の照合 | [入力形式](Japanese2Lean/HttpCommand.lean)、[入れ子の項目](Japanese2Lean/HttpShape.lean)、[操作列の証明](Japanese2Lean/Http.lean) |
| 実装との照合 | [Go](adapters/goimpl)、[TypeScript](adapters/typescript)、[SQLite](examples/demo-go-app/main_test.go)、[ブラウザ](examples/demo-go-app/e2e.test.ts) |

## Lean と Quint で同じモデルを検証する

`システム` で始まる仕様には、通常の `check` に加えて Quint を使えます。例えば、購入確定時の減算と取り消し時の在庫維持を [販売モデル](examples/systems/販売.j2l) 一つに書き、異なる検証手法で調べられます。

```sh
make build
(cd adapters/quint && npm ci --ignore-scripts)
bash adapters/quint/setup.sh
bin/j2l verify examples/systems/販売.j2l tlc
bin/j2l verify examples/systems/再試行.j2l veil
bin/j2l verify examples/systems/販売.j2l all
```

GitHub Actions と同じ環境で試すには Node.js 24、npm、JDK 21、Git、elan を使います。TLC と Apalache の初回セットアップには Bash、curl、shasum、tar が必要です。Veil は初回に専用の Lean と依存パッケージを取得してビルドします。通常の `check` には Quint も Java も必要ありません。

| コマンド | 何を確認するか |
|---|---|
| `check` | 既存の到達状態探索と Lean の帰納的証明 |
| `verify ファイル tlc` | `check` の後で TLC により到達状態と遷移を列挙し、時間に関する条件も検査 |
| `verify ファイル apalache` | `check` の後で Apalache により最大 10 ステップまでの不変条件と事後条件を記号的に検査 |
| `verify ファイル veil` | `check` の後で Quint 公式の Lean 連携を使い、Veil のモデル検査器で安全性と時間に関する条件を検査 |
| `verify ファイル all` | `check`、TLC、Apalache、Veil の順に実行。最後の引数を省略した場合も同じ |

検証に失敗した時点で停止します。終了コードは成功が 0、反例・未証明などが 1、構文エラーやツールの実行失敗が 2 です。既存の `check` が探索上限に達した場合も `verify` は止まります。Quint 側だけで調査するには `bin/j2l quint examples/systems/販売.j2l > j2l.qnt` でモデルを書き出せます。[変換規則と反例テスト](adapters/quint/README.md) も参照してください。

## 複数の操作にまたがる保証

```text
システム「販売」
  初期 在庫 = 3
  初期 販売済 = 0
  不変 在庫 は 0以上
  不変 在庫 + 販売済 = 3

  トランザクション「購入」
    前提 在庫 は 1以上
    更新 在庫 = 在庫 - 1
    更新 販売済 = 販売済 + 1
    確定後 在庫 = 変更前.在庫 - 1
    ロールバック後 販売済 = 変更前.販売済
```

- `初期` で整数の状態を宣言し、`不変` に初期状態とすべての操作後に成立すべき条件を書きます。Lean は到達可能な状態を帰納的に定義し、初期状態と各遷移について証明します。
- `操作「名前」` は前提を満たすときに実行できます。すべての `更新` の右辺は変更前の状態で評価します。指定しない項目はそのまま残ります。
- `トランザクション` には更新をまとめて確定する遷移と、元の状態に戻る遷移があります。`確定後` と `ロールバック後` では `変更前.在庫` と `在庫` を比較できます。ロールバックはモデルの規則です。実際の DB の挙動は SQL エラーを起こすテストで別途確認します。
- [再試行モデル](examples/systems/再試行.j2l) の `常にいずれ 応答済 = 1` は、どの到達状態からも全経路で現在または将来に応答済みになることを要求します。条件を満たさずに循環する経路を探索し、停止状態は同じ状態に留まるものと扱います。再試行がいつか必ず成功するという公平性は仮定しません。
- `explore` は各到達状態への最短経路の一つに、次の遷移を一つ加えた操作列を出力します。`state` の値は初期宣言順です。販売モデルでは在庫、販売済みの順に並び、4 状態から 12 遷移を検査できます。
- `check` と `explore` は 512 状態を超えると探索未完了、実行できる状態がない操作は到達不能として終了コード 1 を返します。現時点で `html`、`cases`、`mutate` は単独の仕様専用です。

並行実行を調べるには、他の処理が割り込める箇所で操作を区切ります。`bin/j2l check tests/models/race.j2l` は意図的に失敗する例です。在庫確認と確定を分けたため、A と B がそれぞれ確認してから両方が確定する順序で売り越します。実装のスレッドを自動的に列挙する機能はありません。

### 操作の回数に上限を置かずに証明する

[カードの履歴モデル](tests/fizzy/history.j2l)では、完了と再開を繰り返すたびに履歴が増えます。状態の数に上限がないので、`check` は512状態を超えると探索を打ち切ります。`induct` は初期状態で条件が成立し、どの操作でも条件が保たれることを帰納法で証明します。

```sh
bin/j2l induct tests/fizzy/history.j2l
```

この例では、完了履歴と再開履歴の件数の差が未完了なら0、完了なら1になります。完了済みのカードを再び完了にしても履歴は増えず、取り消した操作は状態と履歴を変えません。証明の対象はモデルの前提を満たす任意の長さの有限の操作列です。

`induct` は各操作に到達できるかを調べません。前提が常に偽なら、その操作の事後条件は自動的に成立します。`常にいずれ` を含むモデルには使えません。証明に成功すると終了コードは0、未証明なら1、未対応の仕様や実行エラーなら2です。未証明の原因には、不変条件が弱くて帰納法を使えない場合もあります。

### 実装から取得した記録を Lean で照合する

`replay` は初期状態から操作を順に適用し、モデルから求めた値と実測値を比べます。たとえば、チケットを1枚購入してから次の購入を取り消したときの記録を照合できます。

```sh
cat > bin/trace.json <<'JSON'
{
  "initial": {"在庫":3, "販売済":0},
  "steps": [
    {"operation":"購入", "after":{"在庫":2, "販売済":1}},
    {"operation":"購入（取消）", "after":{"在庫":2, "販売済":1}}
  ]
}
JSON
bin/j2l replay examples/systems/販売.j2l bin/trace.json
```

`initial` と各操作後の `after` には、すべての状態変数を名前と整数値の組で記録します。少なくとも1件の操作が必要です。取り消すときは操作名に `（取消）` を付けます。

- 一致すると終了コードは0です。記録した操作列に限った判定です。
- 不一致や操作の前提違反は1です。最初に不一致が起きた操作の番号と、値が異なる項目、期待値、実測値を JSON で返します。前提違反の場合は該当する条件の行番号を返します。初期状態は0手目です。
- 記録の欠落、未定義の操作、モデル自体の不変条件・事後条件の違反などは2です。モデルの証明は `check` または `induct` で先に行ってください。

[照合処理の定理 `replay_iff`](Japanese2Lean/Replay.lean) は、Lean の照合が成功することと、読み込めた記録がモデルの初期状態、前提、同時更新、事後条件、不変条件を満たすことが同値だと示します。日本語の解釈、パーサー、証明用コードの生成、アプリからの記録の取り方まで正しいことは証明していません。[エンジンの検査](tests/engine-soundness.sh)と[Fizzy での比較](tests/fizzy/README.md)も参照してください。

### 実行していない操作列を検証する

`bin/j2l refine MODEL MACHINE.json` は、実装の遷移表と仕様を照合します。表が実装を正しく表すという条件のもとで、どの操作を何回繰り返しても、各操作の直後に仕様が定めた値と一致することを証明します。[入力例と判定の読み方](docs/refinement.md) を参照してください。

[Fizzy の検証](tests/fizzy/README.md) では、Ruby の構文からカードの操作を命令列と遷移表の2通りで取り出します。[Lean の検査器](Japanese2Lean/AssociationTable.lean) は、関連を削除しても同じリクエスト内に参照が残る動きを含め、命令列と表が各手で一致するかを調べます。[完了と再開の仕様](tests/fizzy/history.j2l) は条件付きで証明できました。[保留を含む仕様](tests/fizzy/lifecycle.j2l) では「完了する → 保留にする」と「保留にする → 保留にする」で、検証用に定めた仕様と異なる振る舞いがありました。どちらも固定したリビジョンの Rails で実行し、DB と応答で再現を確認します。

### HTTP 応答の余分な項目を検出する

[`bin/j2l refine-http CONTRACT.json TRACE.json`](docs/http.md) は、リクエスト、応答、操作前後の DB 状態と履歴の増分をまとめて照合します。仕様にない項目が配列の中に一つでもあれば、その位置を返します。Lean で証明したのは、検査を通った表のどの有限操作列でも各手の記録が仕様に従うことです。実際のアプリで確かめた範囲は、テストで実行したリクエストに限られます。

## Go と TypeScript の実装を試す

[Go](adapters/goimpl) と [TypeScript](adapters/typescript) のライブラリは、関数の比較式からテスト入力の候補を抽出し、実際の戻り値を仕様の計算結果と照合します。Solid のシグナルを使う例もあります。実装について確認できるのは実行したケースの範囲です。[実行手順と検証範囲](docs/runtime.md) を参照してください。

[チケット販売デモ](examples/demo-go-app) では、Chrome から Solid の画面を操作して Go の API に注文を送ります。全 8 通りの購入履歴と次の購入枚数を組み合わせた 32 通りに加え、同時購入と再起動後の復元も検査します。

### Quint の操作列を Go と Rails で再生する

[共通テスト](examples/replay) は [販売モデル](examples/systems/販売.j2l) を Lean と TLC で検証し、Quint が生成した 80 操作を [Go 版](examples/demo-go-app) と [Rails 版](examples/demo-rails-app) に送ります。残り 1 枚を争う購入、同じ注文の同時再送、購入とキャンセルのロールバックを含みます。各操作のあとで HTTP 応答と SQLite の保存内容を照合します。

上の Quint のセットアップに加えて Ruby 4.0 と Bundler が必要です。リポジトリ直下で実行します。

```sh
(cd examples/demo-rails-app && bundle install)
bash examples/replay/test.sh
```

### 投稿の公開範囲を検査する

[投稿の公開範囲](examples/systems/投稿の公開範囲.j2l) では、本人のみ、チーム内、一般公開、ごみ箱の 4 通りと、共有相手がチームに所属しているかどうかを組み合わせます。例えば、一般公開した投稿をごみ箱から復元すると、本人だけが読める状態に戻ります。共有相手がチームを抜けた場合は、一般公開の投稿だけを読めます。

[共通テスト](examples/demo-go-app/privacy/privacy.test.mjs) では、`bin/j2l explore` が列挙した 8 状態・28 遷移から、初期状態を含めて 3 操作までの全 67 履歴を作ります。同じ最終状態でも、初めから非公開だった場合と、一般公開した後で非公開に戻した場合の両方を調べます。

- [Go](examples/demo-go-app/privacy/main.go) と [Rails](examples/demo-rails-app/privacy.rb) で、投稿者、共有相手、ほかの利用者、未ログインの人に返す一覧と詳細の JSON を照合します。本文を読めるかどうかはモデルから求めます。投稿者用メモを返せるのは本人だけという条件はテスト側で検査します。
- [Solid](examples/demo-go-app/privacy/post-view.js) では、両実装の出力を Chrome で表示します。閲覧者が変わった直後と、切り替え前の応答が遅れて届いた後の表示を確認します。

正常な実装の結果が一致することを確認し、次の誤りを一つずつ入れた一時コピーでもテストします。想定した人に想定した内容が見えた場合だけ、その誤りを検出できたと判定します。起動失敗や別の不一致は検出に数えません。

| 対象 | テストに入れた誤り |
|---|---|
| Go | 投稿時の初期値が一般公開、公開時に投稿者用メモも返す、公開を取り消しても読める |
| Rails | 詳細の取得時に閲覧条件が抜ける、チームを抜けても読める、復元すると再び一般公開される |
| Solid | 閲覧者を切り替えている間に前の表示が残る、古い応答で非公開の内容が再表示される |

上記の Go と Rails の準備に加えて Chrome を用意し、リポジトリ直下で実行します。GitHub Actions では `Quint / tlc` ジョブで実行します。

```sh
make build
(cd examples/demo-rails-app && bundle install)
cd examples/demo-go-app
npm ci --ignore-scripts
node --test privacy/privacy.test.mjs
```

架空の投稿 1 件を使い、閲覧者の役割をテストから渡します。Rails は一時的な SQLite を使います。HTTP 認証、実際の組織への所属確認、外部キャッシュ、添付ファイルの配信は対象外です。8 件は手作業で選んだ例で、LLM が書いた任意のコードでの検出率は分かりません。

### 入力した文字列の扱いを検査する

GitHub Actions の `Quint / tlc` ジョブで、次の回帰テストも実行します。上の販売 API と投稿のテストと同じ手順で再現できます。

| 対象 | テストで確かめること |
|---|---|
| [Go と Rails の注文 API](examples/replay/input_test.go) | 引用符、`%`、`_` を含む注文 ID をそのまま SQLite に保存し、再送とキャンセルが別の注文に影響しない。JSON 本文に注文 ID、在庫数、キャンセル状態を指定しても上書きされない。 |
| [投稿の一覧と詳細](examples/demo-go-app/privacy/privacy.test.mjs) | 投稿者用メモだけを書き換え、本人には変更が反映されても、ほかの 3 人に返す JSON は全 67 履歴で変わらない。 |
| [Solid の表示](examples/demo-go-app/privacy/post-view.js) | HTML タグや文字参照に似た入力が、元の文字列のまま Chrome に表示される。閲覧者の切り替え中も余分な要素が作られない。 |
| [検証レポート](Japanese2Lean/Html.lean) | `j2l html` が仕様名と元の仕様をテキストとして表示し、スクリプトや外部リソースの読み込みを制限する [Content Security Policy](https://developer.mozilla.org/en-US/docs/Web/HTTP/Guides/CSP) を出力する。 |

注文 ID は [Go の SQL 引数](https://go.dev/doc/database/sql-injection) と Rails の Active Record の検索条件に渡します。Solid の表示には [テキスト用の出力先](https://cheatsheetseries.owasp.org/cheatsheets/Cross_Site_Scripting_Prevention_Cheat_Sheet.html) として `textContent` を使います。これらのテストが確認するのは指定した入力と処理経路です。任意の実装に SQL インジェクションやクロスサイトスクリプティング（XSS）がないことを証明する機能はありません。

投稿デモを直接起動する場合、テスト用の標準入力は従来の操作列の配列から、操作列を `paths`、本文とメモを `post` に持つ JSON に変わりました。例えば `[[]]` は `{"paths":[[]],"post":{"body":"星の写真","memo":"撮影地点のメモ"}}` と書きます。

## 仕様の検査と整形

```sh
bin/j2l lint examples/*.j2l
bin/j2l fmt examples/年齢制限.j2l
bin/j2l fmt -check examples/*.j2l
bin/j2l fmt -w examples/*.j2l
```

- `lint` は Lean のパーサーで構文、名前、単位を検査し、Go で空の見出しと同じ見出し内の重複した前提・保証を検出します。保証を証明するには `check` を使います。
- `fmt` は見出しを 2 字、項目を 4 字下げ、空白と改行をそろえて標準出力に表示します。コメントは残します。
- `fmt -check` は整形が必要なファイル名を表示します。`fmt -w` はファイルごとに整形前後の構文を検査し、正常な場合だけ上書きします。
- `lint` と `fmt` の終了コードは成功時に 0、指摘や整形チェックの差分があれば 1、ファイルの読み書きや実行に失敗した場合は 2 です。

Go の CLI は同じディレクトリの Lean 製の `j2l-core` を呼び出します。配布するときは両方の実行ファイルが必要です。

## 仕様の書き方

### 一つの対象について事実と規則を書く

[ペンギンの例](examples/intro/ペンギン.j2l)のように、同じ対象について「事実」「規則」「保証」の順に書けます。「規則」は省略できます。

| 書き方 | 意味 |
|---|---|
| `ペンギン は 鳥 である` | 対象は鳥です。 |
| `ペンギン は 空を飛べない` | 対象は空を飛べません。 |
| `鳥 には 羽がある` | 対象が鳥なら、羽があります。 |
| `羽があるもの は 空を飛べる` | この対象に羽があるなら、空を飛べるかを確かめます。 |

性質の名前は空白を入れずに書きます。末尾の「がない」は「がある」の否定、それ以外の「ない」は「る」の否定として扱います。例えば「飛べない」は「飛べる」の否定です。日本語の活用は自動判定しないため、この形で表せない否定は真偽値と `否定` を使う形式で書いてください。

### 入力と前提を書く

```text
仕様「チケット購入」

  入力
    在庫数 は 0以上の整数（枚）
    購入枚数 は 1以上の整数（枚）

  前提
    購入枚数 は 在庫数 以下

  操作
    購入後の在庫数 = 在庫数 - 購入枚数

  保証
    購入後の在庫数 は 0以上
    購入後の在庫数 + 購入枚数 = 在庫数
```

「購入枚数 は 在庫数 以下」の行を消すと、在庫が 0 枚のときに 1 枚購入できてしまいます。購入後の在庫数が −1 枚になるため、最初の保証に反例が出ます。合計が一致するという次の保証は成立します。

- 見出しは上の順に書きます。「前提」と「操作」は省略できます。空行と行頭の `#` から始まるコメントは無視します。
- 整数の入力は「整数」または「0以上の整数」のように下限を付けた整数です。全角の括弧で単位を付けられます。異なる単位の項目は一緒に計算・比較できません。数値定数には単位を書きません。
- 「は」と `+`、`-`、`=` の前後に空白を入れます。負の数は `-1` のように書きます。式には整数、入力、定義済みの操作結果を使えます。操作を展開した式は片側 512 項までです。
- 比較は「以上」「以下」「未満」「より大きい」「と等しい」「と異なる」または `=` で書きます。複数の前提はすべて同時に満たす必要があります。
- [年齢制限](examples/年齢制限.j2l) と [ポイント利用](examples/ポイント利用.j2l) も試せます。

## 真偽値と条件分岐

[会員割引](examples/会員割引.j2l) では、会員が 10,000 円以上購入した場合に 1,000 円を引きます。

```text
仕様「会員割引」

  入力
    会員 は 真偽値
    購入金額 は 0以上の整数（円）

  操作
    割引額 = もし 会員 かつ 購入金額 は 10000以上 なら 1000 それ以外 0
    支払金額 = 購入金額 - 割引額

  保証
    支払金額 は 0以上
    否定 会員 または 購入金額 は 10000未満ならば、支払金額 = 購入金額
    会員 かつ 購入金額 は 10000以上ならば、割引額 = 1000
```

- 真偽値の名前はそのまま条件になります。整数の計算には使えません。検証式では偽を 0、真を 1 に限定します。
- `Aならば、B` は、A が真で B が偽のときだけ偽になります。従来の `A ならば B` も使えます。
- `.j2l` では、比較や真偽値に対して `否定`、`かつ`、`または`、`ならば` の順に評価します。`ならば` は条件ごとに 1 回までです。括弧による優先順位の変更には未対応です。
- 操作の右辺に `もし 条件 なら 整数式 それ以外 整数式` と書きます。両方の式が必要です。さらに分岐する場合は操作を複数行に分け、前の行の結果を参照します。
- 新しいキーワードと同名の項目は、式の途中で演算子として解釈されることがあります。該当する場合は項目名を変更してください。

## 結果の読み方

| 結果 | 意味 |
|---|---|
| 証明済み | 前提を満たす入力を確認し、Lean が保証を証明しました。 |
| 反例あり | 前提を満たし、保証に違反する入力が見つかりました。 |
| 前提矛盾 | 入力範囲と前提から Lean が矛盾を証明しました。 |
| 前提を満たす入力を確認できません | 探索で該当する入力が見つからず、矛盾も証明できませんでした。 |
| 未証明 | 保証の証明が得られていません。前提を確認できず証明を省略した場合も含みます。 |

終了コードは全件証明済みなら 0、それ以外の検証結果は 1、仕様や実行のエラーは 2 です。`html` は終了コード 1 でもレポートを出力します。

## 検証の範囲

[パーサー](Japanese2Lean/Parser.lean) が仕様を解析し、[評価処理](Japanese2Lean/Model.lean) と [検証処理](Japanese2Lean/Verifier.lean) が同じ構造を使います。整数の引き算には負の結果も許す `Int` を使います。

前提の成立例と反例は、下限や式に現れる定数の前後などから最大 4,096 組を探索します。探索範囲外の例を見逃すことがあります。証明済みの保証は Lean の `omega` で前提を満たすすべての整数と真偽値の入力について検証しています。

仕様の日本語は入力した文を表示します。文法の解釈や Lean への変換自体の正しさ、人間の意図との一致、実際の業務システムが仕様を満たすことは、今回の証明の対象外です。

内部の条件式の評価と論理的な意味の対応は [Lean で証明](Japanese2Lean/Semantics.lean)しています。[共通エンジンと Go・TypeScript・Ruby の連携計画](docs/roadmap.md) に、今後の検証範囲と実装を照合する手順をまとめています。

## 変更を検査する

### 学習ガイドを更新する

[記事の書き方](AGENTS.md#学習ガイドの保守と記事の書き方)に従って [記事データ](site/lessons.js) を編集します。[試し方](#試し方) のビルド環境に加えて Node.js 24 と Python 3 を用意します。

```sh
make build
mise exec -- node scripts/guide-runs.mjs
mise exec -- node --check site/guide.js
mise exec -- node --test tests/guide.test.mjs
mise exec -- python3 -m http.server 8000 --bind 127.0.0.1 --directory site
```

実行例を追加・変更したら、`mise exec -- node scripts/guide-runs.mjs --write` で [掲載用データ](site/runs.js) を更新し、差分を読んでから上記の検査を繰り返します。期待どおりの反例や記録不足も確認します。ブラウザでの注文と TLC の手順は [検証ワークフロー](.github/workflows/verify.yml) と [例の README](examples/guide/) を参照してください。

[ローカルのガイド](http://127.0.0.1:8000/) を開き、スマホ幅とPC幅で左上のメニューの検索、早見表からの記事の移動、例の切り替えと解答を試します。正解の記録は記事のIDと問題の版ごとにブラウザのローカルストレージに保存されます。例の切り替えには記事に書いた結果が使われ、ブラウザで j2l は実行されません。

[GitHub Actions](.github/workflows/pages.yml) で各PRの入力、抜粋、実行結果と終了コードを検査します。`main` の `site/`、`examples/guide/`、`scripts/guide-runs.mjs`、公開ワークフローのいずれかが更新されると、検査の成功後に `site/` のみが GitHub Pages に公開されます。公開元は GitHub Actions に設定します。再公開する場合は Actions の Learning guide で `main` を指定して実行します。

### リポジトリ全体を検査する

リポジトリ直下で `make lint` を実行すると、Git が追跡する通常ファイルと、無視されていない新規ファイルの行数を検査します。文書やロックファイルも含め、1,000 行以上のファイルがあれば分割してください。末尾に改行がない行も数えます。GitHub Actions の `lint` ジョブも同じ検査を実行します。

DSL の構文は `bin/j2l lint`、整形は `bin/j2l fmt -check` に対象ファイルを渡して確認します。[検査のタイミング](AGENTS.md#整形lintci-の実行タイミング)も参照してください。

## 依存関係の更新

[Dependabot](.github/dependabot.yml) は Go、npm、Bundler、GitHub Actions の更新を毎日確認します。通常の更新では公開から7日経過した版を対象にします。複数の Actions が同じワークフローを書き換える場合に備え、Actions の更新は1件の PR にまとめます。GitHub のセキュリティ更新にはこの待機期間が適用されません。

[自動マージ](.github/workflows/dependabot-merge.yml) は15分ごとに、同じリポジトリで Dependabot が作成した main 向けの PR を確認します。zizmor を含む通常の検査がすべてそろい、対象ファイルに応じた検査も含めて全件成功した場合に、そのコミットをマージします。常に実行するジョブの名前を変更した場合は、自動マージの一覧も更新してください。

## ライセンス

japanese2lean 本体には、[MIT License](LICENSE)（Copyright © 2026 s4na）が適用されます。

**同梱のスキル `j2l-japanese-writing`（`.agents/skills/j2l-japanese-writing/` 以下）は、本体の MIT License の適用対象外です。**

スキルの作成にあたり、[freee Developers Hub の記事「製品マニュアルの書き方をAIに教えたら、読みやすい文章を書くようになった話」](https://developers.freee.co.jp/entry/freee-qa-advent-calendar2026-day9)を参考にしました。この記事も本体の MIT License の適用対象外です。
