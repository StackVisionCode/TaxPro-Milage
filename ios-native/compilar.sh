#!/bin/zsh
# Genera el proyecto con XcodeGen y compila TaxOffix para el simulador.
# Se usa un entorno limpio: las variables de miniconda (CC, LD, LIPO, LDFLAGS…) hacen que Xcode
# tome herramientas que no son las suyas y la compilación falla al enlazar.
cd "$(dirname "$0")"
limpio=(env -i HOME="$HOME" USER="$USER" PATH="/usr/bin:/bin:/usr/sbin:/sbin:/opt/homebrew/bin")
$limpio xcodegen generate >/dev/null
$limpio xcodebuild -project TaxoffixMileage.xcodeproj -scheme TaxoffixMileage -configuration Debug \
  -destination "${DESTINO:-generic/platform=iOS Simulator}" \
  -derivedDataPath "${DERIVADOS:-$HOME/Library/Developer/Xcode/DerivedData/taxoffix-native}" \
  CODE_SIGNING_ALLOWED=NO -quiet "${@:-build}"
