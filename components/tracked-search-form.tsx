"use client";

import { NavIcon } from "@/components/nav-icon";
import { recordConversionEvent } from "@/components/platform-tracking";

export function TrackedSearchForm({ query, type, location }: { query: string; type: string; location: string }) {
  async function handleSubmit(event: React.FormEvent<HTMLFormElement>) {
    event.preventDefault();
    const form = event.currentTarget;
    const data = new FormData(form);
    const searchTerm = String(data.get("q") || "").trim();
    const selectedType = String(data.get("tipo") || "all");
    if (searchTerm.length >= 2) {
      await recordConversionEvent({
        eventType: "SEARCH_SUBMITTED",
        entityType: "search",
        source: "global_search",
        metadata: { query_length: searchTerm.length, result_type: selectedType },
      });
    }
    form.submit();
  }

  return (
    <form className="global-search-form" action="/pesquisa" onSubmit={handleSubmit}>
      <label className="global-search-query">
        <span>O que procura?</span>
        <div className="global-search-input">
          <b aria-hidden="true"><NavIcon name="search" /></b>
          <input name="q" defaultValue={query} placeholder="Empresa, pessoa, serviço, oportunidade..." autoFocus />
          <kbd>⌘ K</kbd>
        </div>
      </label>
      <div className="global-search-form-side">
        <label>
          <span>Pesquisar em</span>
          <select name="tipo" defaultValue={type}>
            <option value="all">Tudo</option>
            <option value="business">Empresas</option>
            <option value="listing">Produtos e serviços</option>
            <option value="opportunity">Oportunidades</option>
            <option value="professional">Profissionais</option>
            <option value="content">Conteúdos</option>
          </select>
        </label>
        <label>
          <span>Localização</span>
          <input name="local" defaultValue={location} maxLength={100} placeholder="Cidade ou província" />
        </label>
        <button className="btn primary" type="submit">Pesquisar →</button>
      </div>
    </form>
  );
}
