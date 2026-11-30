// Peticiones del cliente: textos y utilidades compartidas entre el OPS y el portal.
import type { ClientRequest, RequestStatus, RequestVia } from "@/lib/database.types";

export const REQUEST_STATUSES: { value: RequestStatus; es: string; ca: string }[] = [
  { value: "pending", es: "Pendiente", ca: "Pendent" },
  { value: "in_progress", es: "En curso", ca: "En curs" },
  { value: "done", es: "Hecho", ca: "Fet" },
];

export const VIA_LABELS: Record<RequestVia, { es: string; ca: string }> = {
  portal: { es: "portal", ca: "portal" },
  correo: { es: "correo", ca: "correu" },
  whatsapp: { es: "WhatsApp", ca: "WhatsApp" },
  reunion: { es: "reunión", ca: "reunió" },
};

/** Nota que se propone al marcar «fuera de lo firmado», en el idioma del portal del cliente. */
export const OUT_OF_SCOPE_NOTE = {
  es: "Fuera de lo firmado. Lo valoramos aparte.",
  ca: "Fora del que es va signar. Ho valorem a part.",
};

export function isNewRequest(r: Pick<ClientRequest, "seen_at">) {
  return !r.seen_at;
}

export function requestStats(rows: ClientRequest[]) {
  return {
    nuevas: rows.filter((r) => !r.seen_at).length,
    abiertas: rows.filter((r) => r.status !== "done").length,
    fuera: rows.filter((r) => r.out_of_scope).length,
  };
}
