import { Fragment } from "react";
import { codeLabel } from "@/lib/ui/labels";
export const dynamic = "force-dynamic";

import Link from "next/link";
import { redirect } from "next/navigation";
import { Input, Select } from "@/components/ui";
import styles from "./usuarios.module.css";
import { getSuperAdminContext } from "@/lib/auth/super-admin";
import { setManagedAccountStatus, sendManagedPasswordRecovery } from "@/lib/admin/account-management-actions";
import { resetManagedSecondFactor } from "@/lib/auth/second-factor-actions";
import { addPlatformStaffMember, setPlatformStaffActive, setPlatformStaffRole } from "@/lib/admin/platform-staff-actions";

type SearchParams = Promise<{ q?: string; tipo?: string; estado?: string; acesso?: string; associacao?: string; page?: string; result?: string }>;
const userTypes: Record<string,string> = { empresa:"Empresa", parceiro:"Parceiro", profissional:"Profissional" };
const accountStatuses: Record<string,string> = { ACTIVE:"Activa", INACTIVE:"Suspensa", DELETED:"Eliminação solicitada" };
const businessRoleLabels:Record<string,string>={owner:"Proprietário",admin:"Administrador",operator:"Operador",member:"Membro",viewer:"Consulta"};
const platformRoleLabels: Record<string,string> = { super_admin:"Super Admin", system_admin:"Administrador do Sistema", operations_manager:"Gestor de Operações", content_manager:"Gestor de Conteúdos", commercial_manager:"Gestor Comercial", partnerships_manager:"Gestor de Parcerias", intelligence_analyst:"Analista de Inteligência", auditor:"Auditor / Consulta", admin:"Administrador legado", operator:"Operador legado", support:"Suporte legado" };
const resultMessages: Record<string,string> = {
  updated:"Estado da conta actualizado, sessões de autenticação revogadas e decisão registada.",
  "recovery-sent":"Instruções de recuperação enviadas para o email da conta e evento registado.",
  "recovery-audit-warning":"O pedido de recuperação foi enviado, mas o registo de auditoria falhou.",
  "factor-reset":"Verificação em dois passos retirada, sessões terminadas e decisão registada.",
  "factor-none":"Esta conta não tem a verificação em dois passos activa.",
  "factor-failed":"Não foi possível concluir a retirada da verificação em dois passos. Repita a operação.",
  invalid:"Dados inválidos. Indique uma justificação com pelo menos 8 caracteres.",
  self:"Não pode suspender, reactivar ou encerrar a sua própria conta administrativa.",
  "last-admin":"A operação foi bloqueada para proteger o último Super Admin activo.",
  forbidden:"Não tem autorização para esta operação.",
  "not-found":"A conta indicada não foi encontrada.",
  unchanged:"A conta já se encontra nesse estado.",
  "update-failed":"Não foi possível actualizar a conta. Verifique o estado e tente novamente.",
  "recovery-failed":"Não foi possível iniciar a recuperação de password.",
  "staff-invalid":"Indique um utilizador, estado e justificação válida (mínimo 8 caracteres).",
  "staff-self":"Não pode revogar o seu próprio acesso administrativo.",
  "LAST_ACTIVE_SUPER_ADMIN_PROTECTED":"A operação foi bloqueada para proteger o último Super Admin activo.",
  "PLATFORM_STAFF_NOT_FOUND":"O membro da equipa administrativa não foi encontrado.",
  "PLATFORM_STAFF_STATUS_UNCHANGED":"O membro já se encontra nesse estado.",
  "FORBIDDEN":"Não tem autorização para esta operação.",
  "staff-update-failed":"Não foi possível actualizar o acesso da equipa administrativa.",
  "staff-updated":"Acesso administrativo actualizado, sessões revogadas quando aplicável e decisão auditada.",
  "role-invalid":"Seleccione um nível de acesso válido e indique uma justificação (mínimo 8 caracteres).",
  "role-self":"Não pode alterar o seu próprio nível de acesso.",
  "PLATFORM_STAFF_ROLE_UNCHANGED":"O membro já possui esse nível de acesso.",
  "INVALID_PLATFORM_ROLE":"O nível de acesso indicado não é permitido.",
  "role-update-failed":"Não foi possível alterar o nível de acesso.",
  "role-updated":"Nível de acesso actualizado, sessões revogadas e alteração auditada.",
  "staff-add-invalid":"Seleccione um utilizador activo, um nível de acesso e uma justificação válida.",
  "PLATFORM_STAFF_ALREADY_EXISTS":"O utilizador já pertence à equipa administrativa.",
  "PLATFORM_USER_NOT_ACTIVE":"Só é possível atribuir acesso administrativo a contas activas.",
  "PLATFORM_USER_NOT_FOUND":"O utilizador seleccionado não foi encontrado.",
  "staff-add-failed":"Não foi possível adicionar o membro à equipa administrativa.",
  "staff-added":"Membro adicionado à equipa administrativa e decisão auditada."
};

