#!/bin/zsh
# Compila, monta e instala o Faxina.app em /Applications.
# Uso: scripts/montar.sh [pasta de destino]
set -euo pipefail
cd "${0:A:h}/.."
DESTINO="${1:-/Applications}"
VERSAO="$(cat VERSAO)"
swift build -c release --product Faxina
BIN="$(swift build -c release --show-bin-path)/Faxina"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
APP="$TMP/Faxina.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Faxina"
strip -x "$APP/Contents/MacOS/Faxina"
"$BIN" --iconset "$TMP/Faxina.iconset"
iconutil -c icns "$TMP/Faxina.iconset" -o "$APP/Contents/Resources/Faxina.icns"
cat > "$APP/Contents/Info.plist" <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>dev.vianar25.faxina</string>
<key>CFBundleName</key><string>Faxina</string>
<key>CFBundleDisplayName</key><string>Faxina</string>
<key>CFBundleExecutable</key><string>Faxina</string>
<key>CFBundleIconFile</key><string>Faxina</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
<key>CFBundleShortVersionString</key><string>$VERSAO</string>
<key>CFBundleVersion</key><string>$(date +%Y%m%d%H%M)</string>
<key>CFBundleDevelopmentRegion</key><string>pt-BR</string>
<key>CFBundleLocalizations</key><array><string>pt-BR</string><string>en</string></array>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
<key>NSHighResolutionCapable</key><true/>
<key>NSPrincipalClass</key><string>NSApplication</string>
<key>NSAppleEventsUsageDescription</key><string>O Faxina pede ao Finder para esvaziar a Lixeira e mover itens que exigem senha.</string>
<key>NSDesktopFolderUsageDescription</key><string>Para achar arquivos grandes, duplicados e artefatos de projeto na Mesa.</string>
<key>NSDocumentsFolderUsageDescription</key><string>Para achar arquivos grandes, duplicados e artefatos de projeto em Documentos.</string>
<key>NSDownloadsFolderUsageDescription</key><string>Para achar instaladores antigos, arquivos grandes e duplicados em Downloads.</string>
<key>NSFileProviderDomainUsageDescription</key><string>Para medir e limpar o iCloud Drive, na seção iCloud.</string>
<key>NSRemovableVolumesUsageDescription</key><string>Para medir e limpar o lixo dos discos externos.</string>
</dict></plist>
P
plutil -lint "$APP/Contents/Info.plist"
# Assinatura local: depois de cada remontagem o macOS pede o Acesso Total ao Disco de novo.
codesign --force --sign - --identifier dev.vianar25.faxina "$APP"
codesign --verify --strict "$APP"
osascript -e 'if application id "dev.vianar25.faxina" is running then tell application id "dev.vianar25.faxina" to quit' 2>/dev/null || true
rm -rf "$DESTINO/Faxina.app"
ditto "$APP" "$DESTINO/Faxina.app"
echo "Instalado: $DESTINO/Faxina.app ($VERSAO)"
