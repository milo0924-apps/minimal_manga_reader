#!/usr/bin/env bash
set -euo pipefail

echo "=== Minimal Manga Reader: Vercel Flutter Web Build ==="

FLUTTER_DIR="${HOME}/flutter"
if [ ! -x "${FLUTTER_DIR}/bin/flutter" ]; then
  echo "Installing Flutter stable SDK..."
  git clone https://github.com/flutter/flutter.git -b stable --depth 1 "${FLUTTER_DIR}"
fi

export PATH="${FLUTTER_DIR}/bin:${PATH}"

flutter --version
flutter config --enable-web --no-analytics
flutter pub get
flutter build web --release

echo "=== Flutter Web build complete: build/web ==="
ls -lh build/web
