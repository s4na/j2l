// The demo takes named business events and emits the JSON each reader would see.
package main

import (
	"encoding/json"
	"os"
)

type post struct {
	Body string `json:"body"`
	Memo string `json:"memo,omitempty"`
}

type view struct {
	List   []post `json:"list"`
	Detail *post  `json:"detail"`
}

func render(item post, scope, reader string, member bool) view {
	result := view{List: []post{}}
	owner := reader == "owner"
	shared := scope == "team" && reader == "peer" && member
	if !owner && scope != "public" && !shared {
		return result
	}
	if !owner {
		item.Memo = ""
	}
	result.List = append(result.List, item)
	result.Detail = &item
	return result
}

func run(item post, events []string) map[string]view {
	scope, member := "private", true
	for _, event := range events {
		switch event {
		case "一般公開":
			scope = "public"
		case "チームに共有":
			scope = "team"
		case "本人だけに戻す", "復元":
			scope = "private"
		case "ごみ箱に移す":
			scope = "trash"
		case "共有相手がチームを抜ける":
			member = false
		case "共有相手がチームに戻る":
			member = true
		default:
			panic(event)
		}
	}
	out := map[string]view{}
	for _, reader := range []string{"owner", "peer", "other", "guest"} {
		out[reader] = render(item, scope, reader, member)
	}
	return out
}

func main() {
	var input struct {
		Paths [][]string `json:"paths"`
		Post  post       `json:"post"`
	}
	if err := json.NewDecoder(os.Stdin).Decode(&input); err != nil {
		panic(err)
	}
	var output []map[string]view
	for _, events := range input.Paths {
		output = append(output, run(input.Post, events))
	}
	if err := json.NewEncoder(os.Stdout).Encode(output); err != nil {
		panic(err)
	}
}
