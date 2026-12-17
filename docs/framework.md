# 性質を定義してモデルと実装で使う

たとえば、ログアウト後に編集できる不具合をどう見つけるかを考えます。モデルでは「編集を許可した時点で認証済みである」という条件を、すべての到達状態で調べます。実装では、実際に発行したセッション、失効時刻、操作した人、許可の記録を照合します。記録にない操作を知るために、ソースから抽出した関数の一覧も使えます。

[標準の検査計画](../profiles/README.md) を使うと、アプリで集めた記録を直接検査できます。以下では、性質を組み合わせて独自の計画を書く方法も説明します。

## 手元で試す

リポジトリ直下で [README の準備](../README.md#試し方) を済ませて実行します。

```sh
make build
bin/j2l libraries std:web/access
bin/j2l expand examples/framework/web-model.json
bin/j2l audit examples/framework/web-model.json
bin/j2l audit examples/framework/web.json --events examples/framework/events.json
bin/j2l audit examples/framework/history.json --events examples/framework/history-events.json --json
```

[セッションのモデル](../examples/framework/セッション.j2l) に [検査計画](../examples/framework/web-model.json) を適用すると、3状態、8遷移で不変条件が成立します。コピーを作って「ログアウト」の `更新 編集許可 = 0` を削ると、ログインして編集を許可した後、ログアウトしても編集許可が残ります。元のモデルの「認証済み は 0以上」は成立しますが、追加した性質には反例が出ます。[回帰テスト](../tests/framework.sh) で両方を確認しています。

[実行記録](../examples/framework/history-events.json) には、時刻5に失効したセッションで時刻5の操作を拒否した例があります。許可を true に変えると違反です。決済の例では、100円の入金に対して80円と20円を返金しています。20円を21円に変えると、別の決済の残高にかかわらず違反になります。

## 部品を追加する場所

| ディレクトリ | 役割 |
|---|---|
| [kernel](../kernel) | 型、式、関数、性質の合成、値の評価、モデルの条件式への変換 |
| [libraries](../libraries) | 複数のアプリで共有する性質を定義する |
| [profiles](../profiles) | 共通の性質を実行記録に適用する標準の検査計画 |
| [examples/framework](../examples/framework) | アプリ固有の性質と検査計画 |
| [framework](../framework) | 検査計画の読み込み、引数の対応付け、検査対象の集計、保存直前の検査 |
| [adapters](../adapters) | ソースの定義一覧、Terraform の変更計画、各言語の実行環境、Quint との接続 |
| [Japanese2Lean](../Japanese2Lean) | 展開した仕様と状態モデルの解析、証明、探索、Quint への出力 |

### 既存の性質を選ぶ

`bin/j2l libraries` で全定義の引数、条件式、定義位置を確認できます。条件は各アプリの方針に合わせて選んでください。たとえば、委任を認めるかどうかはアプリごとに変わります。

[ライブラリの一覧](../libraries/README.md#使いたい性質を探す)から、検査したい条件と読み込む名前を探せます。

販売や返金の条件は [sales.j2llib](../examples/framework/sales.j2llib)、環境タグや TTL の条件は [cloud.j2llib](../examples/framework/cloud.j2llib) にあります。どちらもアプリが明示的に読み込む例です。

### 概念と制約を書く

[予約の例](../examples/framework/予約.j2llib)では、チケットの残席数に加えて、注文を取り消せる人も定義します。

```text
ライブラリ 予約
識別子 会員ID

概念 注文の取り消し
  属性 購入者 会員ID
  属性 操作者 会員ID
  属性 取り消しを許可 真偽値
  制約 取り消しを許可ならば、操作者 == 購入者
```

「取り消しを許可したなら、操作者は購入者本人」という条件です。取り消し期限を過ぎた本人の要求を拒否しても、この制約には違反しません。

`Aならば、B` では、読点の前に条件、後にそのとき満たすべき内容を書きます。両方とも真偽値です。条件が真で、後ろの式が偽のときだけ違反になります。

`.j2llib` では、`A || Bならば、C && D` は `(A || B)ならば、(C && D)` と同じ意味です。条件を重ねる場合は `Aならば、(Bならば、C)` のように括弧で範囲を示します。従来の `ならば(A, B)` も使えます。

- `概念` ごとに `属性 名前 型` を1行ずつ書きます。属性名に `operation` は使えません。
- 属性の後に `制約` または `適用` を1つ以上書きます。`制約` は真偽値の式で、すべて満たす必要があります。`適用` ではほかの性質や概念を呼び出せます。属性の宣言順に値を渡します。
- `j2l audit FILE.j2llib --events FILE.json` では、記録の `operation` を概念名、ほかのキーを属性名に合わせます。指定したファイルで宣言したすべての概念が対象です。読み込んだファイルの概念や補助用の性質に、別の記録は不要です。
- 条件に反する記録は「違反」、概念の記録がない場合、属性の欠落・型違い、未定義の操作は「未確認」です。どちらも終了コードは 1 です。定義の誤りや概念がないファイルは終了コード 2 です。

記録と属性の名前が違う場合や、一部だけを調べる場合は、[検査計画](#アプリの項目を対応付ける)の `property` に `予約.注文の取り消し` のように指定します。Go からは `framework.LoadConcepts` で記録用の計画を読み込めます。

```sh
bin/j2l audit examples/framework/予約.j2llib --events examples/framework/reservations.json
bin/j2l expand examples/framework/reservation-model.json
bin/j2l audit examples/framework/reservation-model.json
```

[モデル用の計画](../examples/framework/reservation-model.json)では、定員を3枚とする性質から `予約.チケット` を呼び出します。制約は証明する条件に追加されます。会員IDを比較する取り消しの条件は実行記録で照合し、このモデルの証明には含めません。

### 自分の性質を書く

次は [観察会の例](../examples/framework/販売.j2llib) の抜粋です。定員は3人で、販売済みの人数と残席の合計が定員に一致することを調べます。

```text
ライブラリ 観察会
読込 sales.j2llib

性質 残席(販売済み 整数, 在庫 整数)
  適用 販売.在庫(3, 販売済み, 在庫)
```

ファイルを追加すれば、Go のコードを変更せずに利用できます。`読込` には組み込み名か、そのファイルからの相対パスを書きます。性質には `前提`、`保証`、ほかの性質の `適用` を書きます。前提を満たすことも呼び出す側の責任です。実行時に前提違反があれば保証の評価を止めます。モデルには前提も証明すべき条件として追加します。関数には `返す` を一つ書きます。再帰や循環参照は使えません。

- 基本型は `整数`、`真偽値`、`文字列` です。整数は任意精度で、JSON では小数や指数表記を使いません。
- `単位 円`、`識別子 利用者ID`、`列挙 状態 有効 失効`、`型 明細 番号 文字列, 金額 円` で型を宣言できます。識別子は空文字列や空白だけの文字列を受け付けません。レコードは宣言した項目だけを比較します。型名は読み込んだファイル全体で共有します。
- `列[明細]` と `集合[文字列]` は配列です。集合の順序は問いません。重複がある集合は受け付けません。`写像[整数]` は文字列をキーとするオブジェクトです。
- 式には加減算、比較、`!`、`&&`、`||`、`ならば`、`選択` を使えます。列や集合には `すべて`、`存在`、`一意`、`合計`、`含む`、写像には `キーあり`、`値`、キーを文字列の昇順で列にする `キー一覧`、いずれにも `件数` を使えます。たとえば `一意(明細, 行, 行.番号)` は番号の重複を調べます。空の列では全称条件が成立するので、行が必要な場合は件数も指定します。

```sh
bin/j2l fmt -check examples/framework/販売.j2llib
bin/j2l lint examples/framework/販売.j2llib
bin/j2l libraries examples/framework/販売.j2llib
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
bin/j2l expand examples/framework/model.json > bin/sales.j2l
bin/j2l audit examples/framework/model.json
# Quint の準備が済んでいる場合
bin/j2l verify bin/sales.j2l all
```

モデルに展開できる範囲は整数の線形式と論理式です。真偽値の引数は整数の 0 と 1 で表し、値域も検査します。列や写像を含む履歴の照合は実行時に行います。未対応の式をモデルに指定すると展開を中止します。Go の変換器と評価器の意味の一致は形式証明していません。

### 記録の順序とグループを指定する

`checks` で `scope` を省略すると、実行記録を1件ずつ調べます。次は [std:history](../profiles/history.json) のうち、同じ対象の直前の記録と今回の記録を比較する部分です。

```json
{
  "operation": "*",
  "scope": "adjacent",
  "groupBy": ["stream"],
  "property": "DB.更新の連続性",
  "args": {
    "前回の順番": "previous.step", "今回の順番": "current.step",
    "前回の変更後": "previous.after", "今回の変更前": "current.before"
  }
}
```

- `adjacent` は直前の `previous`、`compare` は初回の `first` を今回の `current` と比べます。`args` には比較する両方の記録から項目を指定します。
- `adjacent` は指定した操作の記録を入力順にたどります。`"operation":"*"` なら操作名が変わっても同じ履歴をたどります。`compare` は常に操作名ごとに初回を選びます。
- `groupBy` を指定すると、列挙した項目がすべて一致する記録だけを比べます。項目は `user.id` のように指定できます。値の欠落、文字列以外の値、空文字列、前後の空白は未確認になります。上の例で操作名ごとに履歴を分けたい場合は `"groupBy":["operation","stream"]` を使います。
- 通常は各グループに2件以上必要です。[std:redelivery](../profiles/redelivery.json) のように `compare` で `"includeFirst":true` を指定すると、初回も同じ記録を `first` と `current` の両方に渡して検査します。1件のグループもこの検査を受けます。
- [std:retry](../profiles/retry.json) のように `"optionalGroup":true` を使うときは、`groupBy` に最上位の項目を1つ指定します。比較対象の全件でその項目を省略した場合だけ、比較を省きます。別の検査もなければ未確認です。`null` は省略に含みません。

比較には `Audit` を使います。モデルの展開には使えません。1件ずつ検査する `Guard` では、`optionalGroup` を指定して比較を省けるときだけ、ほかの条件を検査できます。比較用の項目を含む記録を渡すとエラーになります。

比較結果には今回の操作名と、比較元の `baseline` と今回の `row` が入ります。番号は入力配列の先頭を1とした位置です。たとえば1件目の「完了する」と3件目の「再開する」の間で状態がつながらなければ、「再開する」の違反です。必須の操作やソースの定義に対する記録の有無は、操作名ごとに確認します。

### 検査漏れを調べる

```sh
bin/j2l inventory examples/demo-go-app/main.go
bin/j2l inventory examples/demo-rails-app/app/models/order.rb
bin/j2l inventory examples/demo-go-app/privacy/post-view.js
```

Go は本体のある関数とメソッド、JS と TS は直接 export した関数、関数を代入した変数、クラスのメソッドを調べます。JS と TS には Node.js と [TypeScript アダプター](../adapters/typescript) の依存が必要です。ディレクトリ指定時は対応する拡張子を再帰的に調べ、`.git`、`.lake`、`node_modules`、`dist`、`vendor` は除きます。

Ruby はアプリを起動せず、Ruby 本体に付属する Ripper で [`def` を抽出します](../adapters/inventory/ruby.rb)。上の例ではクラスメソッドを `Order.cancel` と表示します。インスタンスメソッドなら `Order#cancel` です。同じファイルで同名の定義が重なるときは `@行:列` を付けます。定義先を特定できない場合や、対象の定義がないファイルは `#?` で示します。構文エラーの場合は解析を中止します。

[Solid の計画](../examples/framework/solid.json) のように `sources` を指定すると、操作名は計画からの相対パスと関数名を `#` でつないだものになります。定義が増えて記録がない場合、記録と定義が一致しない場合、関数を一つも抽出できなかったファイルは未確認です。動的に作るメソッド、経路の網羅性、記録がその関数から出たことまでは確認できません。テスト側で実際の呼び出しと結果の収集を担当します。

### 変更計画を検査する

```sh
bin/j2l audit examples/framework/infra.json --terraform examples/framework/plan.json
bin/j2l audit examples/framework/cloud.json --terraform examples/framework/cloud-plan.json
```

[Terraform の JSON 形式](https://developer.hashicorp.com/terraform/internals/json-format) のうち、形式 1.x の `resource_changes` を読みます。アドレスを操作名にし、`before`、`after`、`type`、`actions`、`changed`、`deleted` を参照できます。置換はどちらの順でも削除を含みます。`after_unknown` による未確定項目を参照すると未確認です。例の環境名と TTL の範囲は架空のチームが選んだ値です。実際のプロバイダーの属性名に合わせて計画を調整してください。適用後の状態や実効権限は対象外です。実環境の計画や実行記録には機密情報が含まれ得るため、リポジトリには保存しないでください。

## 結果の読み方

`audit` はすべて通れば終了コード 0、違反や未確認があれば 1、設定や入力形式のエラーは 2 を返します。`--json` の `checked` は全条件を確認できた操作数で、`counts` は判定ごとの件数です。モデルは条件をまとめて証明するので一つと数えます。「モデル証明済み」「実行確認」「計画を確認」はそれぞれ別の結果です。実行例がすべて通っても、未知の入力での動作は分かりません。

Go で保存前にも検査するには [デモ](../examples/demo-go-app/main.go) のように起動時に `framework.NewGuard` で性質を読み込み、トランザクション内で読み直した値を `Validate` に渡します。未登録の操作や値の欠落でもエラーを返します。ロールバックは呼び出し元が行います。Rails は [Quint の操作列を使うテスト](../examples/replay/replay_test.go) で保存結果を照合し、Solid は [Chrome 上の表示](../examples/demo-go-app/privacy/privacy.test.mjs) を照合します。

### Ruby のメソッド内の確認箇所を探す

```sh
bin/j2l inventory --ruby-sites examples/demo-rails-app/app/models/order.rb
```

Ruby のメソッド定義（method）、条件（branch）、代入（assignment）、呼び出し（call）を JSON 配列で列挙します。対象は .rb のみです。定義がないか解決できない場合は unknown も返します。通常の inventory の操作名と同じ method を使います。line と column は1始まりの行とバイト列位置です。条件や代入は条件式や左辺の先頭トークン、位置が取れない場合はメソッド名を指します。unknown は両方0です。

syntax は Ripper の構文名です。if、unless、後置条件、三項演算、elsif、when、while、until を条件として数えます。代入にはローカル変数も含み、データの永続化を意味しません。メソッド外、動的定義、短絡評価、例外経路などは網羅しません。各分岐の実行や到達を示す結果ではありません。

引数の既定値も走査します。呼び出しには通常のメソッド呼び出しに加えて、super、yield、添字による読み出しを含みます。super と yield は引数の先頭トークンを指し、引数から位置を取得できないときはメソッド名を指します。演算子や代入による暗黙のメソッド呼び出しは数えません。
