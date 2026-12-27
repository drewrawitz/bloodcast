APP := build/Bloodcast.app

.PHONY: app run test test-clipboard
app: build/Bloodcast.icns
	blood build
	mkdir -p $(APP)/Contents/MacOS
	mkdir -p $(APP)/Contents/Resources
	cp build/Bloodcast.icns $(APP)/Contents/Resources/
	cp resources/Info.plist $(APP)/Contents/
	cp bloodcast $(APP)/Contents/MacOS/Bloodcast.new
	mv -f $(APP)/Contents/MacOS/Bloodcast.new $(APP)/Contents/MacOS/Bloodcast
	codesign --force --sign - $(APP)
	codesign --verify --strict $(APP)

run: app
	open $(APP)

test:
	blood test
	blood check
	blood lint
	clang -fobjc-arc -Wall -Wextra -Werror -fsyntax-only mac.m Settings.m ApplicationsView.m Shortcut.m AppConfig.m AppIndex.m Clipboard.m Toast.m
	mkdir -p build
	clang -fobjc-arc -Wall -Wextra -Werror -framework AppKit Shortcut.m AppConfig.m tests/AppConfigTests.m -o build/AppConfigTests
	build/AppConfigTests
	clang -fobjc-arc -Wall -Wextra -Werror -framework Foundation -framework ServiceManagement tests/LoginItemTests.m -o build/LoginItemTests
	build/LoginItemTests
	clang -fobjc-arc -Wall -Wextra -Werror -framework Foundation AppIndex.m tests/AppIndexTests.m -o build/AppIndexTests
	build/AppIndexTests

test-clipboard:
	mkdir -p build
	clang -fobjc-arc -Wall -Wextra -Werror -framework AppKit -framework ImageIO Clipboard.m tests/ClipboardTests.m -o build/ClipboardTests
	build/ClipboardTests

build/Bloodcast.icns: resources/Bloodcast.png
	mkdir -p build/Bloodcast.iconset
	set -e; for size in 16 32 128 256 512; do \
		sips -z $$size $$size $< --out build/Bloodcast.iconset/icon_$${size}x$$size.png >/dev/null; \
		sips -z $$((size*2)) $$((size*2)) $< --out build/Bloodcast.iconset/icon_$${size}x$${size}@2x.png >/dev/null; \
	done
	iconutil -c icns build/Bloodcast.iconset -o $@
