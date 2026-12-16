.PHONY: build test lint

build:
	lake build
	go build -o bin/jpl ./cmd/jpl
	cp .lake/build/bin/jpl bin/jpl-core

lint:
	bash scripts/lint-lines.sh

test: lint build
	bash tests/lint-lines.sh
	go test -count=1 -v ./...
	bash test.sh
