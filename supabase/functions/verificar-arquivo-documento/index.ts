import { createClient } from "https://esm.sh/@supabase/supabase-js@2";
import { BYTES_ASSINATURA } from "../_shared/assinatura-arquivo.ts";
import { criarHandler } from "./logica.ts";

// Confere os magic bytes dos arquivos enviados ao bucket documentos-aluno
// antes de virarem documento. A lógica fica em logica.ts.
const BUCKET = "documentos-aluno";

const admin = () =>
  createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!);

Deno.serve(
  criarHandler({
    agora: () => Date.now(),
    infoObjeto: async (caminho) => {
      const { data, error } = await admin().rpc("info_arquivo_documento", { p_caminho: caminho });
      const linha = Array.isArray(data) ? data[0] : null;
      if (error || !linha) return null;
      return { id: String(linha.id), criadoEm: String(linha.criado_em) };
    },
    // Com o JWT do chamador: a política de SELECT do Storage decide se ele
    // pode ler este arquivo (aluno só a própria pasta; equipe todas).
    baixarComoChamador: async (authHeader, caminho) => {
      const comoChamador = createClient(
        Deno.env.get("SUPABASE_URL")!,
        Deno.env.get("SUPABASE_ANON_KEY")!,
        { global: { headers: { Authorization: authHeader } } },
      );
      const { data, error } = await comoChamador.storage.from(BUCKET).download(caminho);
      if (error || !data) return null;
      return new Uint8Array(await data.slice(0, BYTES_ASSINATURA).arrayBuffer());
    },
    registrarVerificado: async (caminho, tipo, objetoId) =>
      await admin().rpc("registrar_arquivo_verificado", {
        p_caminho: caminho,
        p_tipo: tipo,
        p_objeto_id: objetoId,
      }),
    removerArquivo: async (caminho) => {
      const { error } = await admin().storage.from(BUCKET).remove([caminho]);
      if (error) throw error;
    },
  }),
);
