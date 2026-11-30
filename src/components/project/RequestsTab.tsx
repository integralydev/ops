"use client";

import { useState } from "react";
import Link from "next/link";
import { useAppData } from "@/components/app-data";
import { useRequests } from "@/lib/hooks/useProjectDetail";
import { useRequestFiles } from "@/lib/hooks/useRequests";
import { AddRequestModal, RequestStats, RequestsTable, useMarkSeen } from "@/components/requests/RequestsTable";
import type { Project } from "@/lib/database.types";

// Pestaña "Peticiones": lo que pide el cliente. Él ve esta misma lista en su
// portal (sin «fuera de lo firmado»). Admin y director la editan; los devs
// del proyecto la ven en solo lectura (RLS en requests).
export function RequestsTab({ project }: { project: Project }) {
  const { isStaff, clients } = useAppData();
  const { rows, loading, upsertLocal, removeLocal } = useRequests(project.id);
  const { byRequest, refresh: refreshFiles } = useRequestFiles(project.id);
  const [adding, setAdding] = useState(false);
  const list = Object.values(rows).sort((a, b) => b.created_at.localeCompare(a.created_at));
  const isNew = useMarkSeen(list, isStaff && !loading);
  const client = project.client_id ? clients[project.client_id] : undefined;
  const lang = client?.portal_lang === "ca" ? "ca" : "es";

  return (
    <div className="card pad">
      <div className="req-head">
        <div className="req-sub">
          Lo que ha pedido el cliente. Él ve esta misma lista en su portal, sin la columna «Fuera de lo firmado».
          {isStaff && client && !client.portal_off && (
            <>
              {" "}
              <Link href={`/portal/ver/${client.id}?p=${project.id}&v=peticions`} className="req-link">
                Ver como el cliente ↗
              </Link>
            </>
          )}
        </div>
        <RequestStats rows={list} />
      </div>

      {isStaff && (
        <div className="req-actions-bar">
          <button className="btn" onClick={() => setAdding(true)}>
            + Pasar una petición de correo o WhatsApp
          </button>
        </div>
      )}

      {loading ? (
        <div className="empty">Cargando…</div>
      ) : list.length === 0 ? (
        <div className="empty">
          Todavía no hay peticiones. El cliente las puede escribir en su portal; si llegan por correo o WhatsApp, pásalas aquí.
        </div>
      ) : (
        <RequestsTable rows={list} files={byRequest} lang={() => lang} isNew={isNew} onSaved={upsertLocal} onRemoved={removeLocal} />
      )}

      <div className="req-callout">
        <b>Cómo funciona.</b> El cliente pide desde su portal. Si lo manda por correo o WhatsApp, se pasa aquí con un
        clic y le aparece igual en su lista. Francesc cambia el estado y marca lo que queda fuera de lo firmado: así el
        alcance queda registrado sin discutirlo. Las peticiones no son tareas: las tareas de desarrollo se siguen
        creando aparte.
      </div>

      {adding && (
        <AddRequestModal
          project={project}
          onClose={() => setAdding(false)}
          onSaved={(r) => {
            upsertLocal(r);
            void refreshFiles();
          }}
        />
      )}
    </div>
  );
}
