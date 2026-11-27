APP := build/MacTune.app

.PHONY: all app run run-demo clean icon

all: app

app:
	@./scripts/build-app.sh

run: app
	@open "$(APP)"

run-demo: app
	@MACTUNE_DEMO=1 "$(APP)/Contents/MacOS/MacTune"

icon:
	@rm -rf build/AppIcon.iconset
	@swift scripts/make-icon.swift build/AppIcon.iconset
	@iconutil -c icns build/AppIcon.iconset -o Resources/AppIcon.icns
	@echo "Wrote Resources/AppIcon.icns"

clean:
	@rm -rf build
