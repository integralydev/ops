"use client";

import { useCallback, useEffect, useId, useMemo, useState } from "react";
import { createClient } from "@/lib/supabase/client";
import type { ClientRequest, RequestFile } from "@/lib/database.types";
import type { SavedFile } from "@/components/requests/Attachments";

/**
 * Todas las peticiones que puede ver quien está conectado (RLS: admin y
 * director todas; devs las de sus proyectos). Se vuelve a leer con cada
 * cambio en vivo y al volver a la pestaña del navegador.
 */
export function useAllRequests(enabled = true) {
  const [rows, setRows] = useState<Record<string, ClientRequest>>({});
  const [loading, setLoading] = useState(true);
  const supabase = useMemo(() => createClient(), []);
  const uid = useId();

  const fetchAll = useCallback(async () => {
    const { data } = await supabase.from("requests").select("*").order("created_at", { ascending: false });
    const r: Record<string, ClientRequest> = {};
    (data || []).forEach((row) => (r[row.id] = row as ClientRequest));
    setRows(r);
    setLoading(false);
  }, [supabase]);

  useEffect(() => {
    if (!enabled) return;
    let alive = true;
    const refresh = () => {
      if (alive) fetchAll();
    };
    refresh();
    window.addEventListener("focus", refresh);
    const channel = supabase
      .channel(`requests-all-${uid}`)
      .on("postgres_changes", { event: "*", schema: "public", table: "requests" }, refresh)
      .subscribe();
    return () => {
      alive = false;
      window.removeEventListener("focus", refresh);
      supabase.removeChannel(channel);
    };
  }, [enabled, fetchAll, supabase, uid]);

  const upsertLocal = (row: ClientRequest) => setRows((prev) => ({ ...prev, [row.id]: row }));
  const removeLocal = (id: string) =>
    setRows((prev) => {
      const next = { ...prev };
      delete next[id];
      return next;
    });

  return { rows, loading, upsertLocal, removeLocal };
}

/** Número de peticiones nuevas (sin ver por nadie del equipo) de todos los proyectos. Para el menú. */
export function useNewRequestsCount(enabled: boolean) {
  const [count, setCount] = useState(0);
  const supabase = useMemo(() => createClient(), []);
  const uid = useId();

  useEffect(() => {
    if (!enabled) return;
    let alive = true;
    const refresh = async () => {
      const { count: n } = await supabase
        .from("requests")
        .select("id", { count: "exact", head: true })
        .is("seen_at", null);
      if (alive) setCount(n || 0);
    };
    refresh();
    window.addEventListener("focus", refresh);
    const channel = supabase
      .channel(`requests-count-${uid}`)
      .on("postgres_changes", { event: "*", schema: "public", table: "requests" }, refresh)
      .subscribe();
    return () => {
      alive = false;
      window.removeEventListener("focus", refresh);
      supabase.removeChannel(channel);
    };
  }, [enabled, supabase, uid]);

  return enabled ? count : 0;
}

/**
 * Adjuntos de las peticiones, agrupados por petición. De un proyecto o (sin
 * projectId) de todos los que puede ver quien está conectado.
 */
export function useRequestFiles(projectId?: string) {
  const [byRequest, setByRequest] = useState<Record<string, SavedFile[]>>({});
  const supabase = useMemo(() => createClient(), []);
  const uid = useId();

  const fetchAll = useCallback(async () => {
    let q = supabase.from("request_files").select("*").order("created_at", { ascending: true });
    if (projectId) q = q.eq("project_id", projectId);
    const { data } = await q;
    const m: Record<string, SavedFile[]> = {};
    ((data || []) as RequestFile[]).forEach((f) => {
      (m[f.request_id] ||= []).push({ id: f.id, name: f.filename, type: f.content_type, size: f.size_bytes, path: f.storage_path });
    });
    setByRequest(m);
  }, [supabase, projectId]);

  useEffect(() => {
    let alive = true;
    const refresh = () => {
      if (alive) void fetchAll();
    };
    refresh();
    window.addEventListener("focus", refresh);
    const channel = supabase
      .channel(`request-files-${uid}`)
      .on("postgres_changes", { event: "*", schema: "public", table: "request_files" }, refresh)
      .subscribe();
    return () => {
      alive = false;
      window.removeEventListener("focus", refresh);
      supabase.removeChannel(channel);
    };
  }, [fetchAll, supabase, uid]);

  return { byRequest, refresh: fetchAll };
}
