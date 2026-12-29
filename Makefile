APP := .build/TanuIME.app
CONTENTS := $(APP)/Contents
RES := $(CONTENTS)/Resources
DEST := $(HOME)/Library/Input Methods/TanuIME.app

.PHONY: app install test
app: test
	mkdir -p $(CONTENTS)/MacOS $(RES)/ja.lproj
	cp .build/release/TanuIME $(CONTENTS)/MacOS/
	mkdir -p $(CONTENTS)/Frameworks
	ditto .build/release/llama.framework $(CONTENTS)/Frameworks/llama.framework
	codesign --force --sign - $(CONTENTS)/Frameworks/llama.framework
	install_name_tool -add_rpath @executable_path/../Frameworks $(CONTENTS)/MacOS/TanuIME
	ditto .build/release/*WithDefaultDictionary.bundle/Dictionary $(RES)/Dictionary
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
	ditto $(APP) "$(DEST)"
	codesign --verify --strict "$(DEST)"
