# 性質を定義してモデルと実装で使う

たとえば、ログアウト後に編集できる不具合をどう見つけるかを考えます。モデルでは「編集を許可した時点で認証済みである」という条件を、すべての到達状態で調べます。実装では、実際に発行したセッション、失効時刻、操作した人、許可の記録を照合します。記録にない操作を知るために、ソースから抽出した関数の一覧も使えます。

## 手元で試す

リポジトリ直下で [README の準備](../README.md#試し方) を済ませて実行します。

```sh
make build
bin/jpl libraries std:web/access
bin/jpl expand examples/framework/web-model.json
bin/jpl audit examples/framework/web-model.json
bin/jpl audit examples/framework/web.json --events examples/framework/events.json
bin/jpl audit examples/framework/history.json --events examples/framework/history-events.json --json
```

[セッションのモデル](../examples/framework/セッション.jpl) に [検査計画](../examples/framework/web-model.json) を適用すると、3状態、8遷移で不変条件が成立します。コピーを作って「ログアウト」の `更新 編集許可 = 0` を削ると、ログインして編集を許可した後、ログアウトしても編集許可が残ります。元のモデルの「認証済み は 0以上」は成立しますが、追加した性質には反例が出ます。[回帰テスト](../tests/framework.sh) で両方を確認しています。

[実行記録](../examples/framework/history-events.json) には、時刻5に失効したセッションで時刻5の操作を拒否した例があります。許可を true に変えると違反です。決済の例では、100円の入金に対して80円と20円を返金しています。20円を21円に変えると、別の決済の残高にかかわらず違反になります。

## 部品を追加する場所

| ディレクトリ | 役割 |
|---|---|
| [kernel](../kernel) | 型、式、関数、性質の合成、値の評価、モデルの条件式への変換 |
| [libraries](../libraries) | 分野ごとの性質をまとめた日本語ファイル。組み込み分はビルド時に埋め込む |
| [framework](../framework) | 検査計画の読み込み、引数の対応付け、検査対象の集計、保存直前の検査 |
| [adapters](../adapters) | ソースの定義一覧、Terraform の変更計画、各言語の実行環境、Quint との接続 |
| [Japanese2Lean](../Japanese2Lean) | 展開した仕様と状態モデルの解析、証明、探索、Quint への出力 |

### 既存の性質を選ぶ

`bin/jpl libraries` で全定義の引数、条件式、定義位置を確認できます。条件は各アプリの方針に合わせて選んでください。たとえば、委任を認めるかどうかはアプリごとに変わります。

| 読み込む名前 | 調べられることの例 |
|---|---|
| [std:stdlib/base](../libraries/stdlib/base.jpllib) | 必要条件、順序、上限、合計の保存、変更前後の一致 |
| [std:web/access](../libraries/web/access.jpllib) | 認証、本人か委任先か、所属、セッションの期限と失効、非公開情報が他人の応答に影響しないこと |
| [std:commerce/sales](../libraries/commerce/sales.jpllib) | 仮予約を含む残席、決済額の内訳、返金の重複と決済ごとの上限 |
| [std:database/transaction](../libraries/database/transaction.jpllib) | ロールバック、一括更新、参照先の存在 |
| [std:distributed/events](../libraries/distributed/events.jpllib) | 再送時の確定回数、ジョブの完了期限、表示したキャッシュの版 |
| [std:infrastructure/resources](../libraries/infrastructure/resources.jpllib) | 削除保護、変更範囲、依存先、設定の維持 |
| [std:infrastructure/cloud](../libraries/infrastructure/cloud.jpllib) | AWS の環境タグと Cloudflare の DNS レコードの TTL に対するチーム独自の条件 |

### 自分の性質を書く

次は [観察会の例](../examples/framework/販売.jpllib) の抜粋です。定員は3人で、販売済みの人数と残席の合計が定員に一致することを調べます。

```text
ライブラリ 観察会
読込 std:commerce/sales

性質 残席(販売済み 整数, 在庫 整数)
  適用 販売.在庫(3, 販売済み, 在庫)
```

ファイルを追加すれば、Go のコードを変更せずに利用できます。`読込` には組み込み名か、そのファイルからの相対パスを書きます。性質には `前提`、`保証`、ほかの性質の `適用` を書きます。前提を満たすことも呼び出す側の責任です。実行時に前提違反があれば保証の評価を止めます。モデルには前提も証明すべき条件として追加します。関数には `返す` を一つ書きます。再帰や循環参照は使えません。

- 基本型は `整数`、`真偽値`、`文字列` です。整数は任意精度で、JSON では小数や指数表記を使いません。
- `単位 円`、`識別子 利用者ID`、`列挙 状態 有効 失効`、`型 明細 番号 文字列, 金額 円` で型を宣言できます。識別子は空でない文字列です。レコードは宣言した項目だけを比較します。型名は読み込んだファイル全体で共有します。
- `列[明細]` と `集合[文字列]` は配列です。集合の順序は問いません。重複がある集合は受け付けません。`写像[整数]` は文字列をキーとするオブジェクトです。
- 式には加減算、比較、`!`、`&&`、`||`、`ならば`、`選択` を使えます。列や集合には `すべて`、`存在`、`一意`、`合計`、`含む`、写像には `キーあり` と `値`、いずれにも `件数` を使えます。たとえば `一意(明細, 行, 行.番号)` は番号の重複を調べます。空の列では全称条件が成立するので、行が必要な場合は件数も指定します。

```sh
bin/jpl fmt -check examples/framework/販売.jpllib
bin/jpl lint examples/framework/販売.jpllib
bin/jpl libraries examples/framework/販売.jpllib
```

### アプリの項目を対応付ける

検査計画は JSON です。`imports` のファイル、`model`、`sources` は計画のあるディレクトリから指定します。`checks` の各要素に操作名、性質、引数の対応を書きます。

```json
{
  "imports": ["std:web/access"],
  "checks": [
    {"operation":"編集","property":"Web.認証","args":{"認証済み":"user.authenticated","許可":"allowed"}}
  ]
}
```

この計画には `[{"operation":"編集","user":{"authenticated":false},"allowed":true}]` を渡すと違反が出ます。`--events -` で標準入力から渡せます。引数はドットで区切った項目名か、先頭に `=` を付けた JSON 定数です。すべての引数を定数にはできません。`operation` の `*` は全操作に適用します。`operations` に必ず記録が必要な操作を列挙できます。

[モデル用の計画](../examples/framework/model.json) は `model` を指定します。引数にはモデルの項目名を使い、定数は性質の中に書きます。`仕様` では `保証`、`システム` では `不変`、操作名、トランザクション名、または名前の末尾に `（取消）` を付けて適用先を選びます。操作後の条件で `変更前.在庫` のように直前の値を参照できます。

```sh
bin/jpl expand examples/framework/model.json > bin/sales.jpl
bin/jpl audit examples/framework/model.json
# Quint の準備が済んでいる場合
bin/jpl verify bin/sales.jpl all
```

モデルに展開できる範囲は整数の線形式と論理式です。真偽値の引数は整数の 0 と 1 で表し、値域も検査します。列や写像を含む履歴の照合は実行時に行います。未対応の式をモデルに指定すると展開を中止します。Go の変換器と評価器の意味の一致は形式証明していません。

### 検査漏れを調べる

```sh
bin/jpl inventory tests/demo-go-app/main.go
bin/jpl inventory tests/demo-rails-app/app/models/order.rb
bin/jpl inventory tests/demo-go-app/privacy/post-view.js
```

Go は関数とメソッド、Ruby は Ripper が読めるメソッド定義、JS と TS は直接 export した関数、関数を代入した変数、クラスのメソッドが対象です。Ruby には Ruby 本体、JS と TS には Node.js と [TypeScript アダプター](../adapters/typescript) の依存が必要です。ディレクトリ指定時は対応する拡張子を再帰的に調べ、`.git`、`.lake`、`node_modules`、`dist`、`vendor` は除きます。

[Solid の計画](../examples/framework/solid.json) のように `sources` を指定すると、操作名は計画からの相対パスと関数名を `#` でつないだものになります。定義が増えて記録がない場合、記録と定義が一致しない場合、関数を一つも抽出できなかったファイルは未確認です。動的に作るメソッド、経路の網羅性、記録がその関数から出たことまでは確認できません。テスト側で実際の呼び出しと結果の収集を担当します。

### 変更計画を検査する

```sh
bin/jpl audit examples/framework/infra.json --terraform examples/framework/plan.json
bin/jpl audit examples/framework/cloud.json --terraform examples/framework/cloud-plan.json
```

[Terraform の JSON 形式](https://developer.hashicorp.com/terraform/internals/json-format) のうち、形式 1.x の `resource_changes` を読みます。アドレスを操作名にし、`before`、`after`、`type`、`actions`、`changed`、`deleted` を参照できます。置換はどちらの順でも削除を含みます。`after_unknown` による未確定項目を参照すると未確認です。例の環境名と TTL の範囲は架空のチームが選んだ値です。実際のプロバイダーの属性名に合わせて計画を調整してください。適用後の状態や実効権限は対象外です。実環境の計画や実行記録には機密情報が含まれ得るため、リポジトリには保存しないでください。

## 結果の読み方

`audit` はすべて通れば終了コード 0、違反や未確認があれば 1、設定や入力形式のエラーは 2 を返します。`--json` の `checked` は全条件を確認できた操作数で、`counts` は判定ごとの件数です。モデルは条件をまとめて証明するので一つと数えます。「モデル証明済み」「実行確認」「計画を確認」はそれぞれ別の結果です。実行例がすべて通っても、未知の入力での動作は分かりません。

Go で保存前にも検査するには [デモ](../tests/demo-go-app/main.go) のように起動時に `framework.NewGuard` で性質を読み込み、トランザクション内で読み直した値を `Validate` に渡します。未登録の操作や値の欠落でもエラーを返します。ロールバックは呼び出し元が行います。Rails は [Quint の操作列を使うテスト](../tests/replay/replay_test.go) で保存結果を照合し、Solid は [Chrome 上の表示](../tests/demo-go-app/privacy/privacy.test.mjs) を照合します。
