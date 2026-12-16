import PublicationOrphanCleanup from "@/components/admin/publication-orphan-cleanup";

export const dynamic = "force-dynamic";

export default function AdminStoragePage() {
  return (
    <main className="dashboard-main admin-workspace">
      <div className="dashboard-content">
        <header className="dashboard-topbar">
          <div className="dashboard-welcome">
            <span className="dashboard-kicker">Sistema · Integridade</span>
            <h1>Armazenamento</h1>
            <p>Ferramentas de reconciliação e recuperação do armazenamento de publicações.</p>
          </div>
        </header>
        <PublicationOrphanCleanup />
      </div>
    </main>
  );
}
