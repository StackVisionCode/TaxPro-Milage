#!/bin/zsh
# Copia el build web de la app (../www) a ios-native/web, que va dentro de la app como recurso.
# La sala de reuniones SFU (SalaReunionWeb) lo carga en un WKWebView. Genera antes el build:
#   npx -y -p node@24.22.3 -- node node_modules/@angular/cli/bin/ng.js build      (desde la raíz del repo)
cd "$(dirname "$0")"
if [[ ! -f ../www/index.html ]]; then
  echo "Falta ../www/index.html: genera primero el build web." >&2
  exit 1
fi
rm -rf web
mkdir -p web
cp -R ../www/. web/
echo "Copiado: $(find web -type f | wc -l | tr -d ' ') archivos, $(du -sh web | cut -f1)"
