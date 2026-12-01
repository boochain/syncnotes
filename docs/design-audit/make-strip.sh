#!/usr/bin/env bash
# 把一个目录里按毫秒命名的帧（000.png 016.png …）拼成一行带时间标签的帧条。
# 用法：make-strip.sh <帧目录> <输出.jpg> [每帧宽度，默认 260]
set -euo pipefail
dir=$1; out=$2; w=${3:-260}
args=()
for f in $(ls "$dir"/*.png | sort); do
  t=$(basename "$f" .png); args+=(-label "${t#0} ms" "$f")
done
montage "${args[@]}" -tile x1 -geometry "${w}x+4+4" -pointsize 14 -background '#eeeeee' -quality 82 "$out"
