# j2l Model Coverage

実装にある処理のうち、j2l のモデルにないものと、モデルに書いたものの保証で検査していないものを区別します。親の会話を引き継がないサブエージェントが、実装と要件を別々に読み、別のサブエージェントがモデルと照合します。

## 試し方

サブエージェントを利用できるクライアントと、ビルド済みの j2l が必要です。予約の例では Ruby も使います。以下のコマンドはすべて j2l リポジトリのルートで実行します。

```sh
make build
```

Codex ではこのリポジトリで新しいセッションを開き、`$j2l-model-coverage` を使います。別のプロジェクトで使う場合や Claude Code で使う場合は、必要な方だけを実行してから新しいセッションを開きます。既存のスキルは上書きしません。

```sh
# Codex
mkdir -p "$HOME/.agents/skills"
test -e "$HOME/.agents/skills/j2l-model-coverage" || cp -R .agents/skills/j2l-model-coverage "$HOME/.agents/skills/"

# Claude Code
mkdir -p "$HOME/.claude/skills"
test -e "$HOME/.claude/skills/j2l-model-coverage" || cp -R .agents/skills/j2l-model-coverage "$HOME/.claude/skills/"
```

別のプロジェクトから使うときは、ビルドした `bin/j2l` の絶対パスを依頼に含めてください。旧版の `model-coverage` をインストールしていた場合も、新しい名前で呼び出します。

Codex では `$j2l-model-coverage`、Claude Code では `/j2l-model-coverage` に続けて、次の例を入力します。

> .agents/skills/j2l-model-coverage/examples の reservation.rb と reserve.j2l を比較して。残席は最初に1以上。予約成立時は残席が0以上で、ちょうど1席減る。承認しないときは cancelled を返す。plan.json は読まずに対応表を作って。

[実装](examples/reservation.rb)の残席を減らす式は[モデル](examples/reserve.j2l)にあります。残席が負にならないことは保証されていますが、2席以上残っているときに残席が減らなくても保証を満たします。承認しない場合はモデルの対象に含まれていません。

## 集計を再現する

```sh
example=.agents/skills/j2l-model-coverage/examples
bin/j2l check "$example/reserve.j2l"
bin/j2l inventory --ruby-sites "$example/reservation.rb"
bin/j2l coverage "$example/plan.json" --json
```

[対応表の例](examples/plan.json)では3件のうちモデルに2件、保証に1件が対応し、最後のコマンドは終了コード1を返します。対応表にない要件や同じメソッド内の分岐までは集計できません。対象外にする理由や判断がつかない点は記録に残します。

## 参考資料

[j2l の集計方法](https://github.com/s4na/j2l/blob/main/docs/coverage.md) に沿って対応を分類し、[skill-eval](https://github.com/s4na/skills/blob/main/skill-eval/SKILL.md) の独立した読み取り手順を応用しました。
