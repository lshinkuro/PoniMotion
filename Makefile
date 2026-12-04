.PHONY: check app dmg run

VERSION := $(shell cat VERSION)

check:
	swift test
	swift build
	.build/debug/PoniMotion selftest

app:
	swift build -c release
	scripts/bundle.sh $(VERSION)

dmg: app
	scripts/dmg.sh $(VERSION)

run: app
	open .build/PoniMotion.app
