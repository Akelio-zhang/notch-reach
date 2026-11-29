APP := build/拾栏.app
CONTENTS := $(APP)/Contents
SWIFT := xcrun swiftc -swift-version 5 -module-cache-path .build/modules
SWIFTC := $(SWIFT) -target $(shell uname -m)-apple-macos14.0
VERSION := $(shell /usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Info.plist)
RELEASE := .build/release
RELEASE_APP := $(RELEASE)/拾栏.app
ZIP := build/release/notch-reach-$(VERSION)-macos-universal.zip

.PHONY: app test release
app: $(APP)/Contents/_CodeSignature/CodeResources

$(CONTENTS)/MacOS/BarPocket: $(wildcard Sources/*.swift) Makefile
	@mkdir -p "$(CONTENTS)/MacOS"
	$(SWIFTC) -O -parse-as-library Sources/*.swift -o "$(CONTENTS)/MacOS/BarPocket"

$(CONTENTS)/Resources/BarPocket.icns: Tools/Icon.swift
	@mkdir -p "$(CONTENTS)/Resources" .build/BarPocket.iconset
	xcrun swift -module-cache-path .build/modules Tools/Icon.swift .build/BarPocket.iconset
	iconutil -c icns .build/BarPocket.iconset -o "$@"

$(CONTENTS)/_CodeSignature/CodeResources: $(CONTENTS)/MacOS/BarPocket $(CONTENTS)/Resources/BarPocket.icns Info.plist
	cp Info.plist "$(CONTENTS)/Info.plist"
	codesign --force --sign - "$(APP)"
	codesign --verify --strict "$(APP)"

test:
	@mkdir -p .build
	$(SWIFTC) -parse-as-library Sources/MenuBarLayout.swift Sources/MenuExtras.swift Tests/MenuExtrasTests.swift -o .build/MenuExtrasTests
	.build/MenuExtrasTests

release: $(ZIP)

$(RELEASE)/%/BarPocket: $(wildcard Sources/*.swift) Makefile
	@mkdir -p "$(@D)"
	$(SWIFT) -target $*-apple-macos14.0 -O -parse-as-library Sources/*.swift -o "$@"

$(ZIP): $(RELEASE)/arm64/BarPocket $(RELEASE)/x86_64/BarPocket $(CONTENTS)/Resources/BarPocket.icns Info.plist
	@mkdir -p "$(RELEASE_APP)/Contents/MacOS" "$(RELEASE_APP)/Contents/Resources" "$(@D)"
	xcrun lipo -create "$(RELEASE)/arm64/BarPocket" "$(RELEASE)/x86_64/BarPocket" -output "$(RELEASE_APP)/Contents/MacOS/BarPocket"
	cp Info.plist "$(RELEASE_APP)/Contents/"
	cp "$(CONTENTS)/Resources/BarPocket.icns" "$(RELEASE_APP)/Contents/Resources/"
	codesign --force --sign - "$(RELEASE_APP)"
	codesign --verify --strict --all-architectures "$(RELEASE_APP)"
	ditto -c -k --norsrc --noextattr --noqtn --keepParent "$(RELEASE_APP)" "$@"
