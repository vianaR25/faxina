#!/bin/zsh
# Cria um pen drive exFAT de mentira, roda a limpeza de discos nele e ejeta.
set -euo pipefail
cd "${0:A:h}/.."
TMP="$(mktemp -d)"; V=/Volumes/FAXTESTE
trap 'hdiutil detach "$V" -quiet 2>/dev/null || true; rm -rf "$TMP"' EXIT
hdiutil create -size 24m -fs ExFAT -volname FAXTESTE -layout MBRSPUD "$TMP/d.dmg" -quiet
hdiutil attach "$TMP/d.dmg" -quiet
FAXINA_DISCO="$V" swift test --filter DiscoDeVerdadeTestes
