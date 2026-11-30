#!/usr/bin/env bash
# Build bản web quản lý trên Cloudflare (máy build của Cloudflare không
# có sẵn Flutter, và supabase_config.dart không nằm trong repo).
#
# Cài đặt trong Cloudflare → Settings → Build:
#   Build command:          bash scripts/cloudflare_build.sh
#   Deploy command:         npx wrangler deploy (đọc wrangler.jsonc)
#   Build variables:        SUPABASE_URL, SUPABASE_ANON_KEY
#                           (lấy ở Supabase Dashboard → Project Settings → API)
set -euo pipefail

FLUTTER_VERSION="${FLUTTER_VERSION:-3.47.5}"
FLUTTER_DIR="${FLUTTER_DIR:-$HOME/flutter}"

if [ -z "${SUPABASE_URL:-}" ] || [ -z "${SUPABASE_ANON_KEY:-}" ]; then
  echo "Thiếu biến môi trường SUPABASE_URL hoặc SUPABASE_ANON_KEY." >&2
  exit 1
fi

if [ ! -x "$FLUTTER_DIR/bin/flutter" ]; then
  git clone --depth 1 --branch "$FLUTTER_VERSION" \
    https://github.com/flutter/flutter.git "$FLUTTER_DIR"
fi
export PATH="$FLUTTER_DIR/bin:$PATH"
flutter config --no-analytics >/dev/null
flutter --version

# Tạo supabase_config.dart từ file mẫu, điền URL và anon key. Anon key là
# khoá công khai (vẫn nằm trong main.dart.js), dữ liệu được bảo vệ bằng RLS.
sed \
  -e "s|static const String url = '';|static const String url = '${SUPABASE_URL}';|" \
  -e "s|static const String anonKey = '';|static const String anonKey = '${SUPABASE_ANON_KEY}';|" \
  lib/core/network/supabase_config.dart.example \
  > lib/core/network/supabase_config.dart
grep -q "url = '${SUPABASE_URL}'" lib/core/network/supabase_config.dart

flutter pub get
flutter build web --release
