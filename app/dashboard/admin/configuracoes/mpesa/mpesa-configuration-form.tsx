"use client";

import { useEffect, useState } from "react";
import type { FormEvent } from "react";
import styles from "./mpesa-configuration.module.css";

type Config = {
  configured: boolean; environment: "sandbox" | "production"; api_base_url: string;
  c2b_port: number; status_port: number; c2b_path: string; status_path: string;
  origin: string; service_provider_code: string; response_url: string | null;
  timeout_ms: number; sandbox_test_enabled: boolean; sandbox_test_msisdn: string | null;
  sandbox_test_amount: number; has_api_key: boolean; has_public_key: boolean; updated_at?: string;
};
type AuditEntry = { id:number|string; actor_user_id:string|null; operation:string; before_config:Record<string,unknown>|null; after_config:Record<string,unknown>; changed_fields:string[]; reason:string; changed_at:string };
const initial: Config = {
  configured:false, environment:"sandbox", api_base_url:"https://api.sandbox.vm.co.mz",
  c2b_port:18352,status_port:18353,c2b_path:"/ipg/v1x/c2bPayment/singleStage/",
  status_path:"/ipg/v1x/queryTransactionStatus/",origin:"*",
  service_provider_code:"171717",response_url:null,timeout_ms:60000,sandbox_test_enabled:false,
  sandbox_test_msisdn:null,sandbox_test_amount:500,has_api_key:false,has_public_key:false,
};
const GATEWAY_URLS = { sandbox:"https://api.sandbox.vm.co.mz", production:"https://api.vm.co.mz" } as const;
const messages: Record<string,string> = {
  MPESA_CREDENTIALS_REQUIRED:"Introduza a API Key e a Public Key na primeira configuração.",
  MPESA_ENVIRONMENT_CREDENTIALS_REQUIRED:"Cada ambiente tem credenciais próprias. Ao mudar de ambiente, introduza a API Key e a Public Key desse ambiente.",
  PRODUCTION_HOST_MISMATCH:"O ambiente de produção exige o endereço https://api.vm.co.mz.",
  INVALID_MPESA_BASE_URL:"O endereço do gateway deve começar por https:// e não ter caminho.",
  INVALID_SHORTCODE:"O Service Provider Code deve ter apenas algarismos, no máximo 12.",
  SANDBOX_HOST_MISMATCH:"O ambiente Sandbox exige o host api.sandbox.vm.co.mz.",
  PRODUCTION_REQUIRES_HTTPS:"O ambiente de produção exige HTTPS.",
  INVALID_MPESA_API_KEY_LENGTH:"A API Key deve ter exactamente 32 caracteres.",
  INVALID_MPESA_PUBLIC_KEY:"A Public Key não parece estar no formato esperado.",
  INVALID_MPESA_CONFIGURATION_REASON:"A justificação é obrigatória e deve ter entre 8 e 500 caracteres.",
  INVALID_TEST_MSISDN:"O MSISDN de teste deve estar no formato internacional 25884XXXXXXXX ou 25885XXXXXXXX.",
  SANDBOX_TEST_MSISDN_REQUIRED:"Só pode activar os testes depois de indicar um contacto de teste autorizado.",
};

