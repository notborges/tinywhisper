# Tinywhisper: dictation for Apple Silicon Macs on the fstt speech-to-text engine.
#
#   make           build build/Tinywhisper.app
#   make run       build and open it
#   make install   copy it to /Applications
#   make icon      redraw Resources/AppIcon.icns from Tools/appicon.swift
#   make models    download and convert Cohere Transcribe 2 Nano and S1-mini into the app's Models folder
#                  (MODELS="cohere-nano parakeet-v3 parakeet-110m s1-mini" for others)
#                  The Models page can also download and delete models.
APP      := build/Tinywhisper.app
FSTT     := https://github.com/notborges/fstt.git
FSTT_REV := 011f97654d33757abba1906e3b396a5e7f56d39bd5f31ce0c74804c09562c887
MODELS   ?= cohere-nano s1-mini
DEST     := $(HOME)/Library/Application Support/Tinywhisper/Models
# The first Apple Development identity, else ad hoc. A stable identity keeps the microphone and Accessibility
# permissions across rebuilds.
SIGN     ?= $(or $(shell security find-identity -v -p codesigning 2>/dev/null | grep -m1 -o '"Apple Development[^"]*"' | tr -d '"'),-)

.PHONY: app run install models icon fstt clean
app: fstt
	swift build -c release --product tinywhisper
	$(MAKE) -C fstt build/fstt-convert
	rm -rf $(APP)
	mkdir -p $(APP)/Contents/MacOS $(APP)/Contents/Resources
	cp .build/release/tinywhisper fstt/build/fstt-convert $(APP)/Contents/MacOS/
	cp Resources/Info.plist $(APP)/Contents/
	cp Resources/AppIcon.icns $(APP)/Contents/Resources/
	codesign --force --sign "$(SIGN)" $(APP)/Contents/MacOS/fstt-convert
	codesign --force --sign "$(SIGN)" $(APP)

run: app
	open $(APP)

install: app
	rm -rf /Applications/.Tinywhisper.app.new
	cp -R $(APP) /Applications/.Tinywhisper.app.new
	rm -rf /Applications/Tinywhisper.app
	mv /Applications/.Tinywhisper.app.new /Applications/Tinywhisper.app

models: fstt
	$(MAKE) -C fstt $(MODELS)
	mkdir -p "$(DEST)"
	for m in $(MODELS); do \
		cp -c fstt/models/$$m.q8.fstt "$(DEST)/" 2>/dev/null || cp fstt/models/$$m.q8.fstt "$(DEST)/" || \
		{ echo "Could not copy $$m"; exit 1; }; \
	done

icon:
	rm -rf .build/AppIcon.iconset
	mkdir -p .build
	swiftc -O -o .build/appicon Tools/appicon.swift
	.build/appicon .build/AppIcon.iconset
	iconutil -c icns .build/AppIcon.iconset -o Resources/AppIcon.icns

# The engine, checked out at FSTT_REV.
fstt:
	@test -d fstt/.git || git clone -q $(FSTT) fstt
	@test "$$(git -C fstt rev-parse HEAD)" = "$(FSTT_REV)" || (git -C fstt fetch -q origin && git -C fstt checkout -q $(FSTT_REV))

clean:
	rm -rf .build build
