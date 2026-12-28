#!/usr/bin/env bash
# Instala o Notas para o usuário atual e cria os atalhos.
# As notas ficam em outra pasta e não são tocadas.
set -euo pipefail
cd "$(dirname "$0")/.."

bundle=build/linux/x64/release/bundle
app="$HOME/.local/opt/notas"
if pgrep -f "^$app/notas_sync" >/dev/null; then
  echo "O Notas está aberto. Feche-o e rode de novo." >&2
  exit 1
fi

mkdir -p "$HOME/.local/opt" "$HOME/.local/share/applications"
rm -rf "$app.novo"
cp -r "$bundle" "$app.novo"
cp linux/packaging/notas.svg "$app.novo/notas.svg"
rm -rf "$app"
mv "$app.novo" "$app"

launcher="$HOME/.local/share/applications/com.example.notas_sync.desktop"
cat > "$launcher" <<EOF
[Desktop Entry]
Type=Application
Version=1.0
Name=Notas
Comment=Bloco de notas com sincronização pelo celular
Exec="$app/notas_sync"
Path=$app
Icon=$app/notas.svg
Terminal=false
Categories=Office;
StartupWMClass=com.example.notas_sync
EOF
chmod +x "$launcher"
desktop-file-validate "$launcher"
cp "$launcher" "$(xdg-user-dir DESKTOP)/notas.desktop"
echo "Notas instalado em $app"
