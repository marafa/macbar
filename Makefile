APP_NAME   := MacBar
BUILD_DIR  := build
APP        := $(BUILD_DIR)/$(APP_NAME).app
INSTALL_TO ?= $(HOME)/Applications
IDENTITY   ?= MacBar Local Signing
CONFIG     ?= release
SWIFT_FLAGS ?=
DIST       := dist
VERSION    := $(shell /usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" Support/Info.plist)
BUILD_NUM  := $(shell git rev-list --count HEAD 2>/dev/null || echo 1)
RELEASE    := $(APP_NAME)-$(VERSION)-$(BUILD_NUM)

.PHONY: all build app sign install run test cert release cask clean

all: app

build:
	swift build -c $(CONFIG) $(SWIFT_FLAGS)

app: build
	rm -rf "$(APP)"
	mkdir -p "$(APP)/Contents/MacOS" "$(APP)/Contents/Resources"
	cp "$$(swift build -c $(CONFIG) $(SWIFT_FLAGS) --show-bin-path)/$(APP_NAME)" "$(APP)/Contents/MacOS/$(APP_NAME)"
	cp Support/Info.plist "$(APP)/Contents/Info.plist"
	/usr/libexec/PlistBuddy -c "Set CFBundleVersion $(BUILD_NUM)" "$(APP)/Contents/Info.plist"
	$(MAKE) sign

# Falls back to ad-hoc signing when the local identity is missing (run `make cert` once).
sign:
	@if security find-identity -p codesigning | grep -q "$(IDENTITY)"; then \
		codesign --force --sign "$(IDENTITY)" "$(APP)"; \
		echo "Signed with '$(IDENTITY)'"; \
	else \
		codesign --force --sign - "$(APP)"; \
		echo "warning: '$(IDENTITY)' not found, signed ad-hoc; permissions reset on every rebuild (run 'make cert')"; \
	fi

install: app
	mkdir -p "$(INSTALL_TO)"
	-pkill -x $(APP_NAME)
	rm -rf "$(INSTALL_TO)/$(APP_NAME).app"
	cp -R "$(APP)" "$(INSTALL_TO)/"
	@echo "Installed to $(INSTALL_TO)/$(APP_NAME).app"

run: install
	open "$(INSTALL_TO)/$(APP_NAME).app"

# Builds only the core test target, so it runs without Xcode.
test:
	swift build --target MacBarCoreTests
	swift test --skip-build

cert:
	scripts/create-signing-cert.sh "$(IDENTITY)"

# Universal (Apple silicon + Intel) build, packaged as a DMG and a zip for testers.
# Requires the local identity so testers' permission grants survive later builds.
release:
	@security find-identity -p codesigning | grep -q "$(IDENTITY)" || \
		{ echo "error: '$(IDENTITY)' not found; run 'make cert' first"; exit 1; }
	@test -z "$$(git status --porcelain)" || { echo "error: commit your changes before a release"; exit 1; }
	$(MAKE) test
	$(MAKE) app SWIFT_FLAGS="--arch arm64 --arch x86_64"
	codesign --verify --strict "$(APP)"
	rm -rf "$(DIST)/$(RELEASE)" "$(DIST)/$(RELEASE).dmg" "$(DIST)/$(RELEASE).zip"
	mkdir -p "$(DIST)/$(RELEASE)"
	cp -R "$(APP)" "$(DIST)/$(RELEASE)/"
	ln -s /Applications "$(DIST)/$(RELEASE)/Applications"
	cp Support/ReadMe.txt "$(DIST)/$(RELEASE)/Read Me First.txt"
	cp FAQ.md "$(DIST)/$(RELEASE)/FAQ.md"
	hdiutil create -quiet -volname "$(APP_NAME) $(VERSION)" -srcfolder "$(DIST)/$(RELEASE)" -ov -format UDZO "$(DIST)/$(RELEASE).dmg"
	cd "$(DIST)/$(RELEASE)" && ditto -c -k --keepParent "$(APP_NAME).app" "../$(RELEASE).zip"
	rm -rf "$(DIST)/$(RELEASE)"
	cd "$(DIST)" && shasum -a 256 "$(RELEASE).dmg" "$(RELEASE).zip" > "$(RELEASE).sha256"
	@cat "$(DIST)/$(RELEASE).sha256"

# After the release is published: point the Homebrew cask at it, then commit.
cask:
	scripts/bump-cask.sh

clean:
	rm -rf .build "$(BUILD_DIR)" "$(DIST)"
