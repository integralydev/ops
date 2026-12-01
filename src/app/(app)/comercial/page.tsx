"use client";

import { useMemo, useState } from "react";
import { useRouter } from "next/navigation";
import { useAppData } from "@/components/app-data";
import { Avatar } from "@/components/Avatar";
import { useProspects } from "@/lib/hooks/useProspects";
import { ProspectFormModal, useSalesPeople } from "@/components/comercial/ProspectFormModal";
import { PrioritySelect, ProspectStatusSelect, isOverdue, isStale, priorityRank, todayISO } from "@/components/comercial/shared";
import {
  PROSPECT_SOURCES,
  PROSPECT_STALE_DAYS,
  PROSPECT_STATUSES,
  PROSPECT_ZONES,
  fmtDate,
  fmtRelative,
} from "@/lib/format";
import type { Prospect, ProspectStatus } from "@/lib/database.types";
import { Icon, type IconName } from "@/components/Icon";

type Quick = "stale" | "overdue" | null;

// Comercial: embudo de empresas a las que queremos vender, antes de que haya
// proyecto. Solo la ven admin y comercial (RLS en prospects).
export default function ComercialPage() {
  const { nameFor, isAdmin } = useAppData();
  const people = useSalesPeople();
  const { prospects, loading, upsertLocal } = useProspects();
  const router = useRouter();
  const [showNew, setShowNew] = useState(false);

  const [q, setQ] = useState("");
  const [status, setStatus] = useState<ProspectStatus | "all">("all");
  const [zone, setZone] = useState("all");
  const [source, setSource] = useState("all");
  const [owner, setOwner] = useState("all");
  const [quick, setQuick] = useState<Quick>(null);
  const [sector, setSector] = useState("all");
  const [priority, setPriority] = useState("all");
  const [sortBy, setSortBy] = useState<"action" | "priority">("action");
  // Solo admin: por defecto, solo su prospección (las privadas); las
  // compartidas con Comercial quedan a un clic, discretas.
  // (RLS ya no le manda las privadas a quien no es admin)
  const [adminScope, setScope] = useState<"all" | "shared" | "private">("private");
  const scope = isAdmin ? adminScope : "all";

  const everything = useMemo(() => Object.values(prospects), [prospects]);
  // El resumen y la lista cuentan según lo elegido arriba
  const all = everything.filter((p) => scope === "all" || (scope === "private" ? p.is_private : !p.is_private));
  const sectors = [...new Set(everything.map((p) => (p.sector || "").trim()).filter(Boolean))].sort((a, b) =>
    a.localeCompare(b, "es"),
  );
  const privateCount = everything.filter((p) => p.is_private).length;
  const today = todayISO();
  const countBy = (s: ProspectStatus) => all.filter((p) => p.status === s).length;
  const staleCount = all.filter((p) => isStale(p)).length;
  const overdueCount = all.filter((p) => isOverdue(p, today)).length;

  const isOpen = (p: Prospect) => PROSPECT_STATUSES.find((s) => s.value === p.status)?.open ?? true;
  const needle = q.trim().toLowerCase();
  // Cada filtro por separado, para contar cuántas quedarían al pulsar cada
  // pastilla (contando el resto de filtros que ya están puestos).
  type Dim = "status" | "zone" | "source" | "owner" | "sector" | "priority" | "quick" | "q";
  const passes = (p: Prospect, skip?: Dim) =>
    (skip === "status" || status === "all" || p.status === status) &&
    (skip === "zone" || zone === "all" || (zone === "none" ? !p.zone : p.zone === zone)) &&
    (skip === "source" || source === "all" || p.source === source) &&
    (skip === "owner" || owner === "all" || (owner === "none" ? !p.owner_id : p.owner_id === owner)) &&
    (skip === "sector" || sector === "all" || (sector === "none" ? !(p.sector || "").trim() : (p.sector || "").trim() === sector)) &&
    (skip === "priority" || priority === "all" || (priority === "none" ? !p.priority : p.priority === priority)) &&
    (skip === "quick" || ((quick !== "stale" || isStale(p)) && (quick !== "overdue" || isOverdue(p, today)))) &&
    (skip === "q" ||
      !needle ||
      p.name.toLowerCase().includes(needle) ||
      p.city.toLowerCase().includes(needle) ||
      (p.address || "").toLowerCase().includes(needle) ||
      (p.sector || "").toLowerCase().includes(needle) ||
      (p.app_code || "").toLowerCase().includes(needle));
  /** Cuántas hay por cada valor de un filtro, con el resto de filtros aplicados. */
  function facet(dim: Dim, key: (p: Prospect) => string) {
    const m = new Map<string, number>();
    for (const p of all) if (passes(p, dim)) m.set(key(p), (m.get(key(p)) || 0) + 1);
    return m;
  }
  const byPriority = facet("priority", (p) => p.priority || "none");
  const byOwner = facet("owner", (p) => p.owner_id || "none");
  const bySector = facet("sector", (p) => (p.sector || "").trim() || "none");
  const byZone = facet("zone", (p) => p.zone || "none");
  const bySource = facet("source", (p) => p.source);
  const byStatus = facet("status", (p) => p.status);
  const topSectors = [...bySector.entries()]
    .filter(([k]) => k !== "none")
    .sort((a, b) => b[1] - a[1] || a[0].localeCompare(b[0], "es"));

  const list = all
    .filter((p) => passes(p))
    // Primero lo que sigue en juego; dentro, lo que tiene acción más próxima.
    // "Por prioridad": A, B, C y sin prioridad, y dentro de cada una lo mismo.
    .sort(
      (a, b) =>
        (sortBy === "priority" ? priorityRank(a) - priorityRank(b) : 0) ||
        Number(!isOpen(a)) - Number(!isOpen(b)) ||
        (a.next_action_date || "9999").localeCompare(b.next_action_date || "9999") ||
        a.name.localeCompare(b.name, "es"),
    );

  const filtered =
    !!needle ||
    status !== "all" ||
    zone !== "all" ||
    source !== "all" ||
    owner !== "all" ||
    sector !== "all" ||
    priority !== "all" ||
    !!quick;
  function clearFilters() {
    setSector("all");
    setPriority("all");
    setQ("");
    setStatus("all");
    setZone("all");
    setSource("all");
    setOwner("all");
    setQuick(null);
  }

  // Los cuatro pasos del embudo van grandes; cerradas y descartadas, en Filtros
  const FUNNEL: { value: ProspectStatus; icon: IconName; tone: string }[] = [
    { value: "sin_contactar", icon: "target", tone: "g" },
    { value: "contactada", icon: "phone", tone: "p" },
    { value: "reunion_hecha", icon: "users", tone: "in" },
    { value: "propuesta_enviada", icon: "file", tone: "w" },
  ];

  return (
    <>
      <div className="topbar">
        <div>
          <h1>{scope === "private" ? "Mi prospección" : "Comercial"}</h1>
          <div className="topbar-sub">Empresas a las que queremos vender</div>
        </div>
        <button className="btn btn-primary btn-icon" onClick={() => setShowNew(true)}>
          <Icon name="plus" size={16} /> Nueva empresa
        </button>
      </div>
      <div className="content wide">
        {isAdmin && (
          <div className="com-scope-quiet">
            {scope === "private" ? (
              <button className="link-quiet" onClick={() => setScope("shared")}>
                Ver las compartidas con Comercial ({everything.length - privateCount})
              </button>
            ) : (
              <>
                <span>
                  Viendo {scope === "shared" ? "las compartidas" : "todas"} ·{" "}
                </span>
                <button className="link-quiet" onClick={() => setScope("private")}>
                  Volver a mi prospección
                </button>
                {scope === "shared" && (
                  <>
                    {" · "}
                    <button className="link-quiet" onClick={() => setScope("all")}>
                      Ver todas
                    </button>
                  </>
                )}
              </>
            )}
          </div>
        )}

        <div className="funnel">
          {FUNNEL.map((f) => {
            const label = PROSPECT_STATUSES.find((s) => s.value === f.value)?.label || f.value;
            return (
              <button
                key={f.value}
                className={"card funnel-tile" + (status === f.value ? " active" : "")}
                onClick={() => {
                  setQuick(null);
                  setStatus(status === f.value ? "all" : f.value);
                }}
              >
                <div className={`ico ico-${f.tone}`}>
                  <Icon name={f.icon} size={20} />
                </div>
                <div>
                  <b>{countBy(f.value)}</b>
                  <span>{label}</span>
                </div>
              </button>
            );
          })}
        </div>

        {(overdueCount > 0 || staleCount > 0) && (
          <div className="com-alerts">
            <Icon name="alert" size={17} />
            <span>Para mover:</span>
            {overdueCount > 0 && (
              <button
                className={"alert-chip" + (quick === "overdue" ? " active" : "")}
                onClick={() => setQuick(quick === "overdue" ? null : "overdue")}
                title="Empresas con la próxima acción ya vencida"
              >
                <b>{overdueCount}</b> con la acción vencida
              </button>
            )}
            {staleCount > 0 && (
              <button
                className={"alert-chip" + (quick === "stale" ? " active" : "")}
                onClick={() => setQuick(quick === "stale" ? null : "stale")}
                title={`Empresas en juego sin ningún cambio ni nota en más de ${PROSPECT_STALE_DAYS} días`}
              >
                <b>{staleCount}</b> sin tocar en +{PROSPECT_STALE_DAYS} días
              </button>
            )}
          </div>
        )}

        <div className="com-bar">
          <label className="search-box">
            <Icon name="search" size={17} />
            <input
              type="search"
              placeholder="Buscar empresa, población o sector…"
              value={q}
              onChange={(e) => setQ(e.target.value)}
            />
          </label>
          <select
            className="scope-select com-sort"
            value={sortBy}
            onChange={(e) => setSortBy(e.target.value as "action" | "priority")}
            title="Ordenar"
          >
            <option value="action">Por próxima acción</option>
            <option value="priority">Por prioridad</option>
          </select>
        </div>

        <div className="card com-facets">
          <FacetRow label="Prioridad">
            {(["A", "B", "C"] as const).map((v) => (
              <Chip key={v} on={priority === v} n={byPriority.get(v) || 0} onClick={() => setPriority(priority === v ? "all" : v)} title={`Prioridad ${v}`}>
                <span className={`prio-dot is-${v}`}>{v}</span>
              </Chip>
            ))}
            <Chip on={priority === "none"} n={byPriority.get("none") || 0} onClick={() => setPriority(priority === "none" ? "all" : "none")}>
              <span className="prio-dot is-none">·</span> Pendiente de llamar
            </Chip>
          </FacetRow>

          {people.length > 0 && (
            <FacetRow label="Responsable">
              {people.map(([id, t]) => (
                <Chip key={id} on={owner === id} n={byOwner.get(id) || 0} onClick={() => setOwner(owner === id ? "all" : id)}>
                  <Avatar id={id} name={t.full_name} size={20} /> {(t.full_name || "Sin nombre").split(" ")[0]}
                </Chip>
              ))}
              {(byOwner.get("none") || 0) > 0 && (
                <Chip on={owner === "none"} n={byOwner.get("none") || 0} onClick={() => setOwner(owner === "none" ? "all" : "none")}>
                  Sin responsable
                </Chip>
              )}
            </FacetRow>
          )}

          {topSectors.length > 0 && (
            <FacetRow label="Sector">
              {topSectors.slice(0, 8).map(([k, n]) => (
                <Chip key={k} on={sector === k} n={n} onClick={() => setSector(sector === k ? "all" : k)} title={k}>
                  <span className="facet-text">{k}</span>
                </Chip>
              ))}
              {sector !== "all" && sector !== "none" && !topSectors.slice(0, 8).some(([k]) => k === sector) && (
                <Chip on n={bySector.get(sector) || 0} onClick={() => setSector("all")} title={sector}>
                  <span className="facet-text">{sector}</span>
                </Chip>
              )}
              {topSectors.length > 8 && (
                <select className="facet-more" value="" onChange={(e) => e.target.value && setSector(e.target.value)} aria-label="Más sectores">
                  <option value="">+{topSectors.length - 8} sectores…</option>
                  {topSectors.slice(8).map(([k, n]) => (
                    <option key={k} value={k}>
                      {k} ({n})
                    </option>
                  ))}
                </select>
              )}
            </FacetRow>
          )}

          <div className="facet-pair">
            <FacetRow label="Zona">
              {PROSPECT_ZONES.map((z) => (
                <Chip key={z.value} on={zone === z.value} n={byZone.get(z.value) || 0} onClick={() => setZone(zone === z.value ? "all" : z.value)}>
                  {z.label}
                </Chip>
              ))}
              {(byZone.get("none") || 0) > 0 && (
                <Chip on={zone === "none"} n={byZone.get("none") || 0} onClick={() => setZone(zone === "none" ? "all" : "none")}>
                  Sin zona
                </Chip>
              )}
            </FacetRow>
            {[...bySource.keys()].length > 1 || source !== "all" ? (
              <FacetRow label="Origen">
                {PROSPECT_SOURCES.filter((o) => (bySource.get(o.value) || 0) > 0 || source === o.value).map((o) => (
                  <Chip key={o.value} on={source === o.value} n={bySource.get(o.value) || 0} onClick={() => setSource(source === o.value ? "all" : o.value)}>
                    {o.label}
                  </Chip>
                ))}
              </FacetRow>
            ) : null}
            <FacetRow label="Fuera del embudo">
              {(["cerrada", "descartada"] as const).map((v) => (
                <Chip key={v} on={status === v} n={byStatus.get(v) || 0} onClick={() => { setQuick(null); setStatus(status === v ? "all" : v); }}>
                  {PROSPECT_STATUSES.find((x) => x.value === v)?.label}s
                </Chip>
              ))}
            </FacetRow>
          </div>
        </div>

        <div className="com-listhead">
          <span>
            {list.length === all.length ? `${all.length} empresas` : `${list.length} de ${all.length} empresas`}
          </span>
          {filtered && (
            <button className="section-link" onClick={clearFilters}>
              Quitar filtros
            </button>
          )}
        </div>

        {loading ? (
          <div className="empty">Cargando…</div>
        ) : all.length === 0 ? (
          <div className="empty">Todavía no hay empresas. Añade la primera con «Nueva empresa».</div>
        ) : list.length === 0 ? (
          <div className="empty">Ninguna empresa coincide con estos filtros.</div>
        ) : (
          <div className="card com-list">
            {list.map((p) => {
              const overdue = isOverdue(p, today);
              const stale = isStale(p);
              return (
                <div
                  key={p.id}
                  className="com-item"
                  role="link"
                  tabIndex={0}
                  onClick={() => router.push(`/comercial/${p.id}`)}
                  onKeyDown={(e) => {
                    if (e.key === "Enter") router.push(`/comercial/${p.id}`);
                  }}
                >
                  <PrioritySelect prospect={p} onUpdated={upsertLocal} />
                  <div className="com-item-body">
                    <div className="com-item-name">
                      <span className="nm">{p.name}</span>
                      {p.is_private && (
                        <span className="com-lock" title="Privada: solo la ven los admin">
                          <Icon name="lock" size={13} />
                        </span>
                      )}
                      {(p.city || p.sector) && (
                        <span className="com-item-meta">{[p.city, p.sector].filter(Boolean).join(" · ")}</span>
                      )}
                    </div>
                    {p.next_action || p.next_action_date ? (
                      <div className={"com-item-next" + (overdue ? " is-overdue" : "")}>
                        {p.next_action_date && (
                          <b>
                            {overdue && <Icon name="clock" size={13} />}
                            {fmtDate(p.next_action_date)}
                          </b>
                        )}
                        {p.next_action && <span>{p.next_action}</span>}
                      </div>
                    ) : (
                      <div className="com-item-next none">Sin próxima acción</div>
                    )}
                  </div>
                  <div className="com-item-side">
                    {stale && (
                      <span className="stale-dot" title={`Sin tocar desde ${fmtRelative(p.last_touched_at)}`} />
                    )}
                    <ProspectStatusSelect prospect={p} onUpdated={upsertLocal} />
                    {p.owner_id ? (
                      <span title={nameFor(p.owner_id)}>
                        <Avatar id={p.owner_id} name={nameFor(p.owner_id)} size={26} />
                      </span>
                    ) : (
                      <span className="no-owner" title="Sin responsable" />
                    )}
                  </div>
                </div>
              );
            })}
          </div>
        )}
      </div>

      {showNew && (
        <ProspectFormModal
          sectors={sectors}
          startPrivate={isAdmin && scope === "private"}
          onClose={() => setShowNew(false)}
          onSaved={(row) => {
            upsertLocal(row);
            router.push(`/comercial/${row.id}`);
          }}
        />
      )}
    </>
  );
}

function FacetRow({ label, children }: { label: string; children: React.ReactNode }) {
  return (
    <div className="facet-row">
      <span className="facet-label">{label}</span>
      <div className="facet-chips">{children}</div>
    </div>
  );
}

function Chip({
  on,
  n,
  onClick,
  title,
  children,
}: {
  on: boolean;
  n: number;
  onClick: () => void;
  title?: string;
  children: React.ReactNode;
}) {
  return (
    <button
      type="button"
      className={"facet-chip" + (on ? " on" : "") + (n === 0 && !on ? " empty" : "")}
      onClick={onClick}
      title={title}
      aria-pressed={on}
    >
      {children}
      <span className="facet-n">{n}</span>
    </button>
  );
}
