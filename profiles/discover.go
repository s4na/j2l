package profiles

import (
	"strings"
)

// A match is a reason to ask, never evidence that the requirement holds.
type topic struct {
	name, words, question, scenario string
}

var topics = []topic{
	{"continuation", "SSO 再開 戻り先 連携先 パスワード変更", "追加の手続きが終わると元の操作を再開しますか？", "ログイン中にパスワードを変更して戻る"},
	{"completion", "期限内 完了 終了状態", "決めた時間内に許容する終了状態に到達しますか？", "期限の直前に処理を始めて結果と経過時間を記録する"},
	{"preservation", "引き継 保持 維持", "状態を変更しても必要な情報を引き継ぎますか？", "ログイン前後で入力中の下書きを比べる"},
	{"recovery", "復旧 回復 やり直", "失敗したら決めた状態に戻ってやり直せますか？", "送信に失敗した後で入力画面から再度送信する"},
	{"consistency", "同じ結果 経路間 一貫性", "異なる経路でも同じ条件なら同じ結果になりますか？", "同じ条件で二つの画面から申請する"},
	{"checkout", "在庫 残席 販売 購入 注文", "決済に成功し、在庫が足りるときだけ注文数の全量を引き当てますか？", "残り1個のときに2個を注文する"},
	{"renewal", "月額 定期課金 サブスク 契約更新", "解約済みや入金済みの期間は請求せず、決済成功時に一度だけ全額を受け取りますか？", "入金済みの月を再処理する"},
	{"refund", "返金 払い戻 払戻 キャンセル 取り消 取消", "返金を扱い、累計の返金額を入金額以内に制限しますか？", "一部返金後に元の全額を返金しようとする"},
	{"retry", "再送 再試行 リトライ 二重 重複 一度だけ 1回だけ 決済 支払い キャンセル 返金", "同じ要求を再送すると初回と同じ結果が返り、確定は一度だけですか？", "応答を受け取れず、同じ要求を再送する"},
	{"redelivery", "再配信 再配送 重複配信 メッセージ配信", "同じ要求IDの配信履歴で入力と結果が一致し、確定は一度だけですか？", "同じメッセージをもう一度配信する"},
	{"atomicity", "失敗 中断 一括 途中 ロールバック キャンセル 取り消 取消", "更新に成功すれば予定した値が残り、失敗すれば変更前の値が残りますか？", "一部の項目を更新した時点で処理を中断する"},
	{"concurrency", "並行 同時 競合", "同時に受け付けた追加要求と、実際に保存した記録が一対一に対応しますか？", "複数の追加要求を同時に送る"},
	{"history", "更新履歴 変更履歴 連番", "更新履歴の番号と変更前後の値が途切れずにつながりますか？", "連続する更新の途中の記録を抜く"},
	{"integrity", "参照先 一意 外部キー 主キー", "各行に重複しないキーと有効な参照先が必要ですか？", "同じキーの行を二つ登録する"},
	{"access", "本人 所有者 委任 注文者 権限 キャンセル 取り消 取消", "有効なセッションを持つ認証済みの本人か委任先にだけ操作を許可しますか？", "委任されていない別の人が操作する"},
	{"session", "セッション ログイン ログアウト 失効", "操作のたびにセッションの発行先、期限、失効を確認しますか？", "ログアウト後に同じセッションで操作する"},
	{"roles", "権限 役割 ロール別 管理者 担当者", "対象の範囲で必要な役割を持つ人に限り操作を許可しますか？", "別の範囲でだけ役割を持つ人が操作する"},
	{"tenant", "所属 組織 テナント チーム", "所属している組織のデータだけを操作できますか？", "所属していない組織を指定する"},
	{"response", "閲覧 公開 表示 返却 見られ 読める", "閲覧できる対象と項目だけを返しますか？", "一部の項目だけを読める人が詳細を開く"},
	{"privacy", "非公開 秘密 機密 個人情報", "秘密の値だけを変えても他の人から見える結果は変わりませんか？", "非公開の値だけが異なる二つの結果を比べる"},
	{"write", "編集 書き込 更新可能 変更でき", "変更を許可した項目だけが書き換わりますか？", "編集できない項目を含めて保存する"},
	{"text", "テキスト表示 文字列として プレーンテキスト", "入力を文字列のまま表示し、子要素を作らない箇所ですか？", "タグに見える文字列を表示する"},
	{"sql", "SQL クエリ", "入力を引数で渡し、値を変えてもSQL文と引数の数は変わりませんか？", "異なる入力で同じ検索を実行する"},
	{"rails", "Rails", "Railsの更新範囲、保存結果、一覧の公開範囲とSQL回数をまとめて調べますか？", "編集できない項目を送信し、更新後の一覧を読む"},
	{"security", "セキュリティ", "SQL、本人か委任先への応答、テキスト表示をまとめて調べますか？", "別の利用者から同じデータを検索する"},
}

type Candidate struct {
	Profile  string `json:"profile"`
	Question string `json:"question"`
	Scenario string `json:"scenario"`
	Word     string `json:"word"`
	Line     int    `json:"line"`
}

// Discover suggests each plan once, citing the first matching line.
func Discover(source string) []Candidate {
	return discover(source, false)
}

// DiscoverLines reports one match per profile and line, using keyword order.
func DiscoverLines(source string) []Candidate {
	return discover(source, true)
}

func discover(source string, all bool) []Candidate {
	result := []Candidate{}
	lines := strings.Split(source, "\n")
nextTopic:
	for _, t := range topics {
		words := strings.Fields(t.words)
		for i, line := range lines {
			for _, word := range words {
				if strings.Contains(line, word) {
					result = append(result, Candidate{"std:" + t.name, t.question, t.scenario, word, i + 1})
					if !all {
						continue nextTopic
					}
					break
				}
			}
		}
	}
	return result
}
