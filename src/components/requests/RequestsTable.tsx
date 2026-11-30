"use client";

import { useEffect, useRef, useState } from "react";
import { Modal } from "@/components/Modal";
import { useAppData } from "@/components/app-data";
import { createClient } from "@/lib/supabase/client";
import { toast } from "@/components/toast";
import { clientContacts, fmtDate } from "@/lib/format";
import { OUT_OF_SCOPE_NOTE, REQUEST_STATUSES, VIA_LABELS, requestStats } from "@/lib/requests";
import { removeRequestFiles } from "@/lib/requestFiles";
import {
  AttachButton,
  DraftList,
  OPS_ATTACH_LABELS,
  SavedFiles,
  filesFromPaste,
  useDropZone,
  useRequestDrafts,
  type SavedFile,
} from "@/components/requests/Attachments";
import type { ClientRequest, Project, RequestStatus, RequestVia } from "@/lib/database.types";

/** Los tres números de encima de la tabla: nuevas · abiertas · fuera de lo firmado. */
export function RequestStats({ rows }: { rows: ClientRequest[] }) {
  const s = requestStats(rows);
  return (
    <div className="req-stats">
      <div className="req-stat">
        <div className="n">{s.nuevas}</div>
        <div className="l">Nuevas</div>
      </div>
      <div className="req-stat">
        <div className="n">{s.abiertas}</div>
        <div className="l">Abiertas</div>
      </div>
      <div className="req-stat warn">
        <div className="n">{s.fuera}</div>
        <div className="l">Fuera de lo firmado</div>
      </div>
    </div>
  );
}

/**
 * Marca como vistas (seen_at) las peticiones nuevas que se están enseñando a
 * alguien de admin/dirección. Devuelve las que eran nuevas al abrir, para que
 * conserven el punto durante esta visita.
 */
export function useMarkSeen(rows: ClientRequest[], canMark: boolean) {
  const [fresh, setFresh] = useState<Set<string>>(() => new Set());
  const marking = useRef<Set<string>>(new Set());
  const unseenKey = rows
    .filter((r) => !r.seen_at)
    .map((r) => r.id)
    .sort()
    .join(",");

  useEffect(() => {
    if (!canMark || !unseenKey) return;
    const ids = unseenKey.split(",").filter((id) => !marking.current.has(id));
    if (!ids.length) return;
    ids.forEach((id) => marking.current.add(id));
    setFresh((prev) => new Set([...prev, ...ids]));
    createClient()
      .from("requests")
      .update({ seen_at: new Date().toISOString() })
      .in("id", ids)
      .is("seen_at", null)
      .then(({ error }) => {
        if (error) ids.forEach((id) => marking.current.delete(id));
      });
  }, [unseenKey, canMark]);

  return (r: ClientRequest) => !r.seen_at || fresh.has(r.id);
}

/**
 * La tabla de la demo: petición · estado · fuera de lo firmado · nota para el
 * cliente. Admin y director la editan; los devs del proyecto solo la ven.
 */