export default async function AdminUsersPage({searchParams}:{searchParams?:SearchParams}) {
  const params=await searchParams;
  const q=(params?.q??"").trim().slice(0,120);
  const type=["empresa","parceiro","profissional"].includes(params?.tipo??"")?params?.tipo??"": "";
  const status=["ACTIVE","INACTIVE","DELETED"].includes(params?.estado??"")?params?.estado??"": "";
  const access=["admin_activo","admin_inactivo","sem_admin"].includes(params?.acesso??"")?params?.acesso??"": "";
  const association=["com_empresa","sem_empresa"].includes(params?.associacao??"")?params?.associacao??"": "";
  const requestedPage=Math.max(1,Math.min(10000,Number.parseInt(params?.page??"1",10)||1));
  const pageSize=30;
  const {supabase,authorized,user}=await getSuperAdminContext();
  if(!user) redirect("/login?next=/dashboard/admin/usuarios");
  if(!authorized) redirect("/dashboard/admin");

  const {data:rows,error}=await supabase.rpc("admin_list_platform_users",{
    p_search:q||null,p_user_type:type||null,p_status:status||null,p_access:access||null,
    p_association:association||null,p_limit:pageSize,p_offset:(requestedPage-1)*pageSize
  });
  const users=rows??[];
  const total=Number(users[0]?.total_count??0);
  const pageCount=Math.max(1,Math.ceil(total/pageSize));
  const currentPage=Math.min(requestedPage,pageCount);
  const filterParams=new URLSearchParams();
  if(q)filterParams.set("q",q);if(type)filterParams.set("tipo",type);if(status)filterParams.set("estado",status);
  if(access)filterParams.set("acesso",access);if(association)filterParams.set("associacao",association);
  const queryString=filterParams.toString();
  const pageHref=(n:number)=>"/dashboard/admin/usuarios?"+[queryString,"page="+n].filter(Boolean).join("&");
  const [{data:audit,error:auditError},{data:staff,error:staffError},{data:staffAudit,error:staffAuditError}]=await Promise.all([
    supabase.rpc("admin_list_account_audit",{p_limit:50}),
    supabase.rpc("admin_list_platform_staff_governance"),
    supabase.from("platform_staff_audit_log").select("id,actor_user_id,target_user_id,role,role_from,role_to,active_from,active_to,reason,created_at").order("created_at",{ascending:false}).limit(50)
  ]);
  const result=params?.result&&resultMessages[params.result]?params.result:"";
  const activeCount=users.filter((p:any)=>p.account_status==="ACTIVE").length;
  const deletionRequests=users.filter((p:any)=>p.account_status==="DELETED").length;

  return <main className={`dashboard-main admin-workspace ${styles.page}`}><div className={`dashboard-content ${styles.content}`}>
    <header className="dashboard-topbar"><div><span className="dashboard-kicker">Administração global</span><h1>Utilizadores e acessos</h1><p>Pesquise perfis, faça gestão controlada do acesso e acompanhe as decisões administrativas com histórico verificável.</p></div><div className="page-summary"><strong>{error?"—":total.toLocaleString("pt-MZ")}</strong><span>perfis encontrados</span></div></header>
    {result?<p className="notice" role="status">{resultMessages[result]}</p>:null}
    <section className={styles.directory} aria-labelledby="users-directory-title">
      <div className={styles.sectionHead}><div><h2 id="users-directory-title">Directório e gestão de contas</h2><p>Suspender bloqueia a renovação das sessões e o acesso normal. Reactivar exige novo início de sessão. Encerrar regista um pedido de eliminação, sujeito a revisão de retenção e dependências empresariais/financeiras.</p></div></div>
      <form className="filter-bar inset" method="get">
        <label><span>Pesquisar nome ou email</span><Input name="q" defaultValue={q} maxLength={120} placeholder="Nome ou email"/></label>
        <label><span>Tipo de conta</span><Select name="tipo" defaultValue={type}><option value="">Todos</option><option value="empresa">Empresa</option><option value="parceiro">Parceiro</option><option value="profissional">Profissional</option></Select></label>
        <label><span>Estado</span><Select name="estado" defaultValue={status}><option value="">Todos</option><option value="ACTIVE">Activa</option><option value="INACTIVE">Suspensa</option><option value="DELETED">Eliminação solicitada</option></Select></label>
        <label><span>Acesso global</span><Select name="acesso" defaultValue={access}><option value="">Todos</option><option value="admin_activo">Admin activo</option><option value="admin_inactivo">Admin inactivo</option><option value="sem_admin">Sem acesso global</option></Select></label>
        <label><span>Associação</span><Select name="associacao" defaultValue={association}><option value="">Todas</option><option value="com_empresa">Com empresa</option><option value="sem_empresa">Sem empresa</option></Select></label>
        <div className="filter-actions"><button className="btn primary" type="submit">Pesquisar</button>{q||type||status||access||association?<Link className="btn" href="/dashboard/admin/usuarios">Limpar filtros</Link>:null}</div>
      </form>
      {error?<div className="notice" role="alert">Não foi possível carregar os utilizadores. A listagem foi bloqueada em vez de apresentar resultados incompletos.</div>:users.length?<><div className={styles.tableMeta}><span>A mostrar <strong>{(currentPage-1)*pageSize+1}–{(currentPage-1)*pageSize+users.length}</strong> de <strong>{total.toLocaleString("pt-MZ")}</strong></span><span>{activeCount} activos nesta página · {deletionRequests} pedidos de eliminação</span></div>
        <div className={styles.tableWrap}><table className={styles.table}><thead><tr><th>Utilizador</th><th>Tipo</th><th>Estado</th><th>Acesso global</th><th>Empresas associadas</th><th>Registo</th></tr></thead><tbody>
          {users.map((profile:any)=>{// The owner is also a member of the company, so the same company arrives twice.
            const associations:any[]=Array.isArray(profile.businesses)?profile.businesses:[];const businesses=associations.filter((b,i)=>associations.findIndex(other=>(other.id??other.name)===(b.id??b.name)&&other.role===b.role)===i);const statusClass=profile.account_status==="ACTIVE"?styles.statusActive:styles.statusCritical;
            return <Fragment key={profile.id}><tr><td><div className={styles.userCell}><span className={styles.avatar}>{(profile.full_name?.trim()||"?").slice(0,1).toLocaleUpperCase("pt-MZ")}</span><span className={styles.userInfo}><strong>{profile.full_name?.trim()||"Nome não indicado"}</strong><small>{profile.email}</small>{profile.deletion_requested_at?<em>Pedido de eliminação registado</em>:null}</span></div></td>
              <td><span className={styles.typeLabel}>{userTypes[profile.user_type]||profile.user_type||"—"}</span></td>
              <td><span className={`${styles.status} ${statusClass}`}>{accountStatuses[profile.account_status]||profile.account_status||"—"}</span></td>
              <td>{profile.platform_role?<div className={styles.accessCell}><strong>{platformRoleLabels[profile.platform_role]??profile.platform_role}</strong><span className={`${styles.status} ${profile.platform_active?styles.statusActive:styles.statusNeutral}`}>{profile.platform_active?"Activo":"Inactivo"}</span></div>:<span className={styles.secondary}>Sem acesso global</span>}</td>
              <td>{businesses.length?<div className={styles.businessList}>{businesses.slice(0,2).map((b:any,i:number)=><span key={profile.id+"-"+i}>{b.name}<small> · {businessRoleLabels[b.role]??b.role}</small></span>)}{businesses.length>2?<small>+{businesses.length-2} outras</small>:null}</div>:<span className={styles.secondary}>Sem associação</span>}</td>
              <td><span className={styles.date}>{new Date(profile.created_at).toLocaleDateString("pt-MZ")}</span>{profile.deactivated_at?<small className={styles.subDate}>Desactivado: {new Date(profile.deactivated_at).toLocaleDateString("pt-MZ")}</small>:null}</td>
            </tr><tr className="record-actions"><td colSpan={6}><details className="fold"><summary>Gerir conta</summary><div className={styles.operations}>{profile.id!==user.id?<form action={setManagedAccountStatus}><input type="hidden" name="userId" value={profile.id}/><select name="status" defaultValue={profile.account_status||"ACTIVE"} aria-label="Novo estado da conta"><option value="ACTIVE">Reactivar</option><option value="INACTIVE">Suspender</option><option value="DELETED">Encerrar / pedido de eliminação</option></select><input name="reason" minLength={8} maxLength={500} required placeholder="Justificação (mín. 8 caracteres)" aria-label="Justificação da alteração"/><button className="btn primary" type="submit">Aplicar</button></form>:<span className={styles.secondary}>Conta administrativa actual</span>}<form action={sendManagedPasswordRecovery}><input type="hidden" name="userId" value={profile.id}/><button className="btn" type="submit">Enviar recuperação</button></form>{profile.id!==user.id?<form action={resetManagedSecondFactor}><input type="hidden" name="userId" value={profile.id}/><input name="reason" minLength={8} maxLength={500} required placeholder="Justificação (mín. 8 caracteres)" aria-label="Justificação para retirar os dois passos"/><button className="btn" type="submit">Retirar dois passos</button></form>:null}</div></details></td></tr></Fragment>})}
        </tbody></table></div><nav className={styles.pagination} aria-label="Paginação"><span>Página {currentPage} de {pageCount}</span><div>{currentPage>1?<Link className="btn" href={pageHref(currentPage-1)}>← Anterior</Link>:<span className={styles.secondary}>← Anterior</span>}{currentPage<pageCount?<Link className="btn" href={pageHref(currentPage+1)}>Seguinte →</Link>:<span className={styles.secondary}>Seguinte →</span>}</div></nav></>:<div className={styles.emptyState}><strong>{q||type||status||access||association?"Nenhum perfil corresponde aos filtros.":"Não existem perfis para apresentar."}</strong><span>Experimente alterar ou limpar os filtros.</span></div>}
    </section>
    <section className={styles.directory} aria-labelledby="account-audit-title"><div className={styles.sectionHead}><div><h2 id="account-audit-title">Histórico administrativo</h2><p>Suspensões, reactivações, pedidos de eliminação e recuperações de password.</p></div></div>
      {auditError?<div className="notice" role="alert">Não foi possível carregar o histórico. A tabela foi omitida para não apresentar um histórico incompleto como se fosse íntegro.</div>:audit?.length?<div className={styles.tableWrap}><table className={styles.table}><thead><tr><th>Data</th><th>Acção</th><th>Conta afectada</th><th>Responsável</th><th>Estado</th><th>Justificação</th></tr></thead><tbody>{audit.map((event:any)=><tr key={event.id}><td>{new Date(event.created_at).toLocaleString("pt-MZ")}</td><td>{codeLabel(event.action)}</td><td>{event.target_user_id}</td><td>{event.actor_user_id||"Sistema"}</td><td>{accountStatuses[event.status_from]??event.status_from??"—"} → {accountStatuses[event.status_to]??event.status_to??"—"}</td><td>{event.metadata?.reason||"—"}</td></tr>)}</tbody></table></div>:<div className={styles.emptyState}><strong>Ainda não existem decisões administrativas de conta.</strong><span>As próximas operações serão registadas automaticamente.</span></div>}
    </section>
    <section className={styles.directory} aria-labelledby="platform-staff-title">
      <div className={styles.sectionHead}><div><h2 id="platform-staff-title">Equipa administrativa</h2><p>Adicione utilizadores existentes, atribua níveis de acesso, revogue ou restaure acessos. Todas as alterações exigem justificação e ficam auditadas.</p></div></div>
      <form action={addPlatformStaffMember} className={styles.addStaff}><select name="userId" aria-label="Utilizador" required defaultValue=""><option value="" disabled>Seleccione uma conta activa ainda sem acesso administrativo</option>{users.filter((candidate:any)=>candidate.account_status==="ACTIVE"&&!candidate.platform_role).map((candidate:any)=><option key={candidate.id} value={candidate.id}>{candidate.full_name||candidate.email} · {candidate.email}</option>)}</select><select name="role" aria-label="Nível de acesso" required defaultValue="partnerships_manager"><option value="system_admin">Administrador do Sistema</option><option value="operations_manager">Gestor de Operações</option><option value="content_manager">Gestor de Conteúdos</option><option value="commercial_manager">Gestor Comercial</option><option value="partnerships_manager">Gestor de Parcerias</option><option value="intelligence_analyst">Analista de Inteligência</option><option value="auditor">Auditor / Consulta</option><option value="super_admin">Super Admin</option></select><input name="reason" minLength={8} maxLength={500} required placeholder="Justificação da atribuição (mín. 8 caracteres)" aria-label="Justificação da atribuição"/><button className="btn primary" type="submit" disabled={users.filter((candidate:any)=>candidate.account_status==="ACTIVE"&&!candidate.platform_role).length===0}>Adicionar à equipa</button></form>
      {staffError?<div className="notice" role="alert">Não foi possível carregar a equipa administrativa. A gestão foi bloqueada para evitar decisões sobre uma lista incompleta.</div>:staff?.length?<div className={styles.tableWrap}><table className={styles.table}><thead><tr><th>Membro</th><th>Nível de acesso</th><th>Estado</th><th>Alterar nível e acesso</th></tr></thead><tbody>{staff.map((member:any)=><tr key={member.user_id}><td><strong>{member.full_name||"Utilizador"}</strong><small className={styles.subDate}>{member.user_id}</small></td><td>{platformRoleLabels[member.role]??member.role}</td><td>{member.active?"Activo":"Inactivo"}</td><td>{member.user_id===user.id?<span className={styles.secondary}>Sessão administrativa actual</span>:<details className="fold"><summary>Alterar acesso</summary><div className={styles.operations}><form action={setPlatformStaffRole}><input type="hidden" name="userId" value={member.user_id}/><select name="role" defaultValue={["super_admin","system_admin","operations_manager","content_manager","commercial_manager","partnerships_manager","intelligence_analyst","auditor"].includes(member.role)?member.role:""} required aria-label="Novo nível de acesso"><option value="" disabled>Perfil legado — seleccione novo nível</option><option value="super_admin">Super Admin</option><option value="system_admin">Administrador do Sistema</option><option value="operations_manager">Gestor de Operações</option><option value="content_manager">Gestor de Conteúdos</option><option value="commercial_manager">Gestor Comercial</option><option value="partnerships_manager">Gestor de Parcerias</option><option value="intelligence_analyst">Analista de Inteligência</option><option value="auditor">Auditor / Consulta</option></select><input name="reason" minLength={8} maxLength={500} required placeholder="Justificação para alteração do nível" aria-label="Justificação da alteração de nível"/><button className="btn primary" type="submit">Alterar nível</button></form><form action={setPlatformStaffActive}><input type="hidden" name="userId" value={member.user_id}/><select name="active" defaultValue={member.active?"false":"true"} aria-label="Novo estado de acesso"><option value="false">Revogar acesso</option><option value="true">Restaurar acesso</option></select><input name="reason" minLength={8} maxLength={500} required placeholder="Justificação (mín. 8 caracteres)" aria-label="Justificação da alteração"/><button className="btn" type="submit">Aplicar estado</button></form></div></details>}</td></tr>)}</tbody></table></div>:<div className={styles.emptyState}><strong>Não existem membros administrativos activos.</strong></div>}
    </section>
    <section className={styles.directory} aria-labelledby="staff-audit-title"><div className={styles.sectionHead}><div><h2 id="staff-audit-title">Histórico de acessos administrativos</h2><p>Revogações e restaurações de acesso, com responsável e justificação.</p></div></div>
      {staffAuditError?<div className="notice" role="alert">Não foi possível carregar o histórico de acessos administrativos.</div>:staffAudit?.length?<div className={styles.tableWrap}><table className={styles.table}><thead><tr><th>Data</th><th>Utilizador</th><th>Perfil / alteração</th><th>Estado / nível</th><th>Responsável</th><th>Justificação</th></tr></thead><tbody>{staffAudit.map((event:any)=><tr key={event.id}><td>{new Date(event.created_at).toLocaleString("pt-MZ")}</td><td>{event.target_user_id}</td><td>{event.role_from?`${platformRoleLabels[event.role_from]??event.role_from} → ${platformRoleLabels[event.role_to]??event.role_to}`:(platformRoleLabels[event.role]??event.role)}</td><td>{event.role_from?"Nível alterado":`${event.active_from?"Activo":"Inactivo"} → ${event.active_to?"Activo":"Inactivo"}`}</td><td>{event.actor_user_id||"Sistema"}</td><td>{event.reason}</td></tr>)}</tbody></table></div>:<div className={styles.emptyState}><strong>Ainda não existem alterações de acesso registadas.</strong></div>}
    </section>
  </div></main>;
}
