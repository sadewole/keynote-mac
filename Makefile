.PHONY: build test app run clean

build:
	swift build

test:
	swift test

app:
	./scripts/build_app.sh

run: app
	open build/Keynote.app

clean:
	rm -rf .build build
