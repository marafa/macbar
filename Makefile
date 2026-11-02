APP_NAME   := MacBar
BUILD_DIR  := build
APP        := $(BUILD_DIR)/$(APP_NAME).app
INSTALL_TO ?= $(HOME)/Applications
IDENTITY   ?= MacBar Local Signing
CONFIG     ?= release

.PHONY: all build app sign install run test cert clean

all: app

build:
	swift build -c $(CONFIG)

app: build
	rm -rf "$(APP)"
	mkdir -p "$(APP)/Contents/MacOS" "$(APP)/Contents/Resources"
	cp "$$(swift build -c $(CONFIG) --show-bin-path)/$(APP_NAME)" "$(APP)/Contents/MacOS/$(APP_NAME)"
	cp Support/Info.plist "$(APP)/Contents/Info.plist"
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

test:
	swift test

cert:
	scripts/create-signing-cert.sh "$(IDENTITY)"

clean:
	rm -rf .build "$(BUILD_DIR)"
