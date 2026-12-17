.PHONY: build test lint

build:
	lake build
	go build -o bin/j2l ./cmd/j2l
	cp .lake/build/bin/j2l bin/j2l-core

lint:
	bash scripts/lint-lines.sh

test: lint build
	bash tests/lint-lines.sh
	go test -count=1 -v ./...
	bash test.sh
