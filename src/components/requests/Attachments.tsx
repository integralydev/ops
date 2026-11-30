"use client";

import { useEffect, useRef, useState } from "react";
import { createClient } from "@/lib/supabase/client";
import {
  REQUEST_ACCEPT,
  REQUEST_BUCKET,
  REQUEST_MAX_FILES,
  checkRequestFile,
  fmtBytes,
  isImageType,
  nameForPasted,
  removeRequestFiles,
  requestFileUrl,
  uploadRequestFile,
} from "@/lib/requestFiles";

// Adjuntos de las peticiones: lo mismo en el portal del cliente y en el OPS.
// Los textos llegan por props (el portal va en es/ca; el OPS, en castellano).

export interface AttachLabels {
  attach: string;
  hint: string;
  uploading: string;
  remove: string;
  tooMany: string;
  tooBig: (n: string) => string;
  badType: (n: string) => string;
  uploadError: (n: string) => string;
  openError: string;
}

export const OPS_ATTACH_LABELS: AttachLabels = {
  attach: "Adjuntar captura o archivo",
  hint: "También puedes pegar una captura (⌘V) o arrastrarla aquí.",
  uploading: "Subiendo…",
  remove: "Quitar",
  tooMany: "Máximo 5 archivos por petición.",
  tooBig: (n) => `«${n}» pesa más de 25 MB.`,
  badType: (n) => `«${n}»: ese tipo de archivo no se puede adjuntar.`,
  uploadError: (n) => `No se pudo subir «${n}».`,
  openError: "No se pudo abrir el archivo.",
};

export interface Draft {
  key: string;
  name: string;
  type: string;
  size: number;
  preview: string | null;
  path: string | null;
  state: "uploading" | "done" | "error";
}

/**
 * Archivos de una petición que aún no se ha enviado. Cada uno se sube en
 * cuanto se añade (así «Enviar» es inmediato). Quitar uno lo borra del bucket.
 */
export function useRequestDrafts(projectId: string, labels: AttachLabels, onError: (msg: string) => void) {
  const [drafts, setDrafts] = useState<Draft[]>([]);
  const folder = useRef(crypto.randomUUID());
  const count = useRef(0);

  function add(files: File[]) {
    for (const f of files) {
      const name = nameForPasted(f);
      if (count.current >= REQUEST_MAX_FILES) {
        onError(labels.tooMany);
        return;
      }
      const check = checkRequestFile(f);
      if (check !== "ok") {
        onError(check === "big" ? labels.tooBig(name) : labels.badType(name));
        continue;
      }
      count.current++;
      const key = crypto.randomUUID();
      const preview = isImageType(f.type) ? URL.createObjectURL(f) : null;
      setDrafts((d) => [...d, { key, name, type: f.type, size: f.size, preview, path: null, state: "uploading" }]);
      void uploadRequestFile(projectId, folder.current, f, name).then((path) => {
        if (!path) onError(labels.uploadError(name));
        setDrafts((d) => d.map((x) => (x.key === key ? { ...x, path, state: path ? "done" : "error" } : x)));
      });
    }
  }

  function remove(key: string) {
    const d = drafts.find((x) => x.key === key);
    if (!d) return;
    count.current--;
    if (d.preview) URL.revokeObjectURL(d.preview);
    if (d.path) void removeRequestFiles([d.path]);
    setDrafts((all) => all.filter((x) => x.key !== key));
  }

  /** Tras enviar: se vacía sin borrar nada del bucket (ya es de la petición). */
  function clear() {
    drafts.forEach((d) => d.preview && URL.revokeObjectURL(d.preview));
    count.current = 0;
    folder.current = crypto.randomUUID();
    setDrafts([]);
  }

  const uploading = drafts.some((d) => d.state === "uploading");
  const ready = drafts.filter((d) => d.state === "done" && d.path).map((d) => ({ path: d.path!, name: d.name }));
  return { drafts, add, remove, clear, uploading, ready };
}

/** Archivos de un evento de pegar (solo si hay archivos: el texto se pega normal). */
export function filesFromPaste(e: React.ClipboardEvent) {
  return Array.from(e.clipboardData?.files || []);
}

/** Zona para soltar archivos: devuelve props para el contenedor y si hay algo encima. */
export function useDropZone(onFiles: (f: File[]) => void, disabled = false) {
  const [over, setOver] = useState(false);
  const props = {
    onDragOver: (e: React.DragEvent) => {
      if (disabled || !e.dataTransfer.types.includes("Files")) return;
      e.preventDefault();
      setOver(true);
    },
    onDragLeave: (e: React.DragEvent) => {
      if (!e.currentTarget.contains(e.relatedTarget as Node)) setOver(false);
    },
    onDrop: (e: React.DragEvent) => {
      if (disabled || !e.dataTransfer.files.length) return;
      e.preventDefault();
      setOver(false);
      onFiles(Array.from(e.dataTransfer.files));
    },
  };
  return { over, props };
}

