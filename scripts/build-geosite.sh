#!/usr/bin/env bash
# Сборка НАШЕГО geosite.dat.
#
# Схема: чужой скомпилированный список разбирается обратно в текст, из него
# берутся ТОЛЬКО нужные категории, сверху кладутся наши домены — и всё это
# компилируется заново официальным сборщиком v2fly. На выходе свой файл,
# в котором мы отвечаем за каждую строку.
#
# Почему не ведём списки рекламы руками: реклама переезжает каждый день,
# вручную это не потянуть. Поэтому чужие категории — сырьё, а не зависимость.
set -euo pipefail

UPSTREAM="${UPSTREAM_GEOSITE:-https://github.com/Loyalsoldier/v2ray-rules-dat/releases/latest/download/geosite.dat}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
WORK="$ROOT/.work/geosite"
DATA="$WORK/data"
OUT="$ROOT/output"

rm -rf "$WORK"; mkdir -p "$WORK" "$DATA" "$OUT"

echo "==> качаем исходный geosite.dat"
curl -sSfL --max-time 300 -o "$WORK/upstream.dat" "$UPSTREAM"
src_size=$(stat -c %s "$WORK/upstream.dat")
echo "    получено $src_size Б"
[ "$src_size" -ge $((5 * 1024 * 1024)) ] || { echo "ОШИБКА: исходник подозрительно мал"; exit 1; }

echo "==> ставим v2dat (разборщик .dat)"
go install github.com/urlesistiana/v2dat@latest
V2DAT="$(go env GOPATH)/bin/v2dat"

mapfile -t CATS < <(grep -vE '^\s*(#|$)' "$ROOT/config/categories.txt")
echo "==> распаковываем категории: ${CATS[*]}"
mkdir -p "$WORK/unpacked"
for c in "${CATS[@]}"; do
    # Флаг именно -o: в документации инструмента написано -d, и это неправда
    # (проверено по исходникам v2dat, 27.08.2026).
    "$V2DAT" unpack geosite -o "$WORK/unpacked" -f "$c" "$WORK/upstream.dat" || {
        echo "ОШИБКА: категория '$c' не найдена в исходном файле"; exit 1; }
done

echo "==> раскладываем в data/ для сборщика"
for c in "${CATS[@]}"; do
    f="$WORK/unpacked/upstream_$c.txt"
    [ -s "$f" ] || {
        echo "ОШИБКА: '$c' распаковалась пустой. Что вообще получилось:"
        ls -la "$WORK/unpacked" || true
        exit 1; }
    # Формат v2dat совпадает с data-форматом сборщика один в один:
    # голая строка — домен, плюс full: / keyword: / regexp:.
    cp "$f" "$DATA/$c"
    echo "    $c: $(wc -l < "$DATA/$c") строк"
done

echo "==> добавляем свою категорию greenvpn"
grep -vE '^\s*(#|$)' "$ROOT/config/greenvpn.txt" > "$DATA/greenvpn"
echo "    greenvpn: $(wc -l < "$DATA/greenvpn") строк"

# Наши домены обязаны попасть и в category-ru: именно из-за того, что витрина
# не была явно прописана, она проваливалась в общее правило и уходила мимо
# туннеля (урок 26.08, см. память vitrina-filtered-by-cloudflare-mark).
cat "$DATA/greenvpn" >> "$DATA/category-ru"
sort -u "$DATA/category-ru" -o "$DATA/category-ru"

echo "==> компилируем"
rm -rf "$WORK/dlc"
git clone -q --depth 1 https://github.com/v2fly/domain-list-community.git "$WORK/dlc"
( cd "$WORK/dlc" && go run ./ --datapath="$DATA" )
mv "$WORK/dlc/dlc.dat" "$OUT/geosite.dat"

size=$(stat -c %s "$OUT/geosite.dat")
echo "==> geosite.dat: $size Б (исходный был $src_size Б)"
[ "$size" -ge $((100 * 1024)) ] || { echo "ОШИБКА: результат меньше 100 КБ"; exit 1; }
[ "$(head -c 1 "$OUT/geosite.dat" | xxd -p)" = "0a" ] || { echo "ОШИБКА: нет сигнатуры protobuf"; exit 1; }
echo "==> готово"
