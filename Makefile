# mkwrite - a word processor in Free Pascal / Lazarus (started from the mkeditg editor core)
#   make        build build/mkwrite (needs Lazarus, BGRABitmap and BGRAControls, see README.md)
#   make win    cross-compile build/mkwrite.exe (64 bit Windows) on Linux (tools/cross-win64.sh)
#   make install    install into PREFIX (/usr/local; DESTDIR for packaging) with menu entry and icons
#   make deb        Debian package build/mkwrite_<version>_<arch>.deb (tools/mkdeb.sh)
#   make installer  cross-compile, then the Inno Setup installer under wine: installer/Output/mkwrite-<version>-setup.exe
#   make test   mkdoc's unit tests (model, ODT, layout, PDF, Markdown, HTML ...) and mkwrite's own (spelling, Google, templates, printing)
#   make clean
.DEFAULT_GOAL := all
# the document layer (text model, layout, file formats, PDF, helpers) is the project mkdoc, a git submodule (MKDOC=../mkdoc for a sibling checkout)
MKDOC ?= mkdoc
# the flat GUI units (menu, tabs, theme) are the project mkgui, a git submodule (MKGUI=../mkgui for a sibling checkout)
MKGUI ?= mkgui
# the LCL widgetset: only the native layer under the window (windows, keyboard, clipboard); the look is drawn by BGRA
ifeq ($(OS),Windows_NT)
WS ?= win32
else ifeq ($(shell uname -s),Darwin)
WS ?= cocoa
else
WS ?= gtk2
endif

all:
	mkdir -p build/gui-units
	lazbuild --ws=$(WS) --opt="-Fu$(abspath $(MKGUI))/src -Fi$(abspath $(MKGUI))/src" gui/mkwrite.lpi

win:
	tools/cross-win64.sh

PREFIX ?= /usr/local
DESTDIR ?=
install: build/mkwrite
	install -d $(DESTDIR)$(PREFIX)/bin $(DESTDIR)$(PREFIX)/share/doc/mkwrite $(DESTDIR)$(PREFIX)/share/applications $(DESTDIR)$(PREFIX)/share/icons/hicolor/scalable/apps
	install -m 755 build/mkwrite $(DESTDIR)$(PREFIX)/bin/mkwrite
	install -m 644 tools/mkwrite.desktop $(DESTDIR)$(PREFIX)/share/applications/mkwrite.desktop
	install -m 644 icons/mkwrite.svg $(DESTDIR)$(PREFIX)/share/icons/hicolor/scalable/apps/mkwrite.svg
	for n in 16 32 48 64 128 256; do install -d $(DESTDIR)$(PREFIX)/share/icons/hicolor/$${n}x$${n}/apps; \
	  install -m 644 icons/mkwrite-$$n.png $(DESTDIR)$(PREFIX)/share/icons/hicolor/$${n}x$${n}/apps/mkwrite.png; done
	install -m 644 README.md LICENSE $(DESTDIR)$(PREFIX)/share/doc/mkwrite/

uninstall:
	rm -f $(PREFIX)/bin/mkwrite $(PREFIX)/share/applications/mkwrite.desktop $(PREFIX)/share/icons/hicolor/scalable/apps/mkwrite.svg
	rm -f $(foreach n,16 32 48 64 128 256,$(PREFIX)/share/icons/hicolor/$(n)x$(n)/apps/mkwrite.png)
	rm -f $(PREFIX)/share/doc/mkwrite/README.md $(PREFIX)/share/doc/mkwrite/LICENSE

deb: build/mkwrite
	tools/mkdeb.sh

installer:
	tools/cross-win64.sh installer

.PHONY: all win clean test install uninstall deb installer
clean:
	rm -rf build

# unit tests of the rich text model and the ODT round trip (no GUI needed)
test:
	$(MAKE) -C $(MKDOC) test
	mkdir -p build/test
	fpc -Mobjfpc -Sh -FUbuild/test -Fusrc -Fu$(MKDOC)/src -obuild/test/spell_test tests/spell_test.pas
	build/test/spell_test
	fpc -Mobjfpc -Sh -FUbuild/test -Fusrc -Fu$(MKDOC)/src -obuild/test/spellpack_test tests/spellpack_test.pas
	build/test/spellpack_test
	fpc -Mobjfpc -Sh -FUbuild/test -Fusrc -Fu$(MKDOC)/src -obuild/test/google_test tests/google_test.pas
	build/test/google_test
	fpc -Mobjfpc -Sh -FUbuild/test -Fusrc -Fu$(MKDOC)/src -Fugui -obuild/test/template_test tests/template_test.pas
	XDG_CONFIG_HOME=build/test/xdg build/test/template_test
	fpc -Mobjfpc -Sh -FUbuild/test -Fusrc -Fu$(MKDOC)/src -Fugui -obuild/test/print_test tests/print_test.pas
	build/test/print_test
