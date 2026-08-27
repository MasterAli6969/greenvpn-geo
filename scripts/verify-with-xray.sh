#!/usr/bin/env bash
# Приёмка собранных файлов НАСТОЯЩИМ xray, а не размером файла.
#
# 🔴 Цена вопроса: битый geo-файл роняет ядро на старте — узел замолкает целиком,
# а у абонента «Критическая ошибка XrayCore» и полный n/a. Поэтому файл не
# уезжает к людям, пока то самое ядро, что стоит у них, не подтвердит, что
# читает его и находит все нужные категории.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="$ROOT/output"
WORK="$ROOT/.work/verify"
rm -rf "$WORK"; mkdir -p "$WORK/assets"

echo "==> ставим xray-core"
curl -sSfL --max-time 180 -o "$WORK/xray.zip" \
    "https://github.com/XTLS/Xray-core/releases/latest/download/Xray-linux-64.zip"
unzip -qo "$WORK/xray.zip" -d "$WORK"
chmod +x "$WORK/xray"
"$WORK/xray" version | head -2

cp "$OUT/geosite.dat" "$OUT/geoip.dat" "$WORK/assets/"

# Каждая категория проверяется отдельным правилом: если хоть одной нет в файле,
# xray не пройдёт проверку конфига и мы узнаем об этом ЗДЕСЬ, а не у абонента.
cat > "$WORK/config.json" <<'JSON'
{
  "log": {"loglevel": "warning"},
  "inbounds": [{"tag":"in","listen":"127.0.0.1","port":10888,"protocol":"socks","settings":{"auth":"noauth"}}],
  "outbounds": [{"tag":"direct","protocol":"freedom"},{"tag":"block","protocol":"blackhole"}],
  "routing": {
    "domainStrategy": "IPIfNonMatch",
    "rules": [
      {"type":"field","domain":["geosite:greenvpn"],"outboundTag":"direct"},
      {"type":"field","domain":["geosite:category-ru"],"outboundTag":"direct"},
      {"type":"field","domain":["geosite:category-ads-all"],"outboundTag":"block"},
      {"type":"field","domain":["geosite:yandex"],"outboundTag":"direct"},
      {"type":"field","domain":["geosite:youtube"],"outboundTag":"direct"},
      {"type":"field","domain":["geosite:google"],"outboundTag":"direct"},
      {"type":"field","domain":["geosite:telegram"],"outboundTag":"direct"},
      {"type":"field","ip":["geoip:ru"],"outboundTag":"direct"},
      {"type":"field","ip":["geoip:private"],"outboundTag":"block"},
      {"type":"field","ip":["geoip:de"],"outboundTag":"direct"}
    ]
  }
}
JSON

echo "==> проверяем конфиг реальным ядром"
cd "$WORK"
XRAY_LOCATION_ASSET="$WORK/assets" ./xray run -test -config "$WORK/config.json"
echo "==> ядро приняло оба файла и нашло все категории"
