# HTTP の入出力と保存結果をまとめて照合する

`j2l refine-http` は、各状態で各操作を1回ずつ実行した記録を、あらかじめ書いた仕様と照合します。たとえば、応答の ID が正しくても、仕様にない項目が配列の中に一つでもあれば不一致になります。

## 手元で試す

`make build` の後、次の2ファイルを用意します。[テスト](../tests/http.sh) でも複数の状態と入れ子の配列を使って試せます。

まず `contract.json` に、利用者が自分の設定を読むときの仕様を書きます。返してよい項目は利用者の ID と、保存してある通知設定の2つです。読み取りで設定や更新件数が変わってはいけません。

```json
{
  "bindings": {"actor": "string"},
  "states": {"on": {"notify": true}},
  "operations": {
    "設定を読む": {
      "request": {
        "method": "GET", "path": "/settings", "actor": {"ref": "actor"},
        "query": {"object": {}}, "headers": {"object": {}}, "body": {"object": {}}
      },
      "response": {
        "status": 200, "headers": {"object": {"content-type": {"const": "application/json"}}},
        "body": {"object": {"json": {"object": {
          "id": {"ref": "actor"}, "notify": {"ref": "after.notify"}
        }}}}
      },
      "transitions": {"on": {"to": "on", "effects": {"writes": 0}}}
    }
  }
}
```

次に `trace.json` に実行記録を書きます。ここでは架空のデータを使います。

```json
{
  "bindings": {"actor": "a1"},
  "exchanges": [{
    "operation": "設定を読む",
    "before": {"notify": true}, "after": {"notify": true}, "effects": {"writes": 0},
    "request": {
      "method": "GET", "path": "/settings", "actor": "a1",
      "query": {}, "headers": {}, "body": {}
    },
    "response": {
      "status": 200, "headers": {"content-type": "application/json"},
      "body": {"json": {"id": "a1", "notify": true}}
    }
  }]
}
```

```sh
bin/j2l refine-http contract.json trace.json
```

上の例は「一致」になります。記録の `response.body.json` に `"internal_note": "例"` を加えると、次のように最初の不一致が返ります。

```json
{"operation":"設定を読む","path":["response","body","json","internal_note"],"reason":"unexpected_key","state":"on","status":"不一致"}
```

| 終了コード | 判定 |
|---|---|
| 0 | 全状態と全操作の組がそろい、各記録が仕様と一致した |
| 1 | 項目の追加・欠落、型、値のいずれかが仕様と異なる。配列の位置は 0 から数える |
| 2 | 仕様や記録を読み取れない、操作や開始状態が不明、組が不足・重複しているなど、検査を完了できない |

## 仕様と記録の書き方

1. `bindings` にテスト開始時に分かる値を用意します。仕様には型、記録には値を書きます。テストが選んだ利用者や対象の ID を使います。応答から期待値を作ると、別の ID が返った場合に見逃します。
2. `states` に各状態を区別できる観測値を書きます。どの状態にも同じ項目が必要です。`transitions` で開始状態ごとに遷移先 `to` と履歴の増分などの `effects` を指定します。状態と副作用の各値には数値、文字列、真偽値、`null` を使えます。
3. `operations` に操作ごとのリクエストと応答を指定します。メソッドは英大文字、パスはクエリを除いた文字列か参照、利用者は定数か参照、ステータスは整数で指定します。呼び出す人や期待するステータスが違う場合は操作を分けます。
4. アプリのテストで各組を実行し、`exchanges` に記録します。保存前後の状態は DB から読み取ります。検査時には `before` と操作名から規則が選ばれます。`after` と `effects` はその規則の期待値と照合されます。

| 型の指定 | 検査する内容 |
|---|---|
| `"string"`、`"boolean"`、`"integer"`、`"number"`、`"null"` | 値の型。`integer` は Lean の JSON 数値の小数桁数が 0 のもの |
| `{"const": 7}` | 指定した単一の値との一致 |
| `{"ref": "actor"}` | テスト開始時に用意した値との一致 |
| `{"ref": "before.notify"}`、`{"ref": "after.notify"}` | 仕様が定めた操作前・操作後の状態との一致 |
| `{"object": {"id": "integer"}, "optional": {"name": "string"}}` | `id` は必須、`name` は任意。この2項目以外は拒否する。任意の項目がなければ `optional` は省略できる |
| `{"array": "string"}` | すべての要素が文字列であること。空の配列も許す |
| `{"nullable": "string"}` | 文字列または `null` であること。項目の省略とは区別する |

同じ組を複数回試す場合は、記録の最上位に `observations` を追加します。`exchanges` と同じ形式の配列です。たとえば、更新直後だけ取得結果が変わるかを調べるときに使います。各記録に同じ規則が適用されます。追加記録があっても `exchanges` で組が欠けたり重複したりすると検査は完了しません。記録順に実行したかどうかは検査しません。

クエリとヘッダーには `object` を指定します。ヘッダー名は小文字にそろえ、値には文字列、文字列定数、文字列への参照を使います。本文がなければ仕様に `{"object": {}}`、記録に `{}` を書きます。JSON 本文は `json` の中に入れます。`{"json": null}` は本文があるため、204 応答では不一致になります。重複キーがある JSON は読み込めません。

記録にはテストデータだけを使い、認証情報は保存前に伏せます。診断には操作名、状態名、項目名が含まれます。これらの名前にも秘密を含めないでください。

## Lean で保証できる範囲

- [検査と仕様の同値性](../Japanese2Lean/HttpShape.lean) を `check_iff` で証明しています。`nested_keys` は、検査を通ったデータの入れ子をたどった先でも、すべてのキーが宣言され、必須項目がそろうことを示します。
- [表全体の性質](../Japanese2Lean/Http.lean) を `rejects_extra_key`、`refinement`、`all_words` で証明しています。`inspect_append_iff` は追加記録もすべて検査を通ることが必要だと示します。宣言にないキーが一つでもあれば表は検査を通りません。全組がそろって検査を通った表では、どの開始状態からでも定義済みの操作を任意の有限回つなげられ、各手の記録が仕様を満たします。
- [JSON の読み込みと規則の組み立て](../Japanese2Lean/HttpCommand.lean)、記録の採取、実装が同じ状態と操作で毎回同じ振る舞いをすることは証明の前提です。表に含めていない権限、入力、キャッシュ、並行実行で何が起こるかは分かりません。`"string"` を指定した項目に機密情報が混じっても型は一致します。

実際の Rails アプリでの採取手順と、表示用のコードを変更した結果は [Fizzy の結合テスト](../tests/fizzy/README.md) を参照してください。
