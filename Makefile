APP := .build/TanuIME.app
CONTENTS := $(APP)/Contents
RES := $(CONTENTS)/Resources
DEST := $(HOME)/Library/Input Methods/TanuIME.app

.PHONY: app install test
app: test
	test "$(APP)" = ".build/TanuIME.app"
	rm -rf "$(APP)"
	mkdir -p $(CONTENTS)/MacOS $(RES)/ja.lproj
	cp .build/release/TanuIME $(CONTENTS)/MacOS/
	# The p directory is only used for post-composition predictions.
	rsync -a --exclude='/p/' --exclude='.gitkeep' .build/release/*WithDefaultDictionary.bundle/Dictionary/ $(RES)/Dictionary/
	install -m 644 .build/checkouts/AzooKeyKanaKanjiConverter/Sources/*WithDefaultDictionary/azooKey_dictionary_storage/LICENSE $(RES)/Dictionary-LICENSE
	install -m 644 Scripts/Lua-LICENSE $(RES)/Lua-LICENSE
	swift Scripts/Bundle.swift $(CONTENTS)
	plutil -lint $(CONTENTS)/Info.plist
	codesign --force --sign - $(APP)
	codesign --verify --strict $(APP)
	$(CONTENTS)/MacOS/TanuIME --convert nihongo | grep 日本語

test:
	swift test -c release

install: app
	test "$$(basename "$(DEST)")" = TanuIME.app && test ! -L "$(DEST)"
	mkdir -p "$(DEST)"
	rsync -ac --delete "$(APP)/" "$(DEST)/"
	codesign --verify --strict "$(DEST)"
