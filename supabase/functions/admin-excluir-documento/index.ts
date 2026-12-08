import { createClient } from "https://esm.sh/@supabase/supabase-js@2";
import { criarHandler } from "./logica.ts";

// Exclui um documento (aprovado, rejeitado ou pendente) a pedido da equipe,
// apagando a linha em documentos_aluno (e zerando a validade no cadastro do
// aluno, se o documento estava aprovado -- ver admin_excluir_documento) E o
// arquivo real no storage na mesma chamada. A lógica fica em logica.ts.
Deno.serve(
  criarHandler({
    // Cliente com o JWT de quem chamou -- reaproveita a checagem de perfil
    // (só Administrador) que já existe dentro de admin_excluir_documento.
    chamarRpc: async (authHeader, args) => {
      const supabaseComoAdmin = createClient(
        Deno.env.get("SUPABASE_URL")!,
        Deno.env.get("SUPABASE_ANON_KEY")!,
        { global: { headers: { Authorization: authHeader } } },
      );
      return await supabaseComoAdmin.rpc("admin_excluir_documento", args);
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