export default function MpesaConfigurationForm() {
  const [config,setConfig] = useState<Config>(initial);
  const [audit,setAudit] = useState<AuditEntry[]>([]);
  const [apiKey,setApiKey] = useState("");
  const [publicKey,setPublicKey] = useState("");
  const [reason,setReason] = useState("");
  const [loading,setLoading] = useState(true);
  const [saving,setSaving] = useState(false);
  const [notice,setNotice] = useState("");
  const [error,setError] = useState("");
  useEffect(() => {
    let active = true;
    fetch("/api/admin/integrations/mpesa",{cache:"no-store"})
      .then(async r => { const d=await r.json(); if(!r.ok) throw new Error(d.error || "LOAD_FAILED"); return d as {config:Config;audit:AuditEntry[]}; })
      .then(d => { if(active) { setConfig({...initial,...d.config}); setAudit(Array.isArray(d.audit)?d.audit:[]); } })
      .catch(e => { if(active) setError(e instanceof Error ? e.message : "LOAD_FAILED"); })
      .finally(() => { if(active) setLoading(false); });
    return () => { active=false; };
  },[]);
  function update<K extends keyof Config>(key:K,value:Config[K]) { setConfig(current=>({...current,[key]:value})); }
  function changeEnvironment(environment:Config["environment"]) {
    setConfig(current=>({...current,environment,
      api_base_url:GATEWAY_URLS[environment],
      service_provider_code:environment==="sandbox" ? initial.service_provider_code : "",
      sandbox_test_enabled:environment==="sandbox" && current.sandbox_test_enabled,
    }));
  }
  async function save(event: FormEvent<HTMLFormElement>) {
    event.preventDefault(); setSaving(true); setNotice(""); setError("");
    try {
      const response=await fetch("/api/admin/integrations/mpesa",{method:"PUT",headers:{"Content-Type":"application/json"},body:JSON.stringify({
        config:{...config,response_url:config.response_url || null,sandbox_test_msisdn:config.sandbox_test_msisdn || null},
        api_key:apiKey,public_key:publicKey,reason,
      })});
      const data=await response.json();
      if(!response.ok) throw new Error(messages[data.error] || data.error || "SAVE_FAILED");
      setConfig({...initial,...data.config}); setApiKey(""); setPublicKey(""); setReason("");
      const refreshed=await fetch("/api/admin/integrations/mpesa",{cache:"no-store"});
      if(refreshed.ok) { const history=await refreshed.json(); setAudit(Array.isArray(history.audit)?history.audit:[]); }
      setNotice("Configuração guardada. As credenciais foram armazenadas no Supabase Vault e não são devolvidas ao browser.");
    } catch(e) { setError(e instanceof Error ? e.message : "SAVE_FAILED"); }
    finally { setSaving(false); }
  }
  if(loading) return <main className={styles.page}><p>A carregar configuração segura…</p></main>;
  return <main className={styles.page}>
    <header className="dashboard-topbar"><div className="dashboard-welcome"><span className="dashboard-kicker">Sistema · Integrações</span><h1>Configuração M-Pesa</h1><p>Gestão manual do gateway C2B, credenciais, callback e parâmetros de reconciliação. Os valores secretos são guardados no cofre seguro da base de dados.</p></div></header>
    {error ? <p className={styles.error} role="alert">{error}</p> : null}
    {notice ? <p className={styles.success} role="status">{notice}</p> : null}
    <form className={styles.form} onSubmit={save}>
      <section className={styles.section}><h2>1. Ambiente e gateway</h2><p>O Service Provider Code de Sandbox segue o guia Vodacom (171717). Em Produção, introduza o código próprio atribuído à conta.</p>
        <label>Ambiente<select value={config.environment} onChange={e=>changeEnvironment(e.target.value as Config["environment"])}><option value="sandbox">Sandbox</option><option value="production">Produção</option></select></label>
        <label>URL base do gateway<input required value={config.api_base_url} readOnly aria-readonly="true"/></label>
        <div className={styles.grid}><label>Porta C2B<input type="number" min="1" max="65535" required value={config.c2b_port} onChange={e=>update("c2b_port",Number(e.target.value))}/></label><label>Porta Query Status<input type="number" min="1" max="65535" required value={config.status_port} onChange={e=>update("status_port",Number(e.target.value))}/></label></div>
        <label>Origin (fixo pelo guia)<input value="*" readOnly aria-readonly="true"/></label>
        <div className={styles.grid}><label>Caminho C2B<input required value={config.c2b_path} onChange={e=>update("c2b_path",e.target.value)}/></label><label>Caminho Query Status<input required value={config.status_path} onChange={e=>update("status_path",e.target.value)}/></label></div>
        <div className={styles.grid}><label>Shortcode / Service Provider Code<input required value={config.service_provider_code} onChange={e=>update("service_provider_code",e.target.value)} inputMode="numeric"/></label><label>Timeout (ms)<input type="number" min="3000" max="60000" value={config.timeout_ms} onChange={e=>update("timeout_ms",Number(e.target.value))}/></label></div>
        <label>Response URL registada no portal<input value={config.response_url || ""} onChange={e=>update("response_url",e.target.value)} placeholder="https://.../callback"/></label>
      </section>
      <section className={styles.section}><h2>2. Credenciais privadas</h2><p>Os campos ficam vazios após guardar. Deixe-os vazios para manter as credenciais existentes; preencha apenas para configurar ou rodar.</p>
        <div className={styles.secretState}><span>API Key: {config.has_api_key ? "configurada" : "em falta"}</span><span>Public Key: {config.has_public_key ? "configurada" : "em falta"}</span></div>
        <label>API Key<input type="password" autoComplete="new-password" value={apiKey} onChange={e=>setApiKey(e.target.value)} placeholder={config.has_api_key ? "Já configurada — preencher apenas para substituir" : "API Key do Developer Portal"}/></label>
        <label>Public Key (PEM ou Base64 X.509)<textarea rows={4} value={publicKey} onChange={e=>setPublicKey(e.target.value)} placeholder={config.has_public_key ? "Já configurada — preencher apenas para substituir" : "Public Key do Developer Portal"}/></label>
      </section>
      <section className={styles.section}><h2>3. Teste Sandbox</h2><p>O teste de cobrança só pode operar no ambiente Sandbox. Não é necessário registar agora um contacto: deixe o MSISDN vazio e os testes desactivados. Quando os contactos de teste forem definidos, poderá registá-los aqui.</p>
        <p>Enquanto o ambiente for Sandbox, os clientes não podem pagar por M-Pesa: só o número de teste indicado aqui é aceite, porque o Sandbox não movimenta dinheiro.</p>
        <label className={styles.toggle}><input type="checkbox" checked={config.sandbox_test_enabled} onChange={e=>update("sandbox_test_enabled",e.target.checked)}/> Permitir pedido de teste Sandbox</label>
        <div className={styles.grid}><label>MSISDN de teste<input value={config.sandbox_test_msisdn || ""} onChange={e=>update("sandbox_test_msisdn",e.target.value)} placeholder="A definir quando iniciar os testes"/></label><label>Montante de teste (MZN)<input type="number" min="0.01" step="0.01" value={config.sandbox_test_amount} onChange={e=>update("sandbox_test_amount",Number(e.target.value))}/></label></div>
      </section>
      <section className={styles.section}><h2>4. Controlo de alterações</h2><p>Indique a razão da alteração antes de guardar. A justificação ficará associada ao registo imutável, sem incluir credenciais.</p><label>Justificação obrigatória<textarea rows={3} minLength={8} maxLength={500} required value={reason} onChange={e=>setReason(e.target.value)} placeholder="Descreva o motivo da configuração ou rotação de credenciais"/></label></section>
      <footer className={styles.footer}><span>{config.updated_at ? "Última actualização: "+new Date(config.updated_at).toLocaleString("pt-MZ") : "Ainda não configurado"}</span><button className="btn primary" disabled={saving || reason.trim().length<8}>{saving ? "A guardar…" : "Guardar configuração"}</button></footer>
    </form>
    <section className={styles.section}>
      <h2>5. Histórico de alterações</h2>
      <p>Registo imutável das alterações de configuração, com responsável, campos modificados e valores anteriores/novos. As credenciais e os identificadores do Vault nunca são incluídos.</p>
      {audit.length ? <div className={styles.auditList}>{audit.map(entry=><article className={styles.auditCard} key={entry.id}>
        <header><strong>{entry.changed_fields.some(field=>field==="api_key"||field==="public_key")?"Credenciais actualizadas":entry.operation==="INSERT"?"Configuração inicial":"Configuração actualizada"}</strong><time>{new Date(entry.changed_at).toLocaleString("pt-MZ")}</time></header>
        <p>Responsável: {entry.actor_user_id?entry.actor_user_id.slice(0,8):"—"} · Campos: {entry.changed_fields.join(", ")||"—"}</p><p>Justificação: {entry.reason}</p>
        <details><summary>Ver valores antes/depois</summary><div className={styles.auditSnapshots}>
          <div><h3>Antes</h3><pre>{entry.before_config?JSON.stringify(entry.before_config,null,2):"Sem configuração anterior"}</pre></div>
          <div><h3>Depois</h3><pre>{JSON.stringify(entry.after_config,null,2)}</pre></div>
        </div></details>
      </article>)}</div> : <p className={styles.note}>Ainda não existem alterações registadas.</p>}
    </section>
  </main>;
}
