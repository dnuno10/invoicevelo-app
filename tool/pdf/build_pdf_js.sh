#!/usr/bin/env bash
# Compila el motor de PDF (mismo diseño que la app) a JavaScript para la
# Edge Function cotimax-mcp. Vuelve a correrlo cada vez que cambies el diseño
# del PDF (lib/features/cotizaciones/application/quote_pdf_engine.dart) y
# después redespliega la función.
set -euo pipefail
cd "$(dirname "$0")/../.."
OUT=supabase/functions/_shared/pdf/cotimax_pdf.js
mkdir -p "$(dirname "$OUT")"
dart compile js -O2 --no-source-maps -o "$OUT" tool/pdf/cotimax_pdf_js.dart
rm -f "$OUT.deps" "$OUT.map"
echo "Motor PDF compilado: $OUT ($(du -h "$OUT" | cut -f1))"
