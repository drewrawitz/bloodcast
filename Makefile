APP := build/Bloodcast.app

.PHONY: test-features panel-library benchmark test-system test-developer app run switch switch-installed test test-calculator test-clipboard test-emoji test-ports
app: build/Bloodcast.icns
	blood build
	mkdir -p $(APP)/Contents/MacOS
	mkdir -p $(APP)/Contents/Resources
	cp build/Bloodcast.icns resources/emoji.tsv resources/emoji-license.txt $(APP)/Contents/Resources/
	cp resources/Info.plist $(APP)/Contents/
	cp bloodcast $(APP)/Contents/MacOS/Bloodcast.new
	mv -f $(APP)/Contents/MacOS/Bloodcast.new $(APP)/Contents/MacOS/Bloodcast
	@set -eu; cert="$$HOME/Library/Application Support/Bloodcast/signing.pem"; id=-; \
	if test -e "$$cert" || test -L "$$cert"; then \
		name=$$(/usr/bin/openssl x509 -in "$$cert" -noout -subject -issuer -nameopt RFC2253); \
		expected=$$(printf 'subject= CN=Bloodcast Local Development\nissuer= CN=Bloodcast Local Development'); \
		if test "$$name" != "$$expected"; then echo "Refusing non-Bloodcast signing identity" >&2; exit 1; fi; \
		id=$$(/usr/bin/openssl x509 -in "$$cert" -noout -fingerprint -sha1 | cut -d= -f2 | tr -d ':'); \
		test "$${#id}" = 40; \
	fi; \
	/usr/bin/codesign --force --sign "$$id" $(APP)
	codesign --verify --strict $(APP)

run: app
	open $(APP)

switch:
	bin/bloodcast dev

switch-installed:
	bin/bloodcast stable

test:
	blood test
	blood check
	blood lint
	clang -fobjc-arc -Wall -Wextra -Werror -fsyntax-only mac.m LauncherApps.m LauncherSearch.m LauncherAudio.m LauncherTimers.m LauncherPorts.m LauncherFiles.m LauncherNavigation.m AudioDevices.m SystemPanes.m DeveloperTools.m Cron.m Units.m DateTime.m Ports.m EmojiPicker.m EmojiCatalog.m Project.m Settings.m Snippets.m ConfigListView.m ApplicationsView.m Shortcut.m AppConfig.m AppIndex.m Clipboard.m Toast.m
	mkdir -p build
	clang -fobjc-arc -Wall -Wextra -Werror -framework Foundation Units.m DateTime.m tests/CalculatorTests.m -o build/CalculatorTests
	build/CalculatorTests
	clang -fobjc-arc -Wall -Wextra -Werror -framework AppKit DeveloperTools.m Cron.m tests/DeveloperToolsTests.m -o build/DeveloperToolsTests
	build/DeveloperToolsTests
	clang -fobjc-arc -Wall -Wextra -Werror -framework AppKit Shortcut.m AppConfig.m tests/AppConfigTests.m -o build/AppConfigTests
	build/AppConfigTests
	clang -fobjc-arc -Wall -Wextra -Werror -framework AppKit Project.m Toast.m tests/ProjectTests.m -o build/ProjectTests
	build/ProjectTests
	clang -fobjc-arc -Wall -Wextra -Werror -framework AppKit -framework Carbon -framework ApplicationServices Snippets.m ConfigListView.m AppConfig.m Shortcut.m tests/SnippetTests.m -o build/SnippetTests
	build/SnippetTests
	clang -fobjc-arc -Wall -Wextra -Werror -framework Foundation -framework ServiceManagement tests/LoginItemTests.m -o build/LoginItemTests
	build/LoginItemTests
	clang -fobjc-arc -Wall -Wextra -Werror -framework Foundation AppIndex.m tests/AppIndexTests.m -o build/AppIndexTests
	build/AppIndexTests
	clang -fobjc-arc -Wall -Wextra -Werror -framework Foundation -framework CoreText EmojiCatalog.m tests/EmojiCatalogTests.m -o build/EmojiCatalogTests
	build/EmojiCatalogTests

panel-library:
	mkdir -p build
	blood build --emit cdylib -o build/libBloodcast.dylib

test-features: panel-library
	clang -fobjc-arc -Wall -Wextra -Werror -framework AppKit tests/LauncherFeatureTests.m build/libBloodcast.dylib -Wl,-rpath,@executable_path -o build/LauncherFeatureTests
	build/LauncherFeatureTests

test-system: panel-library
	clang -fobjc-arc -Wall -Wextra -Werror -framework AppKit tests/SystemPanelTests.m build/libBloodcast.dylib -Wl,-rpath,@executable_path -o build/SystemPanelTests
	build/SystemPanelTests

test-developer: panel-library
	clang -fobjc-arc -Wall -Wextra -Werror -framework AppKit tests/DeveloperPanelTests.m build/libBloodcast.dylib -Wl,-rpath,@executable_path -o build/DeveloperPanelTests
	build/DeveloperPanelTests

test-calculator: panel-library
	clang -fobjc-arc -Wall -Wextra -Werror -framework AppKit tests/CalculatorPanelTests.m build/libBloodcast.dylib -Wl,-rpath,@executable_path -o build/CalculatorPanelTests
	build/CalculatorPanelTests

test-emoji: panel-library
	clang -fobjc-arc -Wall -Wextra -Werror -framework AppKit tests/EmojiPickerTests.m build/libBloodcast.dylib -Wl,-rpath,@executable_path -o build/EmojiPickerTests
	build/EmojiPickerTests

test-clipboard:
	mkdir -p build
	clang -fobjc-arc -Wall -Wextra -Werror -framework AppKit -framework ImageIO -lsqlite3 Clipboard.m tests/ClipboardTests.m -o build/ClipboardTests
	build/ClipboardTests

test-ports: panel-library
	clang -fobjc-arc -Wall -Wextra -Werror -framework AppKit Ports.m Project.m Toast.m tests/PortsTests.m -o build/PortsTests
	build/PortsTests
	clang -fobjc-arc -Wall -Wextra -Werror -framework AppKit tests/PortsPanelTests.m build/libBloodcast.dylib -Wl,-rpath,@executable_path -o build/PortsPanelTests
	build/PortsPanelTests

build/Bloodcast.icns: resources/Bloodcast.png
	mkdir -p build/Bloodcast.iconset
	set -e; for size in 16 32 128 256 512; do \
		sips -z $$size $$size $< --out build/Bloodcast.iconset/icon_$${size}x$$size.png >/dev/null; \
		sips -z $$((size*2)) $$((size*2)) $< --out build/Bloodcast.iconset/icon_$${size}x$${size}@2x.png >/dev/null; \
	done
	iconutil -c icns build/Bloodcast.iconset -o $@

benchmark: panel-library
	clang -fobjc-arc -Wall -Wextra -Werror -framework AppKit tests/SearchBenchmark.m build/libBloodcast.dylib -Wl,-rpath,@executable_path -o build/SearchBenchmark
	build/SearchBenchmark