export function RequestsTable({
  rows,
  files,
  lang,
  isNew,
  onSaved,
  onRemoved,
}: {
  rows: ClientRequest[];
  /** Adjuntos por petición (useRequestFiles). */
  files: Record<string, SavedFile[]>;
  /** Idioma del portal del cliente (para la nota que se propone). */
  lang: (projectId: string) => "es" | "ca";
  isNew: (r: ClientRequest) => boolean;
  onSaved: (r: ClientRequest) => void;
  onRemoved: (id: string) => void;
}) {
  const { isStaff } = useAppData();

  async function patch(r: ClientRequest, change: Partial<ClientRequest>) {
    const next = { ...r, ...change, seen_at: r.seen_at || new Date().toISOString() };
    onSaved(next); // al momento; si falla, se vuelve atrás
    const { data, error } = await createClient()
      .from("requests")
      .update({ ...change, seen_at: next.seen_at })
      .eq("id", r.id)
      .select()
      .maybeSingle();
    if (error || !data) {
      onSaved(r);
      toast("No se pudo guardar" + (error ? ": " + error.message : ": no tienes permiso"));
      return;
    }
    onSaved(data as ClientRequest);
  }

  function toggleOut(r: ClientRequest, out: boolean) {
    const defaults = Object.values(OUT_OF_SCOPE_NOTE);
    const note = (r.client_note || "").trim();
    if (out && !note) patch(r, { out_of_scope: true, client_note: OUT_OF_SCOPE_NOTE[lang(r.project_id)] });
    // Al desmarcar se quita la nota solo si era la propuesta (una escrita a mano se queda)
    else if (!out && defaults.includes(note)) patch(r, { out_of_scope: false, client_note: null });
    else patch(r, { out_of_scope: out });
  }

  async function remove(r: ClientRequest) {
    const attached = files[r.id] || [];
    const extra = attached.length ? ` y ${attached.length === 1 ? "su archivo" : `sus ${attached.length} archivos`}` : "";
    if (!confirm(`¿Borrar esta petición${extra}? El cliente dejará de verla.\n\n«${r.text.slice(0, 140)}»`)) return;
    const { data, error } = await createClient().from("requests").delete().eq("id", r.id).select("id");
    if (error || !data?.length) {
      toast("No se pudo borrar" + (error ? ": " + error.message : ": no tienes permiso"));
      return;
    }
    await removeRequestFiles(attached.map((f) => f.path));
    onRemoved(r.id);
  }

  if (!rows.length) return null;

  return (
    <div className="req-table-wrap">
      <table className="req-table">
        <thead>
          <tr>
            <th style={{ width: "46%" }}>Petición</th>
            <th>Estado</th>
            <th>Fuera de lo firmado</th>
            <th>Nota para el cliente</th>
            {isStaff && <th aria-label="Acciones" />}
          </tr>
        </thead>
        <tbody>
          {rows.map((r) => (
            <tr key={r.id} className={isNew(r) ? "is-new" : ""}>
              <td>
                <div className="req-text">
                  {isNew(r) && <span className="req-dot" title="Nueva" />}
                  {r.text}
                  {r.urgent && <span className="req-urgent">Urgente</span>}
                </div>
                <SavedFiles files={files[r.id]} labels={OPS_ATTACH_LABELS} onError={toast} />
                <div className="req-meta">
                  {r.requested_by || "—"} · {fmtDate(r.created_at)} ·{" "}
                  <span className="req-via">vía {VIA_LABELS[r.via]?.es || r.via}</span>
                </div>
              </td>
              <td>
                <select
                  className={"req-status st-" + r.status}
                  value={r.status}
                  disabled={!isStaff}
                  onChange={(e) => patch(r, { status: e.target.value as RequestStatus })}
                >
                  {REQUEST_STATUSES.map((s) => (
                    <option key={s.value} value={s.value}>
                      {s.es}
                    </option>
                  ))}
                </select>
              </td>
              <td>
                <label className={"req-toggle" + (r.out_of_scope ? " on" : "")}>
                  <input
                    type="checkbox"
                    checked={r.out_of_scope}
                    disabled={!isStaff}
                    onChange={(e) => toggleOut(r, e.target.checked)}
                  />{" "}
                  {r.out_of_scope ? "Sí" : "No"}
                </label>
              </td>
              <td>
                <NoteField r={r} disabled={!isStaff} onSave={(v) => patch(r, { client_note: v })} />
              </td>
              {isStaff && (
                <td className="req-actions">
                  <button className="icon-btn" title="Borrar (solo para corregir errores)" onClick={() => remove(r)}>
                    ✕
                  </button>
                </td>
              )}
            </tr>
          ))}
        </tbody>
      </table>
    </div>
  );
}

function NoteField({ r, disabled, onSave }: { r: ClientRequest; disabled: boolean; onSave: (v: string | null) => void }) {
  const [val, setVal] = useState(r.client_note || "");
  const [prev, setPrev] = useState(r.client_note);
  // Si cambia desde fuera (otra persona, o al marcar «fuera de lo firmado»), se actualiza
  if (r.client_note !== prev) {
    setPrev(r.client_note);
    setVal(r.client_note || "");
  }
  function commit() {
    const clean = val.trim() || null;
    if (clean !== (r.client_note || null)) onSave(clean);
  }
  if (disabled) return <div className="req-note-ro">{r.client_note || <span className="muted">—</span>}</div>;
  return (
    <textarea
      className="req-note"
      rows={1}
      value={val}
      placeholder="Opcional: la ve el cliente"
      onChange={(e) => setVal(e.target.value)}
      onBlur={commit}
      onKeyDown={(e) => {
        if (e.key === "Enter" && !e.shiftKey) {
          e.preventDefault();
          (e.target as HTMLTextAreaElement).blur();
        }
      }}
    />
  );
}

/**
 * «+ Pasar una petición de correo o WhatsApp». Le aparece al cliente igual en
 * su lista, con «rebut per correu». Si no se pasa un proyecto, se elige.
 */
