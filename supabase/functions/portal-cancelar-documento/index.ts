import { createClient } from "https://esm.sh/@supabase/supabase-js@2";
import { criarHandler } from "./logica.ts";

// Cancela um envio de documento ainda pendente do próprio aluno, apagando
// a linha em documentos_aluno E o arquivo real no storage na mesma chamada
// -- antes isso era dois passos separados feitos pelo navegador do aluno
// (RPC + storage.remove()), e uma queda de conexão entre os dois deixava
// arquivo órfão no bucket. A lógica fica em logica.ts.
Deno.serve(
  criarHandler({
    // Cliente com o JWT do próprio aluno -- reaproveita a validação de dono
    // e status ('pendente') que já existe na RPC portal_cancelar_documento.
    chamarRpc: async (authHeader, args) => {
      const supabaseComoAluno = createClient(
        Deno.env.get("SUPABASE_URL")!,
        Deno.env.get("SUPABASE_ANON_KEY")!,
        { global: { headers: { Authorization: authHeader } } },
      );
      return await supabaseComoAluno.rpc("portal_cancelar_documento", args);
    },
    removerArquivos: async (caminhos) => {
      const supabaseAdmin = createClient(
        Deno.env.get("SUPABASE_URL")!,
        Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
      );
      return await supabaseAdmin.storage.from("documentos-aluno").remove(caminhos);
    },
  }),
);
