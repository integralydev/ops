"use client";

import { useState } from "react";
import Link from "next/link";
import { useAppData } from "@/components/app-data";
import { useProjects } from "@/lib/hooks/useProjects";
import { useAllRequests, useRequestFiles } from "@/lib/hooks/useRequests";
import { AddRequestModal, RequestStats, RequestsTable, useMarkSeen } from "@/components/requests/RequestsTable";
import { kindOf } from "@/lib/format";
import { requestStats } from "@/lib/requests";
import type { ClientRequest } from "@/lib/database.types";

// Peticiones de todos los proyectos, agrupadas por proyecto. Admin y
// director (en el menú). Las nuevas (sin ver) llevan un punto y cuentan en el
// número del menú; al abrir esta vista quedan vistas.
export default function RequestsPage() {
  const { isStaff, clients } = useAppData();
  const { projects } = useProjects();
  const { rows, loading, upsertLocal, removeLocal } = useAllRequests();
  const { byRequest, refresh: refreshFiles } = useRequestFiles();
  const [filter, setFilter] = useState<"open" | "all">("open");
  const [adding, setAdding] = useState(false);

  const all = Object.values(rows).sort((a, b) => b.created_at.localeCompare(a.created_at));
  const isNew = useMarkSeen(all, isStaff && !loading);
  const shown = filter === "open" ? all.filter((r) => r.status !== "done" || isNew(r)) : all;

  const groups = new Map<string, ClientRequest[]>();
  for (const r of shown) groups.set(r.project_id, [...(groups.get(r.project_id) || []), r]);
  const ordered = [...groups.entries()].sort(
    ([, a], [, b]) =>
      Number(b.some(isNew)) - Number(a.some(isNew)) || b[0].created_at.localeCompare(a[0].created_at),
  );

  const langOf = (projectId: string) => {
    const cid = projects[projectId]?.client_id;
    return cid && clients[cid]?.portal_lang === "ca" ? "ca" : "es";
  };
  const clientProjects = Object.values(projects)
    .filter((p) => kindOf(p) === "cliente" && p.status !== "cerrado")
    .sort((a, b) =>
      ((a.client_id && clients[a.client_id]?.name) || "").localeCompare((b.client_id && clients[b.client_id]?.name) || "", "es"),
    );

  return (
    <>
      <div className="topbar">
        <div>
          <h1>Peticiones</h1>
          <div className="topbar-sub">Lo que piden los clientes, de todos los proyectos</div>
        </div>
        {isStaff && (
          <button className="btn btn-primary" onClick={() => setAdding(true)}>
            + Pasar una petición de correo o WhatsApp
          </button>
        )}
      </div>
      <div className="content wide">
        <div className="req-head">
          <div className="task-filters" style={{ border: "none", margin: 0, padding: 0 }}>
            <button className={"task-filter" + (filter === "open" ? " active" : "")} onClick={() => setFilter("open")}>
              Abiertas <span>{requestStats(all).abiertas}</span>
            </button>
            <button className={"task-filter" + (filter === "all" ? " active" : "")} onClick={() => setFilter("all")}>
              Todas <span>{all.length}</span>
            </button>
          </div>
          <RequestStats rows={all} />
        </div>

        {loading ? (
          <div className="empty">Cargando…</div>
        ) : ordered.length === 0 ? (
          <div className="empty">
            {all.length
              ? "No hay peticiones abiertas."
              : "Todavía no hay peticiones. Los clientes las escriben en su portal; si llegan por correo o WhatsApp, pásalas aquí."}
          </div>
        ) : (
          ordered.map(([pid, list]) => {
            const p = projects[pid];
            const cname = p?.client_id ? clients[p.client_id]?.name : "";
            return (
              <section key={pid} className="card pad req-group">
                <div className="req-group-head">
                  <Link href={`/projects/${pid}?tab=peticiones`} className="req-group-title">
                    {cname ? `${cname} — ` : ""}
                    {p?.name || "Proyecto"}
                  </Link>
                  <span className="muted req-group-count">
                    {list.some(isNew) && <b className="req-new-count">{list.filter(isNew).length} nuevas · </b>}
                    {list.length} {list.length === 1 ? "petición" : "peticiones"}
                  </span>
                </div>
                <RequestsTable rows={list} files={byRequest} lang={langOf} isNew={isNew} onSaved={upsertLocal} onRemoved={removeLocal} />
              </section>
            );
          })
        )}
      </div>

      {adding && (
        <AddRequestModal
          projects={clientProjects}
          onClose={() => setAdding(false)}
          onSaved={(r) => {
            upsertLocal(r);
            void refreshFiles();
          }}
        />
      )}
    </>
  );
}
