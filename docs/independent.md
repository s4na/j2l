# 仕様と実装が同じ誤りを含む場合の検査

月額サービスで、今月分の入金が済んでいるのに再び980円を請求する例を使います。実装と仕様から入金済みの判定を消し、仕様から二重課金を禁じる保証も消すと、残った保証の証明と全8通りの実装照合が通ります。[別の担当が作った期待値](../independent/cases.json) と比べると、再処理で「独立した期待値 0、仕様 980、実装 980」と食い違います。

## 手元で再現する

[開発環境](../README.md#試し方)で次を実行します。`make test` にも含まれます。

```sh
make build
go test -count=1 -v ./adapters/goimpl -run 'TestIndependent|TestCommerceMapped'
bash scripts/mutations.sh
```

1. [ミューテーションテスト](../scripts/mutations.sh)は一時コピーの判定や金額を変え、実装8件、対応表1件、仕様1件、仕様と実装の同時変更1件を調べます。未検出、コンパイル失敗、対象テストの不実行は失敗です。11件すべて検出しても、他の誤りをすべて見つけられるとは限りません。
2. [共通ルール](../profiles/README.md#課金と在庫を仕様とは別に検査する)は、個別の仕様から独立に、台帳や処理前の状態と実測値を照合します。認可には `std:roles`、一括更新や取り消しには `std:atomicity` も使えます。
3. [独立した照合](../adapters/goimpl/independent_test.go)では、日本語の仕様とGoの関数をそれぞれ独立した期待値と比べます。対応表の誤りを共有しないよう、入力順と名前を明示します。仕様の前提や探索上限で候補が落ちたときも未確認として失敗します。

## 担当を分けて仕様と反例を作る

[業務要件](../independent/requirements.md)だけを共有し、会話履歴を引き継がない別々の担当に依頼します。[エージェント用の手順](../.agents/skills/j2l-independent/SKILL.md)に従うか、役割ごとに次の出力を渡してください。

```sh
bash scripts/independent.sh spec < independent/requirements.md
bash scripts/independent.sh cases < independent/requirements.md
bash scripts/independent.sh implementation < independent/requirements.md
```

各担当が回答するまで他の回答は渡しません。既存の実装を検査する場合は最初の2つを使います。スクリプトは依頼文を出力します。エージェントの起動やアクセス制御は実行環境が担います。CIは確定した入力と期待値を再利用し、外部のLLMには接続しません。

この例では更新の全8通りと注文の12件を保存しました。要件が変わったときは、確認したい境界と拒否条件を業務担当者と見直してください。全員が同じ要件を誤解したり、要件自体に漏れがあったりする可能性は残ります。
