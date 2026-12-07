import { useCallback, useEffect, useState } from "react";
import { ShieldCheck, Loader2 } from "lucide-react";
import { toast } from "sonner";
import { supabase } from "@/utilitarios/supabase";
import { Card, CardContent, CardDescription, CardHeader, CardTitle } from "@/componentes/ui/card";
import { Badge } from "@/componentes/ui/badge";
import { Button } from "@/componentes/ui/button";
import { Input } from "@/componentes/ui/input";
import { Label } from "@/componentes/ui/label";

type Pareamento = { factorId: string; qrCode: string; segredo: string };

// Pareamento do app autenticador (TOTP) da conta logada [A-03]. Ativar aqui
// não bloqueia ninguém: a partir do próximo login esta conta passa a pedir o
// código. A exigência no banco é um passo manual separado
// (supabase/manual/exigir_aal2_administrador.sql).
export function CartaoMfa() {
  const [carregando, setCarregando] = useState(true);
  const [fatorAtivo, setFatorAtivo] = useState<string | null>(null);
  const [pareamento, setPareamento] = useState<Pareamento | null>(null);
  const [codigo, setCodigo] = useState("");
  const [ocupado, setOcupado] = useState(false);

  const carregar = useCallback(async () => {
    setCarregando(true);
    const { data, error } = await supabase.auth.mfa.listFactors();
    if (error) toast.error("Não foi possível consultar a verificação em duas etapas.");
    setFatorAtivo(data?.totp.find((fator) => fator.status === "verified")?.id ?? null);
    setCarregando(false);
  }, []);

  useEffect(() => {
    void carregar();
  }, [carregar]);

  async function iniciarPareamento() {
    setOcupado(true);
    try {
      // Remove tentativas anteriores não concluídas (o Supabase recusa um
      // fator novo com o mesmo nome).
      const { data: existentes } = await supabase.auth.mfa.listFactors();
      for (const fator of existentes?.all ?? []) {
        if (fator.status !== "verified") await supabase.auth.mfa.unenroll({ factorId: fator.id });
      }

      const { data, error } = await supabase.auth.mfa.enroll({
        factorType: "totp",
        friendlyName: "Painel Hidro Monsenhor",
      });
      if (error || !data) throw error ?? new Error("sem dados");
      setPareamento({ factorId: data.id, qrCode: data.totp.qr_code, segredo: data.totp.secret });
      setCodigo("");
    } catch (erro) {
      console.error(erro);
      toast.error("Não foi possível iniciar o pareamento.");
    } finally {
      setOcupado(false);
    }
  }

  async function confirmarPareamento(e: React.FormEvent) {
    e.preventDefault();
    if (!pareamento) return;
    setOcupado(true);
    const { error } = await supabase.auth.mfa.challengeAndVerify({
      factorId: pareamento.factorId,
      code: codigo,
    });
    setOcupado(false);
    if (error) {
      toast.error("Código inválido. Confira a hora do celular e tente de novo.");
      return;
    }
    toast.success("Verificação em duas etapas ativada para esta conta.");
    setPareamento(null);
    void carregar();
  }

  async function desativar() {
    if (!fatorAtivo) return;
    const confirmado = window.confirm(
      "Desativar a verificação em duas etapas desta conta? O login voltará a pedir só a senha.",
    );
    if (!confirmado) return;
    setOcupado(true);
    const { error } = await supabase.auth.mfa.unenroll({ factorId: fatorAtivo });
    setOcupado(false);
    if (error) {
      toast.error("Não foi possível desativar. Saia e entre de novo usando o código.");
      return;
    }
    toast.success("Verificação em duas etapas desativada.");
    void carregar();
  }

  return (
    <Card>
      <CardHeader>
        <CardTitle className="flex items-center gap-2 text-base">
          <ShieldCheck className="h-4 w-4" />
          Verificação em duas etapas
          {!carregando && (
            <Badge variant={fatorAtivo ? "default" : "secondary"}>
              {fatorAtivo ? "Ativa" : "Desativada"}
            </Badge>
          )}
        </CardTitle>
        <CardDescription>
          Pede um código do app autenticador (Google Authenticator, Microsoft Authenticator, Aegis
          etc.) a cada login desta conta.
        </CardDescription>
      </CardHeader>

      <CardContent className="space-y-4">
        {carregando ? (
          <Loader2 className="h-4 w-4 animate-spin text-muted-foreground" />
        ) : pareamento ? (
          <form onSubmit={confirmarPareamento} className="space-y-4">
            <p className="text-sm text-muted-foreground">
              1. No app autenticador, leia o QR code abaixo (ou digite a chave).
            </p>
            <img
              src={pareamento.qrCode}
              alt="QR code para o app autenticador"
              className="h-44 w-44 rounded-md border bg-white p-2"
            />
            <p className="break-all font-mono text-xs">{pareamento.segredo}</p>
            <div className="space-y-1.5">
              <Label htmlFor="codigo-pareamento">2. Digite o código de 6 dígitos do app</Label>
              <Input
                id="codigo-pareamento"
                value={codigo}
                onChange={(e) => setCodigo(e.target.value.replace(/\D/g, "").slice(0, 6))}
                inputMode="numeric"
                autoComplete="one-time-code"
                placeholder="000000"
                disabled={ocupado}
              />
            </div>
            <div className="flex gap-2">
              <Button type="submit" disabled={ocupado || codigo.length !== 6}>
                Ativar
              </Button>
              <Button
                type="button"
                variant="outline"
                onClick={() => setPareamento(null)}
                disabled={ocupado}
              >
                Cancelar
              </Button>
            </div>
          </form>
        ) : fatorAtivo ? (
          <Button type="button" variant="outline" onClick={desativar} disabled={ocupado}>
            Desativar nesta conta
          </Button>
        ) : (
          <Button type="button" onClick={iniciarPareamento} disabled={ocupado}>
            Configurar app autenticador
          </Button>
        )}
      </CardContent>
    </Card>
  );
}