/** Botón «Adjuntar» con su selector de archivos. */
export function AttachButton({
  labels,
  onFiles,
  disabled,
  className = "req-attach-btn",
}: {
  labels: AttachLabels;
  onFiles: (f: File[]) => void;
  disabled?: boolean;
  className?: string;
}) {
  const input = useRef<HTMLInputElement>(null);
  return (
    <>
      <button type="button" className={className} onClick={() => input.current?.click()} disabled={disabled}>
        <ClipIcon /> {labels.attach}
      </button>
      <input
        ref={input}
        type="file"
        multiple
        accept={REQUEST_ACCEPT}
        hidden
        onChange={(e) => {
          onFiles(Array.from(e.target.files || []));
          e.target.value = "";
        }}
      />
    </>
  );
}

/** Lo que se va a enviar: miniaturas de las imágenes y fichas del resto. */
export function DraftList({ drafts, labels, onRemove }: { drafts: Draft[]; labels: AttachLabels; onRemove: (key: string) => void }) {
  if (!drafts.length) return null;
  return (
    <div className="req-files">
      {drafts.map((d) => (
        <div key={d.key} className={"req-file" + (d.state === "error" ? " err" : "") + (d.preview ? " img" : "")}>
          {d.preview ? (
            // eslint-disable-next-line @next/next/no-img-element -- vista previa local (blob:)
            <img src={d.preview} alt="" />
          ) : (
            <FileIcon />
          )}
          <span className="req-file-name" title={d.name}>
            {d.name}
          </span>
          <span className="req-file-meta">{d.state === "uploading" ? labels.uploading : fmtBytes(d.size)}</span>
          <button type="button" className="req-file-x" onClick={() => onRemove(d.key)} aria-label={`${labels.remove} ${d.name}`} title={labels.remove}>
            ×
          </button>
        </div>
      ))}
    </div>
  );
}

export interface SavedFile {
  id: string;
  name: string;
  type: string | null;
  size: number | null;
  path: string;
}

/** Adjuntos de una petición ya enviada. Clic: se abre en otra pestaña. */
export function SavedFiles({ files, labels, onError }: { files: SavedFile[] | undefined; labels: AttachLabels; onError: (m: string) => void }) {
  const [thumbs, setThumbs] = useState<Record<string, string>>({});
  const imgs = (files || []).filter((f) => isImageType(f.type));
  const imgKey = imgs.map((f) => f.path).join("|");

  useEffect(() => {
    if (!imgKey) return;
    let alive = true;
    createClient()
      .storage.from(REQUEST_BUCKET)
      .createSignedUrls(imgKey.split("|"), 600)
      .then(({ data }) => {
        if (!alive || !data) return;
        const t: Record<string, string> = {};
        data.forEach((d) => d.path && d.signedUrl && (t[d.path] = d.signedUrl));
        setThumbs(t);
      });
    return () => {
      alive = false;
    };
  }, [imgKey]);

  if (!files?.length) return null;

  async function open(f: SavedFile) {
    // Se abre la pestaña antes de pedir la URL: si no, Safari la bloquea
    const w = window.open("", "_blank");
    const url = await requestFileUrl(f.path, isImageType(f.type) || f.type === "application/pdf" ? undefined : f.name);
    if (!url) {
      w?.close();
      onError(labels.openError);
      return;
    }
    if (w) {
      w.opener = null;
      w.location.href = url;
    } else window.location.assign(url);
  }

  return (
    <div className="req-files saved">
      {files.map((f) => (
        <button key={f.id} type="button" className={"req-file" + (thumbs[f.path] ? " img" : "")} onClick={() => open(f)} title={f.name}>
          {thumbs[f.path] ? (
            // eslint-disable-next-line @next/next/no-img-element -- URL firmada temporal de Supabase
            <img src={thumbs[f.path]} alt="" />
          ) : (
            <FileIcon />
          )}
          <span className="req-file-name">{f.name}</span>
          {f.size ? <span className="req-file-meta">{fmtBytes(f.size)}</span> : null}
        </button>
      ))}
    </div>
  );
}

function ClipIcon() {
  return (
    <svg width="15" height="15" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round" aria-hidden>
      <path d="m21.44 11.05-9.19 9.19a6 6 0 0 1-8.49-8.49l8.57-8.57A4 4 0 1 1 18 8.84l-8.59 8.57a2 2 0 0 1-2.83-2.83l8.49-8.48" />
    </svg>
  );
}

function FileIcon() {
  return (
    <svg className="req-file-ico" width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round" aria-hidden>
      <path d="M14.5 2H6a2 2 0 0 0-2 2v16a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2V7.5L14.5 2z" />
      <polyline points="14 2 14 8 20 8" />
    </svg>
  );
}
