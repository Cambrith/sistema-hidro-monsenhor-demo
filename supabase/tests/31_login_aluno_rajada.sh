#!/usr/bin/env bash
# Rajada no login do aluno (auditoria fase 1, itens 5d e 8c): 30 conexões
# simultâneas consomem a mesma chave. Com o contador atômico, exatamente 6
# passam (o limite) e a chave termina bloqueada. Com o padrão antigo (ler o
# contador e depois gravar), várias leituras viam o mesmo valor e passavam.
#
# Chamado por scripts/testar-banco.sh, que exporta PGHOST/PGPORT/PGUSER/PGDATABASE.
set -euo pipefail

DIR="$(mktemp -d)"
trap 'rm -rf "$DIR"' EXIT
PSQL=(psql -v ON_ERROR_STOP=1 -qAtX)

"${PSQL[@]}" -c "delete from public.tentativas_login_aluno where chave = 'teste-rajada'"

for i in $(seq 1 30); do
  "${PSQL[@]}" -c "select permitido from public.consumir_tentativa_login_aluno('teste-rajada', 6, 300)" >"$DIR/$i" &
done
wait

permitidos=$(cat "$DIR"/* | grep -c '^t$' || true)
bloqueada=$("${PSQL[@]}" -c "select coalesce(bloqueado_ate > now(), false) from public.tentativas_login_aluno where chave = 'teste-rajada'")
"${PSQL[@]}" -c "delete from public.tentativas_login_aluno where chave = 'teste-rajada'"

if [ "$permitidos" -ne 6 ] || [ "$bloqueada" != "t" ]; then
  echo "FALHA: rajada de 30 liberou $permitidos tentativas (esperado 6); bloqueada=$bloqueada"
  exit 1
fi
echo "login_aluno_rajada: 30 tentativas simultâneas, 6 liberadas, chave bloqueada"
