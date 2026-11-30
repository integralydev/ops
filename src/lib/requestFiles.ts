"use client";

import { createClient } from "@/lib/supabase/client";
import { safeStorageName } from "@/lib/uploads";

// Archivos de las peticiones (capturas, PDF…). Bucket privado: ruta
// <project_id>/<carpeta>/<archivo>. Los límites son los mismos que pone el
// bucket en la base de datos (migración 2026-11-30b).
export const REQUEST_BUCKET = "request-files";
export const REQUEST_MAX_FILES = 5;
export const REQUEST_MAX_BYTES = 25 * 1024 * 1024;
export const REQUEST_TYPES = [
  "image/png", "image/jpeg", "image/gif", "image/webp", "image/heic", "image/heif",
  "application/pdf",
  "video/mp4", "video/quicktime", "video/webm",
  "audio/mpeg", "audio/mp4", "audio/x-m4a", "audio/ogg", "audio/webm", "audio/wav",
  "text/plain", "text/csv",
  "application/msword",
  "application/vnd.openxmlformats-officedocument.wordprocessingml.document",
  "application/vnd.ms-excel",
  "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
  "application/vnd.ms-powerpoint",
  "application/vnd.openxmlformats-officedocument.presentationml.presentation",
  "application/zip",
];
/** Para el selector de archivos del navegador. */
export const REQUEST_ACCEPT = REQUEST_TYPES.join(",");

export type RequestFileCheck = "ok" | "big" | "type";

export function checkRequestFile(f: File): RequestFileCheck {
  if (f.size > REQUEST_MAX_BYTES) return "big";
  if (!REQUEST_TYPES.includes(f.type)) return "type";
  return "ok";
}

/** Una captura pegada llega como «image.png»: se le pone un nombre con fecha. */
export function nameForPasted(f: File) {
  if (f.name && f.name !== "image.png") return f.name;
  const d = new Date();
  const p = (n: number) => String(n).padStart(2, "0");
  return `captura-${d.getFullYear()}${p(d.getMonth() + 1)}${p(d.getDate())}-${p(d.getHours())}${p(d.getMinutes())}${p(d.getSeconds())}.png`;
}

/** Sube un archivo y devuelve su ruta (o null si falla). */
export async function uploadRequestFile(projectId: string, folder: string, file: File, name = file.name) {
  const path = `${projectId}/${folder}/${crypto.randomUUID().slice(0, 8)}-${safeStorageName(name)}`;
  const { error } = await createClient()
    .storage.from(REQUEST_BUCKET)
    .upload(path, file, { contentType: file.type || undefined });
  return error ? null : path;
}

export async function removeRequestFiles(paths: string[]) {
  if (paths.length) await createClient().storage.from(REQUEST_BUCKET).remove(paths);
}

/** URL temporal (10 min) para ver o descargar un adjunto. */
export async function requestFileUrl(path: string, download?: string) {
  const { data, error } = await createClient()
    .storage.from(REQUEST_BUCKET)
    .createSignedUrl(path, 600, download ? { download } : undefined);
  return error || !data ? null : data.signedUrl;
}

export function isImageType(type: string | null | undefined) {
  return !!type && type.startsWith("image/") && type !== "image/heic" && type !== "image/heif";
}

export function fmtBytes(n: number | null | undefined) {
  if (!n) return "";
  if (n < 1024 * 1024) return `${Math.max(1, Math.round(n / 1024))} KB`;
  return `${(n / 1024 / 1024).toFixed(1).replace(".0", "")} MB`;
}
