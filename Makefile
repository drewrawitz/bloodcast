APP := build/Bloodcast.app

.PHONY: app run switch switch-installed test test-clipboard
app: build/Bloodcast.icns
	blood build
	mkdir -p $(APP)/Contents/MacOS
	mkdir -p $(APP)/Contents/Resources
	cp build/Bloodcast.icns $(APP)/Contents/Resources/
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

# Only explicit switches end a session. Ordinary duplicate launches do nothing.
switch: app
switch switch-installed:
	@set -eu; workspace="$(CURDIR)/$(APP)"; installed="$$HOME/Applications/Bloodcast.app"; \
	target="$$workspace"; if test "$@" = switch-installed; then target="$$installed"; fi; \
	codesign --verify --strict "$$target"; \
	for pid in $$(pgrep -x -u "$$(id -u)" Bloodcast || true); do \
		case "$$(ps -p "$$pid" -o comm=)" in \
			"$$workspace/Contents/MacOS/Bloodcast"|"$$installed/Contents/MacOS/Bloodcast") \
				kill -TERM "$$pid"; \
				for i in {1..50}; do kill -0 "$$pid" 2>/dev/null || break; sleep 0.1; done; \
				if kill -0 "$$pid" 2>/dev/null; then echo "Quit Bloodcast first"; exit 1; fi ;; \
		esac; \
	done; \
	open "$$target"

test:
	blood test
	blood check
	blood lint
	clang -fobjc-arc -Wall -Wextra -Werror -fsyntax-only mac.m Settings.m Snippets.m SnippetsView.m ApplicationsView.m Shortcut.m AppConfig.m AppIndex.m Clipboard.m Toast.m
	mkdir -p build
	clang -fobjc-arc -Wall -Wextra -Werror -framework AppKit Shortcut.m AppConfig.m tests/AppConfigTests.m -o build/AppConfigTests
	build/AppConfigTests
	clang -fobjc-arc -Wall -Wextra -Werror -framework AppKit -framework Carbon -framework ApplicationServices Snippets.m tests/SnippetTests.m -o build/SnippetTests
	build/SnippetTests
	clang -fobjc-arc -Wall -Wextra -Werror -framework Foundation -framework ServiceManagement tests/LoginItemTests.m -o build/LoginItemTests
	build/LoginItemTests
	clang -fobjc-arc -Wall -Wextra -Werror -framework Foundation AppIndex.m tests/AppIndexTests.m -o build/AppIndexTests
	build/AppIndexTests

test-clipboard:
	mkdir -p build
	clang -fobjc-arc -Wall -Wextra -Werror -framework AppKit -framework ImageIO -lsqlite3 Clipboard.m tests/ClipboardTests.m -o build/ClipboardTests
	build/ClipboardTests

build/Bloodcast.icns: resources/Bloodcast.png
	mkdir -p build/Bloodcast.iconset
	set -e; for size in 16 32 128 256 512; do \
		sips -z $$size $$size $< --out build/Bloodcast.iconset/icon_$${size}x$$size.png >/dev/null; \
		sips -z $$((size*2)) $$((size*2)) $< --out build/Bloodcast.iconset/icon_$${size}x$${size}@2x.png >/dev/null; \
	done
	iconutil -c icns build/Bloodcast.iconset -o $@
