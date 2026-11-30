"use client";

import { useCallback, useEffect, useId, useMemo, useState } from "react";
import { createClient } from "@/lib/supabase/client";
import type { ClientRequest } from "@/lib/database.types";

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
