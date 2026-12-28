# Build and install zenread: the Zenread app, with its binary also on PATH as a CLI.
PREFIX ?= $(HOME)/bin
APPDIR ?= /Applications
VERSION ?= 0.1.0
BUILD_NUMBER ?= $(shell git rev-list --count HEAD 2>/dev/null || echo 1)
# A Developer ID identity signs for distribution; "-" signs ad hoc, which is enough for this Mac.
SIGN_IDENTITY ?= -

APP_NAME = Zenread
APP = build/$(APP_NAME).app
BIN = build/zenread

.PHONY: build debug app install uninstall icon test fmt lint clean

# Blood links against the newest SDK, which opts AppKit and WebKit into that SDK's behaviour
# (WebKit's scrollers, for one). The binary records SDK 14.0 instead, as the Swift build did,
# so the app looks and behaves the same; it still needs macOS 15, Blood's minimum.
build:
	mkdir -p build
	blood build zenread.main --release -o "$(BIN)"
	vtool -set-build-version macos 15.0 14.0 -replace -output "$(BIN)" "$(BIN)"

debug:
	mkdir -p build
	blood build zenread.main --dev -o build/zenread-debug

# A signed build/Zenread.app for Apple silicon.
app: build
	rm -rf "$(APP)"
	mkdir -p "$(APP)/Contents/MacOS" "$(APP)/Contents/Resources"
	cp "$(BIN)" "$(APP)/Contents/MacOS/zenread"
	cp App/Info.plist "$(APP)/Contents/Info.plist"
	plutil -replace CFBundleShortVersionString -string "$(VERSION)" "$(APP)/Contents/Info.plist"
	plutil -replace CFBundleVersion -string "$(BUILD_NUMBER)" "$(APP)/Contents/Info.plist"
	printf 'APPL????' > "$(APP)/Contents/PkgInfo"
	cp App/Assets.car App/AppIcon.icns "$(APP)/Contents/Resources/"
	codesign --force --options runtime $(if $(filter -,$(SIGN_IDENTITY)),,--timestamp) \
		--sign "$(SIGN_IDENTITY)" "$(APP)"
	codesign --verify --strict "$(APP)"

# The app goes in APPDIR, and PREFIX gets a zenread command for the terminal. That is a
# script that execs the app's binary rather than a symlink to it: macOS only treats the
# process as the app (its name, icon and bundle ID) when the binary runs from its real path.
# The old file is removed first, so writing the script never follows a symlink into the app.
install: app
	mkdir -p "$(APPDIR)" "$(PREFIX)"
	rm -rf "$(APPDIR)/$(APP_NAME).app"
	ditto "$(APP)" "$(APPDIR)/$(APP_NAME).app"
	rm -f "$(PREFIX)/zenread"
	printf '#!/bin/sh\nexec "%s" "$$@"\n' "$(APPDIR)/$(APP_NAME).app/Contents/MacOS/zenread" \
		> "$(PREFIX)/zenread"
	chmod 755 "$(PREFIX)/zenread"

uninstall:
	rm -rf "$(APPDIR)/$(APP_NAME).app"
	rm -f "$(PREFIX)/zenread"

# Recompiles App/Assets.car and App/AppIcon.icns from App/AppIcon.icon. Needs Xcode 26 or
# later; the results are committed so `make app` does not. actool resolves relative paths
# against its daemon's directory, so every path is absolute.
icon:
	mkdir -p build
	xcrun actool "$(CURDIR)/App/AppIcon.icon" --compile "$(CURDIR)/App" \
		--app-icon AppIcon --include-all-app-icons --platform macosx --target-device mac \
		--minimum-deployment-target 14.0 --enable-on-demand-resources NO \
		--development-region en --output-format human-readable-text --errors --warnings \
		--output-partial-info-plist "$(CURDIR)/build/icon-partial.plist"
	rm -f build/icon-partial.plist

test:
	blood test

# Blood has no separate formatter: its lints cover style, and --fix applies their fixes.
fmt:
	blood lint --fix src

lint:
	blood lint src

clean:
	rm -rf build
