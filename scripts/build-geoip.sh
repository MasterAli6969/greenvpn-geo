#!/usr/bin/env bash
# Сборка НАШЕГО geoip.dat.
#
# 🔴 Зачем вообще (находка 26.08.2026): geoip.dat на узлах флота НЕ обновлялся
# НИ РАЗУ с момента установки — таймер был только у geosite. Правила по странам
# работали по данным на дату развёртывания узла.
#
# Источник — ip-location-db (лицензия PDDL, общественное достояние): сырьё
# берётся из данных региональных регистраторов и BGP. Ключей и регистрации не
# требует, в отличие от MaxMind — то есть сборка не может встать из-за чужого
# аккаунта.
set -euo pipefail

BASE="${UPSTREAM_GEOIP_BASE:-https://github.com/sapics/ip-location-db/releases/download/latest}"
SET="${UPSTREAM_GEOIP_SET:-user-country}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
WORK="$ROOT/.work/geoip"
DATA="$WORK/data"
OUT="$ROOT/output"

rm -rf "$WORK"; mkdir -p "$DATA" "$OUT"

echo "==> качаем таблицы адресов по странам"
for v in ipv4 ipv6; do
    curl -sSfL --max-time 300 -o "$WORK/$v.csv" "$BASE/$SET-$v-cidr.csv"
    echo "    $v: $(wc -l < "$WORK/$v.csv") строк, $(stat -c %s "$WORK/$v.csv") Б"
done
[ "$(wc -l < "$WORK/ipv4.csv")" -ge 100000 ] || { echo "ОШИБКА: таблица ipv4 подозрительно короткая"; exit 1; }

echo "==> раскладываем по странам"
# Формат строки: <CIDR>,<код страны>. Имя файла = код страны в нижнем регистре,
# именно из имени сборщик берёт тег (geoip:ru и т.д.).
awk -F',' 'NF==2 && $2 ~ /^[A-Z][A-Z]$/ {
    print $1 >> (dir "/" tolower($2) ".txt")
}' dir="$DATA" "$WORK/ipv4.csv" "$WORK/ipv6.csv"

countries=$(find "$DATA" -name '*.txt' | wc -l)
echo "    стран: $countries"
[ "$countries" -ge 200 ] || { echo "ОШИБКА: стран всего $countries — данные неполные"; exit 1; }
echo "    РФ: $(wc -l < "$DATA/ru.txt") сетей"

echo "==> конфиг сборщика"
cat > "$WORK/config.json" <<JSON
{
  "input": [
    { "type": "text",    "action": "add", "args": { "inputDir": "$DATA" } },
    { "type": "private", "action": "add" }
  ],
  "output": [
    { "type": "v2rayGeoIPDat", "action": "output",
      "args": { "outputDir": "$OUT", "outputName": "geoip.dat" } }
  ]
}
JSON

echo "==> компилируем"
go install github.com/v2fly/geoip@latest
"$(go env GOPATH)/bin/geoip" -c "$WORK/config.json"

size=$(stat -c %s "$OUT/geoip.dat")
echo "==> geoip.dat: $size Б"
[ "$size" -ge $((1024 * 1024)) ] || { echo "ОШИБКА: результат меньше 1 МБ"; exit 1; }
[ "$(head -c 1 "$OUT/geoip.dat" | xxd -p)" = "0a" ] || { echo "ОШИБКА: нет сигнатуры protobuf"; exit 1; }
echo "==> готово"
