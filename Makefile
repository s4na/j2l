.PHONY: build test

build:
	lake build
	go build -o bin/jpl ./cmd/jpl
	cp .lake/build/bin/jpl bin/jpl-core

test: build
	go test -count=1 -v ./...
	bash test.sh
