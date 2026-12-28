#!/usr/bin/env bash
# Testa o app inteiro no Linux, fechando e reabrindo entre as etapas.
# Usa dados temporários: não toca nas notas do usuário.
set -euo pipefail
cd "$(dirname "$0")/.."

flutter build linux --debug --target integration_test/app_test.dart
app="$PWD/build/linux/x64/debug/bundle/notas_sync"

dir=$(mktemp -d)
trap 'rm -rf "$dir"' EXIT
mkdir -p "$dir"/{data,config,docs}
echo "XDG_DOCUMENTS_DIR=\"$dir/docs\"" > "$dir/config/user-dirs.dirs"

failed=0
for step in 1 2 3; do
  mkdir "$dir/$step" # cada etapa abre o app de uma pasta diferente
  log="$dir/$step.log"
  (cd "$dir/$step" && XDG_DATA_HOME="$dir/data" XDG_CONFIG_HOME="$dir/config" \
    NOTAS_ETAPA=$step timeout 90 "$app") > "$log" 2>&1 && code=0 || code=$?
  # A etapa 2 termina fechando a janela; a 3 confere o resultado
  if [ "$code" -ne 124 ] && grep -qE "ETAPA $step: (OK|fechando a janela)" "$log" &&
     ! grep -q "ETAPA $step: FALHOU" "$log"; then
    echo "Etapa $step: ok"
  else
    echo "Etapa $step: FALHOU (código $code)"
    grep -vE '^(🔍|📊|🗄️|📁)' "$log" | tail -60
    failed=1
    break
  fi
done
exit $failed
