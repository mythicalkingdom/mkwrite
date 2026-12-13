# mkwrite - a word processor in Free Pascal / Lazarus (started from the mkeditg editor core)
#   make        build build/mkwrite (needs Lazarus, BGRABitmap and BGRAControls, see README.md)
#   make win    cross-compile build/mkwrite.exe (64 bit Windows) on Linux (tools/cross-win64.sh)
#   make test   unit tests of the model, ODT, layout, PDF export, Markdown import and HTML export (plain fpc, no GUI)
#   make clean
.DEFAULT_GOAL := all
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
	lazbuild --ws=$(WS) gui/mkwrite.lpi

win:
	tools/cross-win64.sh

.PHONY: all win clean test
clean:
	rm -rf build

# unit tests of the rich text model and the ODT round trip (no GUI needed)
test:
	mkdir -p build/test
	fpc -Mobjfpc -Sh -FUbuild/test -Fusrc -obuild/test/rich_test tests/rich_test.pas
	build/test/rich_test
	fpc -Mobjfpc -Sh -FUbuild/test -Fusrc -obuild/test/odt_test tests/odt_test.pas
	build/test/odt_test
	fpc -Mobjfpc -Sh -FUbuild/test -Fusrc -obuild/test/layout_test tests/layout_test.pas
	build/test/layout_test
	fpc -Mobjfpc -Sh -FUbuild/test -Fusrc -obuild/test/pdf_test tests/pdf_test.pas
	build/test/pdf_test
	fpc -Mobjfpc -Sh -FUbuild/test -Fusrc -obuild/test/md_test tests/md_test.pas
	build/test/md_test
	fpc -Mobjfpc -Sh -FUbuild/test -Fusrc -obuild/test/html_test tests/html_test.pas
	build/test/html_test
