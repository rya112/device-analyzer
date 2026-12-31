# Executado dentro do celular pelo adb. Somente leitura.
# As propriedades são escolhidas uma a uma para não coletar número de série nem IMEI.
echo '@@propriedades'
for p in ro.product.manufacturer ro.product.model ro.soc.model ro.board.platform ro.product.cpu.abi \
  ro.build.version.release ro.build.version.sdk ro.build.version.security_patch ro.build.display.id \
  ro.crypto.state ro.boot.verifiedbootstate ro.boot.flash.locked; do
  echo "$p=$(getprop $p)"
done
echo '@@bateria'
# Só os campos usados: alguns fabricantes incluem identificadores da bateria nesta saída.
dumpsys battery 2>/dev/null | grep -E '^ *(level|health|temperature|mSavedBatteryAsoc):'
echo '@@memoria'
grep -E '^Mem(Total|Available):' /proc/meminfo
echo '@@armazenamento'
df -k /data 2>/dev/null
echo '@@ajustes'
echo "depuracao_usb=$(settings get global adb_enabled 2>/dev/null)"
if v=$(settings get secure enabled_accessibility_services 2>/dev/null); then echo "acessibilidade=$v"; fi
if v=$(settings get secure enabled_notification_listeners 2>/dev/null); then echo "notificacoes=$v"; fi
if d=$(dumpsys device_policy 2>/dev/null) && [ -n "$d" ]; then
  echo '@@administradores'
  echo "$d" | grep -E '^ +[A-Za-z0-9_.]+/[A-Za-z0-9_.$]+:$' | sort -u
fi
echo '@@apps'
apps=$(pm list packages -3 -i 2>/dev/null)
echo "$apps"
echo '@@permissoes'
echo "$apps" | sed -n 's/^package:\([^ ]*\).*/\1/p' | while read -r a; do
  l=$(dumpsys package "$a" </dev/null 2>/dev/null | grep 'granted=true' |
    grep -oE '(RECORD_AUDIO|CAMERA|ACCESS_FINE_LOCATION|ACCESS_BACKGROUND_LOCATION|READ_SMS|RECEIVE_SMS|READ_CONTACTS|READ_CALL_LOG|CALL_PHONE):' | tr -d ':' | sort -u | tr '\n' ' ')
  [ -n "$l" ] && echo "$a $l"
done
echo '@@fim'
