package kernel_test

import (
	"encoding/json"
	"strings"
	"testing"

	"github.com/s4na/japanese2lean/kernel"
	"github.com/s4na/japanese2lean/libraries"
)

func TestLibrary(t *testing.T) {
	lib, err := kernel.Load(append(libraries.Names(), "../examples/framework/sales.jpllib"), libraries.Read)
	if err != nil {
		t.Fatal(err)
	}
	for _, tc := range []struct{ name, row, want string }{
		{"販売.返金", `{"決済額":9007199254740992,"明細":[{"番号":"a","金額":9007199254740993}]}`, "保証"},
		{"販売.返金", `{"決済額":100,"明細":[{"番号":"a","金額":30},{"番号":"a","金額":20}]}`, "保証"},
		{"販売.返金", `{"決済額":100,"明細":[{"番号":"a","金額":30},{"番号":"b","金額":70}]}`, ""},
		{"販売.仮予約", `{"定員":5,"販売済み":-1,"仮予約":2,"残席":4}`, "前提"},
		{"Web.組織の分離", `{"人":"a","組織":"b","所属一覧":[{"利用者":"a","組織":"c"}],"許可":true}`, "保証"},
		{"Web.セッション", `{"発行時刻":1,"期限":3,"現在":3,"失効済み":false,"許可":true}`, "保証"},
		{"Web.ログアウト", `{"現在の状態":"継続","許可":false}`, "?"},
		{"基盤.設定の維持", `{"設定":{},"名前":"a","期待値":"b"}`, "保証"},
		{"基盤.依存先", `{"必要":["a","a"],"存在する":["a"]}`, "?"},
		{"DB.一括更新", `{"成功":false,"変更前":{"a":1},"変更後":{"a":2},"期待値":{"a":2}}`, "保証"},
		{"Web.保護対象の操作", `{"認証済み":true,"本人":false,"委任済み":true,"許可":true}`, ""},
		{"Web.保護対象の操作", `{"認証済み":false,"本人":true,"委任済み":false,"許可":true}`, "保証"},
	} {
		t.Run(tc.name, func(t *testing.T) {
			var row map[string]any
			d := json.NewDecoder(strings.NewReader(tc.row))
			d.UseNumber()
			if e := d.Decode(&row); e != nil {
				t.Fatal(e)
			}
			issues, e := lib[tc.name].Check(row)
			got := ""
			if e != nil {
				got = "?"
			} else if len(issues) > 0 {
				got = issues[0].Kind
			}
			if got != tc.want {
				t.Fatal(tc, issues, e)
			}
		})
	}
}

func TestInvalid(t *testing.T) {
	for _, src := range []string{
		"概念 席\n制約 true", "概念 席\n属性 数 整数",
		"概念 席\n属性 数 整数\n属性 数 整数\n制約 数 == 0",
		"概念 席\n属性 数 整数\n制約 数 == 0\n属性 枠 整数",
		"概念 席\n属性 数 整数\n制約 数", "概念 席\n属性 数 整数\n制約 数 == 不明",
		"概念 席\n属性 数 整数\n前提 数 > 0\n制約 true",
		"概念 席\n属性 operation 文字列\n制約 true", "性質 席(数 整数)\n制約 true",
		"読込 x", "性質 値(a 整数)\n適用 値(a)", "単位 円\n単位 枚\n性質 混在(a 円, b 枚)\n保証 a == b",
		"性質 x(a 整数)\n保証 b == 0", "関数 f(a 整数)\n返す f(a)", "性質 x(a 整数)\n前提 true",
		"性質 x(a 集合[整数])\n保証 すべて(a, a, true)", "性質 x(a 整数)\n保証 a + 1",
	} {
		_, err := kernel.Load([]string{"x"}, func(from, path string) (string, string, error) { return "x", "ライブラリ L\n" + src, nil })
		if err == nil {
			t.Fatalf("accepted %q", src)
		}
	}
}
