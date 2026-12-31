#!/bin/sh
# Analisa um celular Android conectado por USB a um computador Linux ou macOS.
# Uso: ./diagnostico.sh [-n] [-s ID] [-o PASTA]   (-n não abre o relatório)
set -eu
umask 077  # o relatório só pode ser lido por quem o criou
aqui=$(cd "$(dirname "$0")" && pwd)
saida=./relatorios abrir=1 id=
while getopts no:s: o; do
  case $o in n) abrir= ;; o) saida=$OPTARG ;; s) id=$OPTARG ;; *) echo "Uso: $0 [-n] [-s ID] [-o PASTA]" >&2; exit 2 ;; esac
done
erro() { echo "$1" >&2; exit 1; }
achar() { for f in "$aqui/$1" "$aqui/../$2"; do [ -f "$f" ] && { echo "$f"; return; }; done; erro "Arquivo $1 não encontrado. Extraia o pacote completo."; }
modelo=$(achar modelo.html comum/modelo.html); versao=$(tr -d '\r\n' < "$(achar VERSION VERSION)")

adb=$aqui/platform-tools/adb
[ -x "$adb" ] || adb=$(command -v adb) || erro 'adb não encontrado. Instale o Android Platform Tools (veja o LEIA-ME).'
if [ -z "$id" ]; then
  lista=$("$adb" devices | tr -d '\r' | awk 'NR > 1 && NF >= 2')
  case $lista in *unauthorized*) erro 'Desbloqueie o celular, aceite a autorização de depuração USB e tente de novo.' ;; esac
  id=$(echo "$lista" | awk '$2 == "device" { print $1 }')
  [ -n "$id" ] || erro 'Nenhum celular encontrado. Confira o cabo e a opção Depuração USB.'
  [ "$(echo "$id" | wc -l)" -eq 1 ] || erro 'Há mais de um aparelho conectado. Escolha um com -s ID (veja: adb devices).'
fi

echo 'Coletando dados do celular (pode levar alguns minutos)...'
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
"$adb" -s "$id" push "$aqui/coletor.sh" /data/local/tmp/diagnostico-coletor.sh >/dev/null
"$adb" -s "$id" shell sh /data/local/tmp/diagnostico-coletor.sh > "$tmp/bruto" || true
"$adb" -s "$id" shell rm -f /data/local/tmp/diagnostico-coletor.sh || true
grep -q '^@@fim' "$tmp/bruto" || erro 'A coleta foi interrompida. Mantenha o celular conectado e tente de novo.'

# Converte o texto bruto em uma cadeia JSON válida, sem "<" para não encerrar a tag script.
{
  printf '{"plataforma":"android","versao":"%s","geradoEm":"%s","bruto":"' "$versao" "$(date '+%d/%m/%Y %H:%M')"
  tr '\t' ' ' < "$tmp/bruto" | LC_ALL=C tr -d '\000-\011\013-\037' | LC_ALL=C sed -e 's/\\/\\\\/g' -e 's/"/\\"/g' -e 's/</\\u003c/g' | awk '{ printf "%s\\n", $0 }'
  echo '"}'
} > "$tmp/dados"
mkdir -p "$saida"
destino=$saida/diagnostico-android-$(date +%Y%m%d-%H%M%S).html
sed -e "/^__DADOS__\$/{
r $tmp/dados
d
}" "$modelo" > "$destino"
echo "Relatório criado: $destino"
[ -z "$abrir" ] || { command -v xdg-open >/dev/null && xdg-open "$destino" || open "$destino"; } >/dev/null 2>&1 || true
