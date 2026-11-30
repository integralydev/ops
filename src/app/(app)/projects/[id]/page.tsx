"use client";

import { useState } from "react";
import { useParams, useRouter, useSearchParams } from "next/navigation";
import { useAppData } from "@/components/app-data";
import { useLinks, useProject } from "@/lib/hooks/useProjectDetail";
import { ResumenTab } from "@/components/project/ResumenTab";
import { TasksTab } from "@/components/project/TasksTab";
import { FilesTab } from "@/components/project/FilesTab";
import { NotesTab } from "@/components/project/NotesTab";
import { ScopeTab } from "@/components/project/ScopeTab";
import { LinksTab } from "@/components/project/LinksTab";
import { AccessTab } from "@/components/project/AccessTab";
import { ArranqueTab } from "@/components/project/ArranqueTab";
import { ContentTab } from "@/components/project/ContentTab";
import { RequestsTab } from "@/components/project/RequestsTab";
import { ProjectFormModal } from "@/components/ProjectFormModal";
import { kindOf } from "@/lib/format";

// Un proyecto de laboratorio no tiene alcance pactado, ni arranque con cliente,
// ni accesos de terceros; "Contenido" (ideas para publicar) es solo de laboratorio
const LAB_HIDDEN_TABS: string[] = ["scope", "arranque", "accesos", "peticiones"];
// Solo admin y director (también por RLS)
const STAFF_TABS: string[] = ["arranque", "accesos"];
const LAB_ONLY_TABS: string[] = ["contenido"];

const TABS = [
  ["resumen", "Resumen"],
  ["arranque", "Arranque"], // solo admin y director
  ["scope", "Scope"],
  ["peticiones", "Peticiones"], // lo que pide el cliente (no en laboratorio)
  ["tareas", "Tareas"],
  ["contenido", "Contenido"], // solo laboratorio
  ["archivos", "Archivos"],
  ["enlaces", "Enlaces"],
  ["accesos", "Accesos externos"], // solo admin y director
  ["actualizaciones", "Actualizaciones"],
] as const;

export default function ProjectDetailPage() {
  const params = useParams<{ id: string }>();
  const projectId = params.id;
  const router = useRouter();
  const searchParams = useSearchParams();
  const rawTab = searchParams.get("tab") || "resumen";
  const tab = rawTab === "notas" ? "actualizaciones" : rawTab; // enlaces antiguos
  const { isStaff, clients } = useAppData();
  const project = useProject(projectId);
  const { rows: links } = useLinks(projectId);
  const featured = Object.values(links).find((l) => l.featured);
  const [showEdit, setShowEdit] = useState(false);

  function setTab(t: string) {
    router.push(`/projects/${projectId}?tab=${t}`);
  }

  if (project === undefined) {
    return (
      <div className="content">
        <div className="empty">Cargando…</div>
      </div>
    );
  }
  if (project === null) {
    return (
      <div className="content">
        <div className="empty">Proyecto no encontrado, o no tienes acceso a él.</div>
      </div>
    );
  }

  const isLab = kindOf(project) === "laboratorio";

  return (
    <>
      <div className="topbar">
        <div>
          {/* El cliente es lo que se busca: va como título; el proyecto, debajo.
              En laboratorio no hay cliente: título = producto. */}
          <h1>{project.client_id && clients[project.client_id] ? clients[project.client_id].name : project.name}</h1>
          <div className="topbar-sub">
            {isLab ? (
              <span className="lab-tag">🧪 Laboratorio · producto propio</span>
            ) : project.client_id && clients[project.client_id] ? (
              project.name
            ) : (
              "Sin cliente"
            )}
          </div>
        </div>
        <div className="row" style={{ gap: 8 }}>
          {featured && (
            <a className="btn" href={featured.url} target="_blank" rel="noopener noreferrer" title={featured.url}>
              Abrir {featured.label.toLowerCase() === "demo" ? "demo" : featured.label} ↗
            </a>
          )}
          {isStaff && (
            <button className="btn" onClick={() => setShowEdit(true)}>
              Editar proyecto
            </button>
          )}
        </div>
      </div>
      <div className="content wide">
        <div className="tabs">
          {TABS.filter(
            ([key]) =>
              (!STAFF_TABS.includes(key) || isStaff) &&
              !(isLab && LAB_HIDDEN_TABS.includes(key)) &&
              !(!isLab && LAB_ONLY_TABS.includes(key)),
          ).map(([key, label]) => (
            <button
              key={key}
              className={"tab" + (tab === key ? " active" : "")}
              onClick={() => setTab(key)}
            >
              {label}
            </button>
          ))}
        </div>
        {(isLab && LAB_HIDDEN_TABS.includes(tab)) || (!isLab && LAB_ONLY_TABS.includes(tab)) ? (
          <ResumenTab project={project} />
        ) : tab === "contenido" ? (
          <ContentTab project={project} />
        ) : tab === "peticiones" ? (
          <RequestsTab project={project} />
        ) : tab === "scope" ? (
          <ScopeTab project={project} />
        ) : tab === "tareas" ? (
          <TasksTab project={project} />
        ) : tab === "archivos" ? (
          <FilesTab project={project} />
        ) : tab === "arranque" && isStaff ? (
          <ArranqueTab project={project} />
        ) : tab === "accesos" && isStaff ? (
          <AccessTab project={project} />
        ) : tab === "enlaces" ? (
          <LinksTab project={project} />
        ) : tab === "actualizaciones" ? (
          <NotesTab project={project} />
        ) : (
          <ResumenTab project={project} />
        )}
      </div>

      {showEdit && <ProjectFormModal project={project} onClose={() => setShowEdit(false)} />}
    </>
  );
}
