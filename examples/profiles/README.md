# 標準の検査計画を実行記録で試す

[準備](../../README.md#試し方)を済ませ、リポジトリ直下で実行します。このディレクトリの JSON はアプリのテストで集める記録の例です。ファイル名から拡張子を除き、先頭に `std:` を付けると、対応する[検査計画](../../profiles/)を指定できます。

## 同じ要求を再送したときの結果を比べる

```sh
bin/jpl profiles std:redelivery
bin/jpl audit std:redelivery --events examples/profiles/redelivery.json
```

最初のコマンドで[検査計画](../../profiles/redelivery.json)を表示します。次のコマンドで[初回と再送の記録](redelivery.json)を検査します。同じ対象 `p/1` に同じ要求 ID `abc` で編集を依頼し、どちらにも同じ結果が返った例です。

2件目の結果だけを変えて試します。次の例では jq を使います。

```sh
jq '.[1].result = "digest-C"' examples/profiles/redelivery.json |
  bin/jpl audit std:redelivery --events -
```

再送の結果が初回と異なるため「違反」と表示され、終了コード 1 が返ります。

## 全ファイルを対応する計画で検査する

```sh
for file in examples/profiles/*.json; do
  name=$(basename "$file" .json)
  bin/jpl audit "std:$name" --events "$file" || break
done
```

アプリ独自の項目名を使う場合は[観察会の例](../framework/)を、標準の条件に保証を追加する場合は[管理用メモの例](../field-visibility/)を参照してください。
