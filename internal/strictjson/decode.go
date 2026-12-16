// Package strictjson decodes JSON evidence without silently merging object
// members or losing precision on integer values.
package strictjson

import (
	"bytes"
	"encoding/json"
	"fmt"
	"reflect"
	"strings"
	"unicode/utf8"
)

// Decode matches struct fields exactly. The wire structs have named, tagged
// fields. Map keys and arbitrary JSON values remain case-sensitive user data.
func Decode(data []byte, dst any) error { return decode(data, dst, false) }

// Project also accepts unrelated fields, for externally defined formats such
// as Terraform plans. A case variant of a known field is still ambiguous.
func Project(data []byte, dst any) error { return decode(data, dst, true) }

func decode(data []byte, dst any, project bool) error {
	if !utf8.Valid(data) {
		return fmt.Errorf("JSON は UTF-8 で指定してください")
	}
	// Token does not apply the decoder's nesting limit across calls. Bound
	// recursion before walking keys, and reject trailing data in the same pass.
	if !json.Valid(data) {
		return fmt.Errorf("JSON の構文か入れ子の深さを確認してください")
	}
	d := json.NewDecoder(bytes.NewReader(data))
	d.UseNumber()
	if err := check(d, reflect.TypeOf(dst).Elem(), project); err != nil {
		return err
	}
	d = json.NewDecoder(bytes.NewReader(data))
	d.UseNumber()
	return d.Decode(dst)
}

// Inspect each key before encoding/json can overwrite or merge its value.
// A nil type denotes the contents of an open map or an unknown field.
func check(d *json.Decoder, typ reflect.Type, project bool) error {
	token, err := d.Token()
	if err != nil {
		return err
	}
	if token == nil && typ != nil && typ.Kind() != reflect.Interface {
		return fmt.Errorf("JSON の %d バイト目に null は指定できません", d.InputOffset())
	}
	switch token {
	case json.Delim('{'):
		seen := map[string]bool{}
		for d.More() {
			key, err := d.Token()
			if err != nil {
				return err
			}
			name := key.(string)
			if seen[name] {
				return fmt.Errorf("JSON の %d バイト目でキーが重複しています", d.InputOffset())
			}
			seen[name] = true
			field, err := member(typ, name, project)
			if err != nil {
				return err
			}
			if err := check(d, field, project); err != nil {
				return err
			}
		}
	case json.Delim('['):
		var elem reflect.Type
		if typ != nil && typ.Kind() == reflect.Slice {
			elem = typ.Elem()
		}
		for d.More() {
			if err := check(d, elem, project); err != nil {
				return err
			}
		}
	default:
		return nil
	}
	_, err = d.Token()
	return err
}

func member(typ reflect.Type, key string, project bool) (reflect.Type, error) {
	if typ == nil || typ.Kind() != reflect.Struct {
		return nil, nil
	}
	for i := 0; i < typ.NumField(); i++ {
		f := typ.Field(i)
		if !f.IsExported() {
			continue
		}
		name, _, _ := strings.Cut(f.Tag.Get("json"), ",")
		if name == key {
			return f.Type, nil
		}
		if strings.EqualFold(name, key) {
			return nil, fmt.Errorf("JSON の項目名は %q と指定してください", name)
		}
	}
	if !project {
		return nil, fmt.Errorf("未定義の JSON 項目です %q", key)
	}
	return nil, nil
}
