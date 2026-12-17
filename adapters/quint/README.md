# Quint との連携

[Quint 公式の Lean 連携](https://github.com/quint-co/quint/tree/v0.35.0/lean) を CLI 経由で使います。japanese2lean の Lean プロジェクトと、Quint の Veil 用ワークスペースは独立しています。前者はリポジトリの Lean 4.37、後者は Quint 0.35.0 が指定する Lean 4.35 を使います。

## モデルの確認

リポジトリ直下で `make build` と `(cd adapters/quint && npm ci --ignore-scripts)` を実行してから試してください。

```sh
bash adapters/quint/setup.sh
export PATH="$PWD/adapters/quint/node_modules/.bin:$PATH"
bin/j2l quint examples/systems/販売.j2l > j2l.qnt
quint typecheck j2l.qnt
quint verify j2l.qnt --backend tlc --invariant safe
quint verify j2l.qnt --backend apalache --invariant safe --max-steps 10
quint verify j2l.qnt --backend veil --invariant safe
```

[変換処理](../../Japanese2Lean/Quint.lean) は、Lean の証明と同じ [状態モデル](../../Japanese2Lean/Machine.lean) を使います。

- `v0`、`v1`、… は初期宣言順の整数変数です。式に利用者の名前を直接埋め込みません。`move0` から順に操作を定義し、トランザクションには確定とロールバックの 2 通りを割り当てます。
- `safe` は不変条件のすべてと `postOk` の論理積です。`postOk` には直前の遷移の事後条件の判定を記録します。事後条件に違反する遷移を前提で除外するとバグを見逃すため、違反する状態にも到達できるようにしています。
- `常にいずれ` がある場合は `--temporal progress` を TLC と Veil に渡します。Quint 側の暗黙の停止だけが永久に続く経路を除くため、各ステップで補助変数 `tick` を反転し、`weakFair(step, tick)` を仮定します。実際のロールバックや停止状態も反転する遷移として表現します。個々の操作がいつか必ず選ばれるという仮定はありません。
- 上記の検査器が反例を見つけなくても、日本語の解釈、Quint への変換の正しさ、実アプリと仕様の同値性までは証明できません。Veil ではモデル検査を実行します。Lean カーネルが検査する帰納的証明は従来の `check` が担当します。

## 回帰テスト

```sh
bash adapters/quint/test.sh tlc
bash adapters/quint/test.sh apalache
bash adapters/quint/test.sh veil
```

同じマシンで TLC と Apalache を同時に起動すると、Quint が接続するローカルサーバーの終了時にもう一方の検査が中断することがあります。上記の順に実行してください。GitHub Actions では検査器ごとに別のランナーを使います。

[検査スクリプト](test.sh) は販売、投稿の公開範囲、再試行、演算の正常例を検査します。売り越し、ロールバック後の不一致、チームを抜けても共有投稿を読める例は全バックエンドで、応答を失い続ける例と条件を満たさずに停止する例は TLC と Veil で検査します。異常例は `check` と Quint に個別に渡し、両方が反例を報告することを確認します。ネットワーク障害やビルド失敗はテスト失敗として扱います。

初回は GitHub へのアクセスとディスク容量が必要です。Quint のキャッシュは通常 `~/.quint` に置かれ、`QUINT_HOME` で変更できます。Quint は Apache-2.0 の外部依存です。依存する tar は監査で指摘されたバージョンを避けるため 8.1.5 に固定しています。Quint 0.35.0 の展開処理はこのバージョンに対応していないため、[セットアップ](setup.sh) で TLC を含む Apalache 0.62.4 の配布ファイルを取得し、SHA-256 を照合してから展開します。
