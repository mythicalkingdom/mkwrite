# mkwrite - a word processor in Free Pascal / Lazarus (started from the mkeditg editor core)
#   make        build build/mkwrite (needs Lazarus, BGRABitmap and BGRAControls)
#   make clean
.DEFAULT_GOAL := all
all:
	mkdir -p build/gui-units
	lazbuild --ws=gtk2 gui/mkwrite.lpi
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
