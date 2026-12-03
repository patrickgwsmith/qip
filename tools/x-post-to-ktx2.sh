#!/usr/bin/env bash
# Renders an X post with its avatar, media and emoji.
#
#   tools/x-post-to-ktx2.sh https://x.com/NASA/status/2119833829389041896 post.ktx2 -u scale=2
#
# Arguments after the output path are passed to the layout component, so
# they can set its uniforms. The time zone defaults to this machine's current
# UTC offset. An output path ending in .png is converted from KTX2 to PNG.
#
# Components only transform bytes, so the network stays here: curl fetches
# the page, x-post-image-urls lists the images to fetch, curl fetches them,
# and they go into the layout as multipart/related parts.
#
# Set QIPDO to choose the runner, for example QIPDO="node npm/qipdo/qipdo.mjs".
#
# Set X_POST_FONT=chirp to lay out with x-post-to-svg-chirp-paths instead. That
# component is never published, so build it first (make explains how) and use
# a local runner: QIPDO="node npm/qipdo/qipdo.mjs" X_POST_FONT=chirp ...
set -euo pipefail

if [ $# -lt 2 ]; then
  echo "usage: $0 <x.com post URL> <output.ktx2|output.png> [-u name=value ...]" >&2
  exit 2
fi
url=$1
out=$2
shift 2

case "${X_POST_FONT:-inter}" in
  inter) layout=multipart/related/x-post-to-svg-inter-paths.wasm ;;
  chirp) layout=multipart/related/x-post-to-svg-chirp-paths.wasm ;;
  *) echo "X_POST_FONT must be inter or chirp" >&2; exit 2 ;;
esac

read -r -a qipdo <<< "${QIPDO:-npx qipdo qip.dev}"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

curl -sfL "$url" -o "$work/page.html"
"${qipdo[@]}" -i "$work/page.html" text/html/x-post-from-html.wasm -o "$work/post.json"
"${qipdo[@]}" -i "$work/post.json" application/json/x-post-image-urls.wasm -o "$work/images.tsv"

parts=()
n=0
while IFS=$'\t' read -r image_url type; do
  [ -n "$image_url" ] || continue
  n=$((n + 1))
  if curl -sfL --max-filesize 4000000 "$image_url" -o "$work/image-$n"; then
    parts+=(-F "@$work/image-$n;type=$type")
  else
    echo "skipped $image_url" >&2
  fi
done < "$work/images.tsv"

# +0930 -> 570, -0500 -> -300
zone=$(date +%z)
sign=${zone:0:1}
offset=$((10#${zone:1:2} * 60 + 10#${zone:3:2}))
[ "$sign" = "-" ] && offset=$((-offset))

convert=()
case "$out" in
  *.png) convert=(image/ktx2/ktx2-r8g8b8a8-or-b8g8r8a8-srgb-to-png.wasm) ;;
esac

"${qipdo[@]}" -i "$work/post.json" ${parts[@]+"${parts[@]}"} \
  "$layout" -u "utc_offset_minutes=$offset" "$@" \
  image/svg+xml/svg-rasterize-thorvg-to-ktx2-r8g8b8a8-srgb.wasm \
  ${convert[@]+"${convert[@]}"} -o "$out"