export function AddRequestModal({
  project,
  projects,
  onClose,
  onSaved,
}: {
  project?: Project;
  projects?: Project[];
  onClose: () => void;
  onSaved: (r: ClientRequest) => void;
}) {
  const { clients } = useAppData();
  const [projectId, setProjectId] = useState(project?.id || "");
  const [text, setText] = useState("");
  const [who, setWho] = useState("");
  const [via, setVia] = useState<RequestVia>("correo");
  const [urgent, setUrgent] = useState(false);
  const [saving, setSaving] = useState(false);
  const attach = useRequestDrafts(projectId, OPS_ATTACH_LABELS, toast);
  const drop = useDropZone((f) => projectId ? attach.add(f) : toast("Elige primero el proyecto"), saving);

  const current = project || projects?.find((p) => p.id === projectId);
  const client = current?.client_id ? clients[current.client_id] : undefined;
  const contacts = client ? clientContacts(client).map((c) => c.name).filter(Boolean) : [];

  async function handleSave() {
    if (!projectId) return toast("Elige el proyecto");
    if (!text.trim()) return toast("Escribe la petición");
    if (!who.trim()) return toast("¿Quién la pide?");
    if (attach.uploading) return toast("Espera a que terminen de subir los archivos");
    setSaving(true);
    const { data, error } = await createClient()
      .from("requests")
      .insert({
        project_id: projectId,
        text: text.trim(),
        requested_by: who.trim(),
        via,
        urgent,
        // La pasa alguien del equipo: ya está vista
        seen_at: new Date().toISOString(),
      })
      .select()
      .single();
    if (error || !data) {
      setSaving(false);
      toast("No se pudo guardar: " + (error?.message || "no tienes permiso"));
      return;
    }
    if (attach.ready.length) {
      const { error: fErr } = await createClient()
        .from("request_files")
        .insert(attach.ready.map((f) => ({ request_id: data.id, project_id: projectId, storage_path: f.path, filename: f.name })));
      if (fErr) toast("La petición se ha guardado, pero no los archivos: " + fErr.message);
    }
    setSaving(false);
    attach.clear();
    onSaved(data as ClientRequest);
    toast("Petición añadida. El cliente ya la ve en su portal.");
    onClose();
  }

  // Cerrar sin guardar: lo que se había subido se borra
  function cancel() {
    void removeRequestFiles(attach.ready.map((f) => f.path));
    onClose();
  }

  return (
    <Modal title="Pasar una petición de correo o WhatsApp" onClose={cancel} onSave={handleSave} saving={saving} saveLabel="Añadir petición">
      {!project && (
        <div className="field">
          <label>Proyecto</label>
          <select
            value={projectId}
            onChange={(e) => {
              // Los archivos van en la carpeta del proyecto: al cambiarlo se quitan
              attach.drafts.forEach((d) => attach.remove(d.key));
              setProjectId(e.target.value);
            }}
          >
            <option value="">Elige…</option>
            {(projects || []).map((p) => (
              <option key={p.id} value={p.id}>
                {(p.client_id && clients[p.client_id]?.name) || "Sin cliente"} · {p.name}
              </option>
            ))}
          </select>
        </div>
      )}
      <div className="field">
        <label>Petición (tal cual llegó)</label>
        <div className={"req-drop" + (drop.over ? " over" : "")} {...drop.props}>
          <textarea
            value={text}
            onChange={(e) => setText(e.target.value)}
            onPaste={(e) => {
              const pasted = filesFromPaste(e);
              if (!pasted.length) return;
              e.preventDefault();
              if (!projectId) return toast("Elige primero el proyecto");
              attach.add(pasted);
            }}
            rows={3}
            autoFocus
          />
          <DraftList drafts={attach.drafts} labels={OPS_ATTACH_LABELS} onRemove={attach.remove} />
          <div className="req-attach-row">
            <AttachButton labels={OPS_ATTACH_LABELS} onFiles={attach.add} disabled={!projectId || saving} />
            <span className="muted">Capturas del WhatsApp o archivos del correo. También puedes pegarlas (⌘V).</span>
          </div>
        </div>
      </div>
      <div className="field">
        <label>Quién la pide</label>
        <input type="text" value={who} onChange={(e) => setWho(e.target.value)} list="req-contacts" placeholder="Nombre" />
        <datalist id="req-contacts">
          {contacts.map((n) => (
            <option key={n} value={n} />
          ))}
        </datalist>
      </div>
      <div className="field">
        <label>Cómo llegó</label>
        <select value={via} onChange={(e) => setVia(e.target.value as RequestVia)}>
          <option value="correo">Correo</option>
          <option value="whatsapp">WhatsApp</option>
          <option value="reunion">Reunión</option>
        </select>
      </div>
      <label className="links-check">
        <input type="checkbox" checked={urgent} onChange={(e) => setUrgent(e.target.checked)} />
        <span>Es urgente</span>
      </label>
    </Modal>
  );
}
