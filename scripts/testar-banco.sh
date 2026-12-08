#!/usr/bin/env bash
# Aplica todas as migrações num Postgres local vazio e roda os testes de RLS.
#
# Uso: scripts/testar-banco.sh
# Requer `initdb`, `pg_ctl` e `psql` (PostgreSQL 15+). Não usa Docker nem
# toca no projeto Supabase real: cria um cluster temporário e apaga no fim.
set -euo pipefail

RAIZ="$(cd "$(dirname "$0")/.." && pwd)"
TMP="$(mktemp -d)"
PORTA="${PORTA_PG_TESTE:-55439}"

encerrar() {
  pg_ctl -D "$TMP/data" -m immediate stop >/dev/null 2>&1 || true
  rm -rf "$TMP"
}
trap encerrar EXIT

initdb -D "$TMP/data" -U postgres -A trust >/dev/null
pg_ctl -D "$TMP/data" -o "-p $PORTA -k $TMP -c listen_addresses=''" -l "$TMP/log" -w start >/dev/null

PSQL=(psql -h "$TMP" -p "$PORTA" -U postgres -v ON_ERROR_STOP=1 -q -X)
"${PSQL[@]}" -c "create database teste"
PSQL+=(-d teste)

"${PSQL[@]}" -f "$RAIZ/supabase/tests/00_stub_supabase.sql"

for migracao in "$RAIZ"/supabase/migrations/*.sql; do
  echo "migração: $(basename "$migracao")"
  "${PSQL[@]}" -f "$migracao"
done

for teste in "$RAIZ"/supabase/tests/[1-9]*.sql; do
  echo "teste: $(basename "$teste")"
  "${PSQL[@]}" -f "$teste"
done

# Testes que precisam de várias conexões ao mesmo tempo (ex.: rajadas).
export PGHOST="$TMP" PGPORT="$PORTA" PGUSER=postgres PGDATABASE=teste
for teste in "$RAIZ"/supabase/tests/[1-9]*.sh; do
  [ -e "$teste" ] || continue
  echo "teste: $(basename "$teste")"
  bash "$teste"
done

echo "OK: todas as migrações e testes passaram."
