# mkwrite - a word processor in Free Pascal / Lazarus (started from the mkeditg editor core)
#   make        build build/mkwrite (needs Lazarus, BGRABitmap and BGRAControls, see README.md)
#   make win    cross-compile build/mkwrite.exe (64 bit Windows) on Linux (tools/cross-win64.sh)
#   make test   unit tests of the model, ODT and layout (plain fpc, no GUI)
#   make clean
.DEFAULT_GOAL := all
WS ?= gtk2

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
