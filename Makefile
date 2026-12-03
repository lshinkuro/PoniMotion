.PHONY: check app dmg run

check:
	swift test
	swift build
	.build/debug/PoniMotion selftest

app:
	swift build -c release
	scripts/bundle.sh

dmg: app
	scripts/dmg.sh

run: app
	open .build/PoniMotion.app
