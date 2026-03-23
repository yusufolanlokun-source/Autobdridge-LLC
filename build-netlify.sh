#!/usr/bin/env bash
set -euo pipefail

if [ -z "${SUPABASE_URL:-}" ] || [ -z "${SUPABASE_ANON_KEY:-}" ]; then
  echo "Missing SUPABASE_URL or SUPABASE_ANON_KEY."
  exit 1
fi

mkdir -p portal

cp autobridge_website.html index.html
cp autobridge_portal_supabase.html portal/index.html
cp app-config.template.js portal/app-config.js

perl -0pi -e 's/__SUPABASE_URL__/$ENV{SUPABASE_URL}/g; s/__SUPABASE_ANON_KEY__/$ENV{SUPABASE_ANON_KEY}/g' portal/app-config.js

echo "Netlify build files generated."
