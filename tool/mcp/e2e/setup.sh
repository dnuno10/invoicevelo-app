#!/usr/bin/env bash
# Levanta un Postgres local con todas las migraciones de supabase/sql y datos
# de prueba, para correr run.mjs. Uso: bash tool/mcp/e2e/setup.sh
# Requiere python3, node y npm. Instala todo en $E2E_HOME (fuera del repo).
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; ROOT="$(cd "$HERE/../../.." && pwd)"
E2E_HOME="${E2E_HOME:-$HOME/.cache/cotimax-e2e}"; PORT="${E2E_PORT:-54329}"
mkdir -p "$E2E_HOME"
if [ ! -x "$E2E_HOME/venv/bin/python" ]; then python3 -m venv "$E2E_HOME/venv"; "$E2E_HOME/venv/bin/pip" install -q --upgrade pip pgserver; fi
BIN="$(dirname "$(find "$E2E_HOME/venv" -path '*pgserver/pginstall/bin/initdb' | head -1)")"
# Postgres de pgserver no trae pgcrypto: shim con digest(sha256) y gen_random_bytes.
EXT="$BIN/../share/postgresql/extension"
if [ ! -f "$EXT/pgcrypto.control" ]; then
  printf "comment = 'shim de pruebas'\ndefault_version = '1.0'\nrelocatable = true\n" > "$EXT/pgcrypto.control"
  cat > "$EXT/pgcrypto--1.0.sql" <<'SQL'
create function digest(text, text) returns bytea language sql immutable strict as $$ select case lower($2) when 'sha256' then sha256(convert_to($1, 'UTF8')) end $$;
create function digest(bytea, text) returns bytea language sql immutable strict as $$ select case lower($2) when 'sha256' then sha256($1) end $$;
create function gen_random_bytes(integer) returns bytea language sql volatile strict as $$
  select substring(decode(string_agg(replace(gen_random_uuid()::text, '-', ''), ''), 'hex') from 1 for $1) from generate_series(1, ceil($1 / 16.0)::int) $$;
SQL
fi
[ -d "$E2E_HOME/node_modules/imagescript" ] || npm install --prefix "$E2E_HOME" --silent imagescript@1.3.0
if [ ! -d "$E2E_HOME/pgdata" ]; then "$BIN/initdb" -D "$E2E_HOME/pgdata" -U postgres -A trust >/dev/null; fi
"$BIN/pg_ctl" -D "$E2E_HOME/pgdata" status >/dev/null 2>&1 || \
  "$BIN/pg_ctl" -D "$E2E_HOME/pgdata" -o "-p $PORT -c unix_socket_directories='' -c listen_addresses=127.0.0.1" -l "$E2E_HOME/pg.log" start >/dev/null
sleep 1
PQ=("$BIN/psql" -h 127.0.0.1 -p "$PORT" -U postgres -v ON_ERROR_STOP=1 -q)
"${PQ[@]}" -c "drop database if exists cotimax_test" -c "create database cotimax_test" 2>&1 | grep -v NOTICE || true
"${PQ[@]}" -d cotimax_test -f "$HERE/supabase_stubs.sql" >/dev/null
cd "$ROOT/supabase/sql"
# Algunas migraciones dependen de columnas creadas fuera del repo: se agregan aquí.
patch_db() { "${PQ[@]}" -d cotimax_test -c "do \$\$ begin if to_regclass('public.ingresos') is not null then alter table public.ingresos add column if not exists cotizacion_folio_snapshot text not null default ''; alter table public.ingresos_recurrentes add column if not exists cotizacion_folio_snapshot text not null default ''; end if; end \$\$;" >/dev/null 2>&1 || true; }
# Migraciones base en varias pasadas (hay números repetidos); las de la API, en orden al final.
pending=$(ls *.sql | sort | grep -v -E '^005[2-9]_')
for pass in 1 2 3 4 5 6; do
  next=""; patch_db
  for f in $pending; do "${PQ[@]}" -d cotimax_test -1 -f "$f" >/dev/null 2>&1 || next="$next $f"; done
  next=$(echo $next); [ "$next" = "$(echo $pending)" ] && break; pending=$next; [ -z "$pending" ] && break
done
[ -n "$pending" ] && echo "No aplicaron: $pending"
for f in $(ls 005[2-9]_*.sql | sort); do "${PQ[@]}" -d cotimax_test -1 -f "$f" 2>&1 | grep -v NOTICE || true; done
"${PQ[@]}" -d cotimax_test -f "$HERE/seed.sql" 2>&1 | grep -E '^(RW|RO)=' > "$E2E_HOME/keys.env"
echo "PSQL=$BIN/psql" > "$E2E_HOME/env"; echo "PORT=$PORT" >> "$E2E_HOME/env"
echo "Base de prueba lista ($(wc -l < "$E2E_HOME/keys.env" | tr -d ' ') API keys). Corre: node tool/mcp/e2e/run.mjs"
