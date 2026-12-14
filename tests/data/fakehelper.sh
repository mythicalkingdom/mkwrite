#!/bin/sh
# A stand-in helper for tests/helper_test.pas: speaks the protocol of docs/HELPERS.md with fixed answers.
case "$1" in
describe)
  cat <<'J'
{"protocol":1,"name":"Fake Verses","actions":[
 {"id":"insert-verse","label":"Fake Verse...","menu":"Insert","edit":true,"key":"Ctrl+Alt+V"},
 {"id":"fail","label":"Fails"},
 {"id":"cancel","label":"Cancels"}]}
J
  ;;
run)
  req=$(cat)
  case "$2" in
  insert-verse)
    case "$req" in
      *'"edit"'*) ref="Edited 1:1" ;;
      *) ref="Matthew 6:33" ;;
    esac
    cat <<J
{"ok":true,"notice":"Public domain.","data":{"ref":"$ref","module":"KJV"},
 "paragraphs":[{"style":"Bible Quote","runs":[
   {"text":"But seek ye first "},{"text":"the kingdom","italic":true},{"text":" of God. "},
   {"text":"$ref KJV","style":"Bible Reference"}]},
  {"style":"No Such Style","runs":[{"text":"second ä"}]}]}
J
    ;;
  fail) echo "module not found" >&2; exit 3 ;;
  cancel) echo '{"ok":false,"cancelled":true}' ;;
  esac
  ;;
esac
