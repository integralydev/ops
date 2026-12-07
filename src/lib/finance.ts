// Finanzas: cálculos del panel de la agencia (integraly/panel.html, bloque
// "CÁLCULO Y RENDER"), copiados tal cual para que los números cuadren.
// Funciones puras: no leen de la base de datos ni del DOM.
//
// Convenio de la casa: la economía de proyecto va sobre el PRECIO ACORDADO en
// €. La facturación total es la suma de lo acordado por proyecto, no de las
// facturas (las facturas guardan el USD real emitido).

export type FinProject = {
  id: string;
  name: string;
  status: "activo" | "cerrado";
  project_id: string | null;
  agreed_eur: number;
  collected_eur: number;
  impl_note: string;
  dev_usd: number | null;
  dev_eur: number | null;
  dev_who: string;
  dev_paid: boolean;
  dev_note: string;
  position: number;
};

/**
 * activa: se cobra. confirmada: firmada, pendiente del primer cobro (cuenta
 * como confirmada en la previsión, no en el MRR activo). por_activar: sin
 * fecha clara (cuenta como probable). cancelada: fuera.
 */
export type RecurrenceStatus = "activa" | "confirmada" | "por_activar" | "cancelada";

export type FinRecurrence = {
  id: string;
  fin_project_id: string;
  slot: 1 | 2;
  title: string;
  client_eur_month: number;
  dev_usd_month: number;
  dev_txt: string;
  infra_eur_month: number;
  /** Sincronizado con status (activa ⇔ true). */
  active: boolean;
  /** Calendario: AAAA-MM. Sin start_month = sin calendario (cuenta desde ya). */
  start_month?: string | null;
  end_month?: string | null;
  billing_day?: number | null;
  method?: "stripe" | "transferencia" | "otro" | null;
  status?: RecurrenceStatus;
  /** Stripe: los cobros se vinculan solos por Payment Link, customer o email. */
  stripe_payment_link?: string | null;
  stripe_customer_id?: string | null;
  stripe_email?: string | null;
  /** Días de pago: la entrada se espera en el día de cobro + estos días. */
  payment_terms_days?: number;
  /** Solo por_activar: probabilidad (0-100) para la capa probable. */
  probability?: number | null;
};

/** Proyecto del OPS (solo lo que Finanzas necesita). */
export type OpsProject = { id: string; name: string; status: string; client: string };

/** Importes de un proyecto del OPS en descubrimiento, propuesta o presupuesto. */
export type FinOpportunity = {
  id: string;
  project_id: string;
  amount_eur: number | null;
  monthly_eur: number | null;
  probability: number | null;
  expected_close: string | null; // AAAA-MM
  first_payment_pct: number;
  delivery_months: number;
  note: string;
  converted_fin_project_id: string | null;
  converted_at: string | null;
};

export type OutKind = "dev" | "comision" | "comercial" | "gasto_fijo" | "infra" | "otro";

export type FinScheduled = {
  id: string;
  direction: "entrada" | "salida";
  concept: string;
  counterparty: string;
  fin_project_id: string | null;
  amount_eur: number | null;
  amount_usd: number | null;
  frequency: "unica" | "mensual" | "trimestral" | "anual";
  date: string;
  end_date: string | null;
  certainty: "confirmado" | "probable";
  probability: number | null;
  note: string;
  closed: boolean;
  kind: OutKind;
  /** Cuotas (fechas) que no se pagaron o se movieron: fuera de la previsión. */
  skipped: string[];
};

export type FinPayment = {
  id: string;
  date: string;
  concept: string;
  counterparty: string;
  amount_eur: number | null;
  amount_usd: number | null;
  fin_project_id: string | null;
  kind: OutKind;
  scheduled_id: string | null;
  period: string | null;
};

export type FinInvoice = {
  id: string;
  number: string;
  client: string;
  concept: string;
  date: string; // YYYY-MM-DD
  eur: number;
  usd: number | null;
  usd_received: number | null;
  aprox: string | null;
  kind: "implementacion" | "mensualidad";
  status: "cobrada" | "pendiente" | "parcial" | "abono";
  date_txt: string | null;
  fin_project_id?: string | null;
  scheduled_id?: string | null;
  scheduled_period?: string | null;
  stripe_invoice_id?: string | null;
  /** Fecha de cobro (caja). Si está cobrada y no la tiene, vale `date`. */
  paid_date?: string | null;
};

export type FinStripePending = {
  id: string;
  stripe_invoice_id: string;
  customer_id: string;
  customer_name: string;
  number: string;
  concept: string;
  amount: number;
  currency: string;
  paid_date: string;
  payment_link: string;
  email: string;
};

/** Movimiento de Mercury (USD; negativo = salida). */
export type FinBankTx = {
  id: string;
  account_name: string;
  date: string;
  amount: number;
  kind: string;
  status: string;
  counterparty: string;
  description: string;
  note: string;
  link: string;
  review: "pendiente" | "conciliado" | "ignorado" | "stripe";
  fin_invoice_id: string | null;
  fin_payment_id: string | null;
};

export type FinBank = {
  balance_usd: number | null;
  synced_at: string | null;
  error: string | null;
};

export type FinReceivable = {
  id: string;
  project: string;
  concept: string;
  eur: number;
  invoiced: boolean;
  in_kpi: boolean;
  position: number;
};

// Supabase devuelve los numeric como texto: se pasan a número al leer
const num = (v: unknown) => (v === null || v === undefined || v === "" ? 0 : Number(v));
const numOrNull = (v: unknown) => (v === null || v === undefined || v === "" ? null : Number(v));

export function parseProject(r: Record<string, unknown>): FinProject {
  return {
    ...(r as unknown as FinProject),
    agreed_eur: num(r.agreed_eur),
    collected_eur: num(r.collected_eur),
    dev_usd: numOrNull(r.dev_usd),
    dev_eur: numOrNull(r.dev_eur),
  };
}
export function parseRecurrence(r: Record<string, unknown>): FinRecurrence {
  const rec = r as unknown as FinRecurrence;
  return {
    ...rec,
    client_eur_month: num(r.client_eur_month),
    dev_usd_month: num(r.dev_usd_month),
    infra_eur_month: num(r.infra_eur_month),
    status: rec.status || (rec.active ? "activa" : "por_activar"),
    payment_terms_days: num(r.payment_terms_days),
    probability: numOrNull(r.probability),
  };
}
export function parseOpportunity(r: Record<string, unknown>): FinOpportunity {
  return {
    ...(r as unknown as FinOpportunity),
    amount_eur: numOrNull(r.amount_eur),
    monthly_eur: numOrNull(r.monthly_eur),
    probability: numOrNull(r.probability),
    first_payment_pct: r.first_payment_pct == null ? 50 : num(r.first_payment_pct),
    delivery_months: r.delivery_months == null ? 2 : num(r.delivery_months),
  };
}
export function parseScheduled(r: Record<string, unknown>): FinScheduled {
  return {
    ...(r as unknown as FinScheduled),
    amount_eur: numOrNull(r.amount_eur),
    amount_usd: numOrNull(r.amount_usd),
    probability: numOrNull(r.probability),
    kind: (r.kind as OutKind) || "otro",
    skipped: (r.skipped as string[]) || [],
  };
}
export function parseStripePending(r: Record<string, unknown>): FinStripePending {
  return { ...(r as unknown as FinStripePending), amount: num(r.amount) };
}
export function parseBankTx(r: Record<string, unknown>): FinBankTx {
  return { ...(r as unknown as FinBankTx), amount: num(r.amount) };
}

const words = (s: string) =>
  s
    .toLowerCase()
    .normalize("NFD")
    .replace(/[̀-ͯ]/g, "")
    .split(/[^a-z0-9]+/)
    .filter((w) => w.length > 2 && !["sl", "slu", "s.l", "llc", "inc", "the", "sociedad", "limitada"].includes(w));

/**
 * Facturas pendientes que pueden ser este ingreso, de más a menos probable.
 * Importe: si la factura va en USD, lo recibido puede ser algo menos (comisión
 * del banco intermediario); si va en €, se compara al cambio. Nombre: alguna
 * palabra del cliente en el ordenante.
 */
export function bankCandidates(tx: FinBankTx, invoices: FinInvoice[], fx: number) {
  const cp = new Set(words(`${tx.counterparty} ${tx.description} ${tx.note}`));
  return invoices
    .filter((i) => i.status === "pendiente" || i.status === "parcial")
    .map((i) => {
      const target = i.usd ?? (fx ? i.eur / fx : i.eur);
      const diff = target ? (target - tx.amount) / target : 1;
      // USD: puede llegar algo menos (comisión del wire: hasta 30$ o un 4%), nunca más de 1$ por encima; €: ±6% por el cambio
      const short = target - tx.amount;
      const amountOk = i.usd != null ? short >= -1 && short <= Math.max(30, target * 0.04) : Math.abs(diff) <= 0.06;
      const nameOk = words(i.client).some((w) => cp.has(w));
      const score = (amountOk ? 2 : 0) + (nameOk ? 1 : 0) - Math.min(Math.abs(diff), 1);
      return { invoice: i, score, amountOk, nameOk };
    })
    .sort((a, b) => b.score - a.score);
}

/**
 * Cuotas de salidas programadas (Vercel, Google Cloud, Albert, la LLC…) que
 * puede ser este cargo: del mes anterior al siguiente, aún sin pago hecho.
 * Importe con margen (cargos con tarjeta en otra moneda, importes aproximados).
 */
export function bankScheduledCandidates(tx: FinBankTx, scheduled: FinScheduled[], payments: FinPayment[], fx: number) {
  const done = new Set(payments.filter((p) => p.scheduled_id && p.period).map((p) => `${p.scheduled_id}|${p.period}`));
  const cp = new Set(words(`${tx.counterparty} ${tx.description} ${tx.note}`));
  const month = tx.date.slice(0, 7);
  const paid = Math.abs(tx.amount);
  const out: { scheduled: FinScheduled; period: string; amountOk: boolean; nameOk: boolean; score: number }[] = [];
  for (const sc of scheduled) {
    if (sc.direction !== "salida") continue;
    for (const period of occurrences(sc, addMonths(month, -1), addMonths(month, 1))) {
      if (done.has(`${sc.id}|${period}`)) continue;
      const target = sc.amount_usd ?? (fx ? (sc.amount_eur || 0) / fx : 0);
      const diff = target ? Math.abs(target - paid) / target : 1;
      const amountOk = sc.amount_usd != null ? diff <= 0.05 || Math.abs(target - paid) <= 3 : diff <= 0.15;
      const nameOk = words(`${sc.counterparty} ${sc.concept}`).some((w) => cp.has(w));
      const days = Math.abs(new Date(period).getTime() - new Date(tx.date).getTime()) / 864e5;
      const score = (amountOk ? 2 : 0) + (nameOk ? 1.5 : 0) - Math.min(diff, 1) - days / 60;
      out.push({ scheduled: sc, period, amountOk, nameOk, score });
    }
  }
  return out.filter((x) => x.amountOk || x.nameOk).sort((a, b) => b.score - a.score);
}

/**
 * Movimientos del banco que encajan sin duda (nombre e importe, y ningún otro
 * candidato igual de bueno): se cuadran solos, sin preguntar.
 */
export function bankAutoMatches(
  txs: FinBankTx[],
  invoices: FinInvoice[],
  scheduled: FinScheduled[],
  payments: FinPayment[],
  fx: number,
) {
  const sure = <T extends { amountOk: boolean; nameOk: boolean }>(c: T[], key: (x: T) => string) => {
    const good = c.filter((x) => x.amountOk && x.nameOk);
    return good.length > 0 && new Set(good.map(key)).size === 1 ? good[0] : null;
  };
  const usedInv = new Set<string>();
  const usedSched = new Set<string>();
  const out: (
    | { tx: FinBankTx; invoice: FinInvoice }
    | { tx: FinBankTx; scheduled: FinScheduled; period: string }
  )[] = [];
  for (const tx of txs) {
    if (tx.amount > 0) {
      const c = sure(bankCandidates(tx, invoices, fx), (x) => x.invoice.id);
      if (c && !usedInv.has(c.invoice.id)) {
        usedInv.add(c.invoice.id);
        out.push({ tx, invoice: c.invoice });
      }
    } else {
      // Mismo programado en meses distintos cuenta como uno: se salda la cuota más cercana
      const c = sure(bankScheduledCandidates(tx, scheduled, payments, fx), (x) => x.scheduled.id);
      const key = c && `${c.scheduled.id}|${c.period}`;
      if (c && key && !usedSched.has(key)) {
        usedSched.add(key);
        out.push({ tx, scheduled: c.scheduled, period: c.period });
      }
    }
  }
  return out;
}

export function parsePayment(r: Record<string, unknown>): FinPayment {
  return { ...(r as unknown as FinPayment), amount_eur: numOrNull(r.amount_eur), amount_usd: numOrNull(r.amount_usd) };
}
export function parseInvoice(r: Record<string, unknown>): FinInvoice {
  return {
    ...(r as unknown as FinInvoice),
    eur: num(r.eur),
    usd: numOrNull(r.usd),
    usd_received: numOrNull(r.usd_received),
  };
}
export function parseReceivable(r: Record<string, unknown>): FinReceivable {
  return { ...(r as unknown as FinReceivable), eur: num(r.eur) };
}

// ---------------------------------------------------------------------------
// Formato (igual que el panel)
// ---------------------------------------------------------------------------
export const eur0 = (n: number) => Math.round(n).toLocaleString("de-DE") + "€";
export const usd0 = (n: number) => "$" + n.toLocaleString("de-DE");
export const usd2 = (n: number) =>
  "$" + n.toLocaleString("de-DE", { minimumFractionDigits: 2, maximumFractionDigits: 2 });
export const pctS = (n: number) => Math.round(n) + "%";
/** Color del margen: teal si ≥ 50 %, amarillo si no. */
export const marginTone = (pct: number) => (pct >= 50 ? "teal" : "yellow");

const MESES = ["ene", "feb", "mar", "abr", "may", "jun", "jul", "ago", "sep", "oct", "nov", "dic"];
const cap = (s: string) => s.charAt(0).toUpperCase() + s.slice(1);
export const fFecha = (f: string) => {
  const p = f.split("-");
  return `${+p[2]} ${MESES[+p[1] - 1]} ${p[0]}`;
};
export const monthLabel = (m: string) => `${cap(MESES[+m.slice(5, 7) - 1])} ${m.slice(0, 4)}`;

// ---------------------------------------------------------------------------
// Cálculo
// ---------------------------------------------------------------------------
/** Coste dev en €: el importe en € si lo hay; si no, USD × tipo de cambio. */
export const devE = (p: FinProject, fx: number) => (p.dev_eur != null ? p.dev_eur : (p.dev_usd || 0) * fx);
export const pendDe = (p: FinProject) => p.agreed_eur - p.collected_eur;

export function recurrencesOf(p: FinProject, recs: FinRecurrence[]) {
  return recs.filter((r) => r.fin_project_id === p.id).sort((a, b) => a.slot - b.slot);
}

/** Mes actual (local) como AAAA-MM. */
export function monthOf(d = new Date()) {
  return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, "0")}`;
}
/** ¿El mes cae dentro del calendario del tramo? (sin calendario = siempre). */
export function inCalendar(r: FinRecurrence, month: string) {
  if (!r.start_month) return true;
  return month >= r.start_month && (!r.end_month || month <= r.end_month);
}

/**
 * Tramo en curso de un proyecto (el que cuenta para el MRR): el que tiene
 * calendario y cubre el mes actual; si ninguno lo tiene, el tramo 1 (como en
 * la fase 1 y en el panel).
 */
export function currentRecurrence(p: FinProject, recs: FinRecurrence[], month = monthOf()) {
  const rs = recurrencesOf(p, recs).filter((r) => r.status !== "cancelada");
  const byCalendar = rs.find((r) => r.start_month && inCalendar(r, month));
  if (byCalendar) return byCalendar;
  return rs.find((r) => r.slot === 1 && !r.start_month) || rs.find((r) => r.slot === 1 && inCalendar(r, month)) || null;
}

/**
 * Tramo que cuenta para el MRR potencial: el que está en curso y, si no hay
 * ninguno, el primer tramo del slot 1 (el de `start_month` más temprano).
 * Así una mensualidad firmada que empieza más adelante ya cuenta, con el
 * importe con el que arranca.
 */
export function potentialRecurrence(p: FinProject, recs: FinRecurrence[], month = monthOf()) {
  const cur = currentRecurrence(p, recs, month);
  if (cur) return cur;
  return (
    recurrencesOf(p, recs)
      .filter((r) => r.slot === 1 && r.status !== "cancelada")
      .sort((a, b) => (a.start_month || "").localeCompare(b.start_month || ""))[0] || null
  );
}

export function computeKpis(projects: FinProject[], recs: FinRecurrence[], month = monthOf()) {
  const rec1 = (p: FinProject, rs: FinRecurrence[]) => currentRecurrence(p, rs, month);
  const recPot = (p: FinProject, rs: FinRecurrence[]) => potentialRecurrence(p, rs, month);
  const activos = projects.filter((p) => p.status === "activo");
  const facturado = projects.reduce((s, p) => s + p.agreed_eur, 0);
  const cobrado = projects.reduce((s, p) => s + p.collected_eur, 0);
  const pendiente = facturado - cobrado;
  const mrrTotal = activos.reduce((s, p) => s + (recPot(p, recs)?.client_eur_month || 0), 0);
  const mrrActivo = activos.reduce((s, p) => {
    const r = rec1(p, recs);
    return s + (r && r.active ? r.client_eur_month : 0);
  }, 0);
  const pendLista = projects
    .filter((p) => pendDe(p) > 0)
    .sort((a, b) => pendDe(b) - pendDe(a))
    .map((p) => ({ name: p.name, eur: pendDe(p) }));
  const mrrPend = activos
    .map((p) => ({ p, r: recPot(p, recs) }))
    .filter(({ r }) => r && !r.active)
    .map(({ p, r }) => ({ name: p.name, eur: r!.client_eur_month }));
  const mrrAct = activos.filter((p) => rec1(p, recs)?.active).map((p) => p.name);
  return {
    count: projects.length,
    facturado,
    cobrado,
    pendiente,
    cobradoPct: facturado ? (cobrado / facturado) * 100 : 0,
    mrrTotal,
    mrrActivo,
    pendLista,
    mrrPend,
    mrrAct,
  };
}

/** Margen mensual de un tramo de recurrencia. */
export function recurrenceMargin(r: FinRecurrence, fx: number) {
  const coste = r.dev_usd_month * fx + (r.infra_eur_month || 0);
  const margen = r.client_eur_month - coste;
  const pct = r.client_eur_month ? (margen / r.client_eur_month) * 100 : 0;
  const detalle = [
    r.dev_txt ? r.dev_txt : r.dev_usd_month ? `dev ${usd0(r.dev_usd_month)}` : null,
    r.infra_eur_month ? `infra ${r.infra_eur_month}€` : null,
  ]
    .filter(Boolean)
    .join(" + ");
  return { coste, margen, pct, detalle };
}

/** Margen de implementación de un proyecto (acordado − coste dev). */
export function projectMargin(p: FinProject, fx: number) {
  const de = devE(p, fx);
  const margen = p.agreed_eur - de;
  const pct = p.agreed_eur ? (margen / p.agreed_eur) * 100 : 0;
  const bar = p.agreed_eur ? (p.collected_eur / p.agreed_eur) * 100 : 0;
  const devTxt = [
    p.dev_usd ? `${usd0(p.dev_usd)} (≈${eur0(de)})` : eur0(de),
    p.dev_who,
    p.dev_paid ? "pagado ✓" : null,
    p.dev_note,
  ]
    .filter(Boolean)
    .join(" · ");
  return { de, margen, pct, bar, pend: pendDe(p), devTxt };
}

/** Importe en € de un pago o programado (USD × tipo de cambio). */
/** Fecha de caja de una factura cobrada: la de cobro o, si no hay, la de factura. */
export const cashDate = (f: FinInvoice) => f.paid_date || f.date;

export const amountEur = (x: { amount_eur: number | null; amount_usd: number | null }, fx: number) =>
  x.amount_eur != null ? x.amount_eur : (x.amount_usd || 0) * fx;

/**
 * Resumen por mes, calculado desde las facturas (y, desde la fase 2, los
 * pagos hechos: Gastos dev = pagos de tipo dev; Beneficio neto = cobrado −
 * comisiones bancarias − todos los pagos hechos del mes). "Facturado" va por
 * la fecha de factura; lo cobrado y las comisiones, por la de cobro (caja).
 */
export function computePeriods(invoices: FinInvoice[], fx: number, payments?: FinPayment[]) {
  const meses = [
    ...new Set([
      ...invoices.map((f) => f.date.slice(0, 7)),
      ...invoices.filter((f) => f.status === "cobrada").map((f) => cashDate(f).slice(0, 7)),
      ...(payments || []).map((p) => p.date.slice(0, 7)),
    ]),
  ].sort();
  const paid = (m: string, filtro: (p: FinPayment) => boolean = () => true) =>
    (payments || []).filter((p) => p.date.slice(0, 7) === m && filtro(p)).reduce((s, p) => s + amountEur(p, fx), 0);
  const suma = (m: string, filtro: (f: FinInvoice) => boolean) =>
    invoices.filter((f) => f.date.slice(0, 7) === m && filtro(f)).reduce((s, f) => s + f.eur, 0);
  // Lo cobrado, por mes de cobro
  const cobradoEn = (m: string, filtro: (f: FinInvoice) => boolean) =>
    invoices.filter((f) => f.status === "cobrada" && cashDate(f).slice(0, 7) === m && filtro(f)).reduce((s, f) => s + f.eur, 0);
  // Cobrado = Implementación + Mensualidades (lo que no es mensualidad cuenta como implementación)
  const cobradaMens = (f: FinInvoice) => f.status === "cobrada" && f.kind === "mensualidad";
  const cobradaImpl = (f: FinInvoice) => f.status === "cobrada" && f.kind !== "mensualidad";
  // Comisiones bancarias = USD emitido − USD recibido (sobre todo wires), en €
  const comisiones = (m: string) =>
    invoices
      .filter((f) => f.status === "cobrada" && cashDate(f).slice(0, 7) === m && f.usd_received != null)
      .reduce((s, f) => s + Math.max(0, (f.usd || 0) - (f.usd_received || 0)) * fx, 0);
  return meses.map((m) => {
    const cobrado = cobradoEn(m, () => true);
    const com = comisiones(m);
    return {
      month: m,
      label: monthLabel(m),
      facturado: suma(m, () => true),
      cobrado,
      cobradoImpl: cobradoEn(m, cobradaImpl),
      cobradoMens: cobradoEn(m, cobradaMens),
      comisiones: com,
      // Sin pagos cargados quedan vacías, como en el panel
      gastosDev: payments ? paid(m, (p) => p.kind === "dev") : (null as number | null),
      salidas: payments ? paid(m) : (null as number | null),
      beneficioNeto: payments ? cobrado - com - paid(m) : (null as number | null),
    };
  });
}

/** Chequeo de integridad: los cobros pendientes (en KPI) deben sumar lo pendiente por proyecto. */
export function integrityCheck(projects: FinProject[], receivables: FinReceivable[]) {
  const pendiente = projects.reduce((s, p) => s + p.agreed_eur - p.collected_eur, 0);
  const cobrosKpi = receivables.filter((c) => c.in_kpi).reduce((s, c) => s + c.eur, 0);
  const diff = Math.abs(cobrosKpi - pendiente);
  return { ok: diff <= 1, cobrosKpi, pendiente, diff };
}

/** Facturas de la más reciente a la más antigua. */
export const sortInvoices = (invoices: FinInvoice[]) => [...invoices].sort((a, b) => b.date.localeCompare(a.date));

/** Importe tal como lo muestra el panel. */
export function invoiceAmount(f: FinInvoice) {
  if (f.status === "abono") return { main: "—", sub: "" };
  if (f.usd) return { main: usd2(f.usd), sub: `(${eur0(f.eur)})` };
  if (f.aprox) return { main: `~${eur0(f.eur)}`, sub: `(${f.aprox})` };
  return { main: eur0(f.eur), sub: "" };
}

// ---------------------------------------------------------------------------
// Previsión (fase 2): lo que va a entrar y salir
// ---------------------------------------------------------------------------
// Reglas:
// · Entradas confirmadas de un mes: mensualidades activas dentro de su
//   calendario (salvo que ese mes ya tengan factura de mensualidad: entonces
//   cuenta la factura), facturas pendientes de ese mes y programados de
//   entrada confirmados. Lo pendiente de meses pasados cuenta en el mes actual
//   como "vencido".
// · Salidas: SOLO programados de salida (el coste de dev/infra de los tramos
//   es una media para la rentabilidad y no entra nunca en la previsión).
// · Probable: aparte, nunca mezclado con lo confirmado; ponderado por su
//   probabilidad en el gráfico.
// · Meses pasados: entra = facturas cobradas; sale = pagos hechos.

export type Movement = {
  key: string;
  date: string; // YYYY-MM-DD (fecha prevista)
  direction: "entrada" | "salida";
  concept: string;
  counterparty: string;
  eur: number; // importe completo en €
  usd?: number | null;
  probable: boolean;
  probability: number; // 0-100 (100 si es confirmado)
  overdue: boolean; // de un mes pasado y aún sin cobrar / pagar
  source: "mensualidad" | "factura" | "programado" | "oportunidad";
  /** Oportunidades: proyecto del OPS. */
  opsProjectId?: string;
  scheduledId?: string;
  period?: string; // fecha de la cuota del programado
  invoiceId?: string;
  recurrenceId?: string;
  finProjectId?: string | null;
  kind?: OutKind; // programados
  /** Mensualidades: fecha de cobro (la prevista lleva sumados los días de pago). */
  billedOn?: string;
  frequency?: FinScheduled["frequency"];
};

const pad = (n: number) => String(n).padStart(2, "0");
export const addMonths = (month: string, k: number) => {
  const [y, m] = month.split("-").map(Number);
  const d = new Date(y, m - 1 + k, 1);
  return `${d.getFullYear()}-${pad(d.getMonth() + 1)}`;
};
const lastDay = (month: string) => {
  const [y, m] = month.split("-").map(Number);
  return new Date(y, m, 0).getDate();
};
/** Fecha del día `day` de un mes, sin pasarse del último día. */
const dayIn = (month: string, day: number) => `${month}-${pad(Math.min(day, lastDay(month)))}`;
/** Fecha ISO + n días. */
export const addDays = (iso: string, n: number) => {
  const d = new Date(`${iso}T12:00:00`);
  d.setDate(d.getDate() + n);
  return todayISO(d);
};
/**
 * Fecha de cobro + días de pago. Cada 30 días cuentan como un mes natural
 * (a 30 días, lo facturado el 1 de octubre se espera el 1 de noviembre).
 */
export const addTerms = (iso: string, days: number) => {
  const months = Math.floor(days / 30);
  if (!months) return addDays(iso, days);
  const [y, m, d] = iso.split("-").map(Number);
  const month = addMonths(`${y}-${pad(m)}`, months);
  return addDays(dayIn(month, d), days % 30);
};
export const todayISO = (d = new Date()) => `${d.getFullYear()}-${pad(d.getMonth() + 1)}-${pad(d.getDate())}`;

/** Cuotas de un programado entre dos meses (incluidos). */
export function occurrences(s: FinScheduled, fromMonth: string, toMonth: string) {
  if (s.closed) return [];
  const startMonth = s.date.slice(0, 7);
  const day = Number(s.date.slice(8, 10));
  if (s.frequency === "unica") return startMonth >= fromMonth && startMonth <= toMonth ? [s.date] : [];
  const step = s.frequency === "anual" ? 12 : s.frequency === "trimestral" ? 3 : 1;
  const out: string[] = [];
  for (let k = 0, m = startMonth; m <= toMonth && k < 600; k++, m = addMonths(startMonth, k * step)) {
    const date = dayIn(m, day);
    if (s.end_date && date > s.end_date) break;
    if (m >= fromMonth && !s.skipped?.includes(date)) out.push(date);
  }
  return out;
}

type ForecastInput = {
  fx: number;
  projects: FinProject[];
  recs: FinRecurrence[];
  invoices: FinInvoice[];
  scheduled: FinScheduled[];
  payments: FinPayment[];
  opportunities?: FinOpportunity[];
  opsProjects?: OpsProject[];
};

// --- Oportunidades -------------------------------------------------------------
// Los proyectos del OPS en estos estados son oportunidades; los importes viven
// en fin_opportunities (solo propietarios), nunca en projects.
export const OPEN_STATUSES = ["descubrimiento", "propuesta", "presupuesto"];
const WON_STATUSES = ["desarrollo", "testing", "mantenimiento"];
export const DEFAULT_PROBABILITY: Record<string, number> = { descubrimiento: 20, propuesta: 40, presupuesto: 50 };

export type OpportunityView = {
  project: OpsProject;
  opp: FinOpportunity | null;
  state: "abierta" | "ganada" | "convertida" | "perdida";
  probability: number;
  closeMonth: string; // AAAA-MM (si la prevista ya pasó, el mes actual)
  closePast: boolean;
  /** Lo que entra el mes del cierre (primer pago). */
  firstPayment: number;
};

/** Una vista por proyecto del OPS que es (o fue) oportunidad. */
export function opportunityViews(opsProjects: OpsProject[], opportunities: FinOpportunity[], today = todayISO()): OpportunityView[] {
  const cur = today.slice(0, 7);
  const byProject = new Map(opportunities.map((o) => [o.project_id, o]));
  const out: OpportunityView[] = [];
  for (const project of opsProjects) {
    const opp = byProject.get(project.id) || null;
    const open = OPEN_STATUSES.includes(project.status);
    if (!open && !opp) continue; // nunca fue oportunidad
    // Pasada a confirmado: ya cuenta en su proyecto de Finanzas, aunque en el OPS
    // siga en presupuesto (aceptada, a la espera del primer pago)
    const state: OpportunityView["state"] = opp?.converted_fin_project_id
      ? "convertida"
      : open
        ? "abierta"
        : WON_STATUSES.includes(project.status)
          ? "ganada"
          : "perdida";
    const target = opp?.expected_close || addMonths(cur, 1);
    out.push({
      project,
      opp,
      state,
      probability: opp?.probability ?? DEFAULT_PROBABILITY[project.status] ?? 30,
      closeMonth: target < cur ? cur : target,
      closePast: target < cur,
      firstPayment: ((opp?.amount_eur || 0) * (opp?.first_payment_pct ?? 50)) / 100,
    });
  }
  return out;
}

/**
 * Movimientos previstos desde el mes actual hasta `toMonth`, más lo vencido
 * (meses anteriores sin cobrar/pagar, con fecha original y overdue = true).
 */
export function forecastMovements(input: ForecastInput, toMonth: string, today = todayISO()) {
  const { fx, projects, recs, invoices, scheduled, payments } = input;
  const cur = today.slice(0, 7);
  const out: Movement[] = [];
  const projName = (id?: string | null) => projects.find((p) => p.id === id)?.name || "";

  // Cuotas de programados ya saldadas (pago hecho o factura emitida)
  const done = new Set<string>();
  payments.forEach((p) => p.scheduled_id && p.period && done.add(`${p.scheduled_id}|${p.period}`));
  invoices.forEach((f) => f.scheduled_id && f.scheduled_period && done.add(`${f.scheduled_id}|${f.scheduled_period}`));

  // Días de pago del proyecto (los del tramo con más días)
  const terms = (projectId?: string | null) =>
    Math.max(0, ...recs.filter((r) => r.fin_project_id === projectId).map((r) => r.payment_terms_days || 0));

  // 1) Facturas pendientes (o parciales): se esperan en su fecha + los días de
  //    pago de la mensualidad de su proyecto (si la tiene); si ya pasó, vencidas
  for (const f of invoices) {
    if (f.status !== "pendiente" && f.status !== "parcial") continue;
    const expected = addTerms(f.date, terms(f.fin_project_id));
    if (expected.slice(0, 7) > toMonth) continue;
    out.push({
      key: `inv-${f.id}`,
      date: expected,
      direction: "entrada",
      concept: f.concept || `Factura ${f.number}`,
      counterparty: f.client,
      eur: f.eur,
      usd: f.usd,
      probable: false,
      probability: 100,
      overdue: expected.slice(0, 7) < cur,
      source: "factura",
      invoiceId: f.id,
      finProjectId: f.fin_project_id ?? null,
    });
  }

  // 2) Mensualidades activas dentro de su calendario, salvo que ese mes ya
  //    tengan factura de mensualidad del mismo proyecto
  const billedMonths = new Set(
    invoices.filter((f) => f.kind === "mensualidad" && f.fin_project_id).map((f) => `${f.fin_project_id}|${f.date.slice(0, 7)}`),
  );
  for (const r of recs) {
    if (r.status === "confirmada" || r.status === "por_activar") {
      // Firmada sin primer cobro (confirmado) o sin fecha clara (probable): desde
      // el mes actual (por_activar, desde el siguiente) o su inicio, si es después
      const probable = r.status === "por_activar";
      const from = [r.start_month || "", probable ? addMonths(cur, 1) : cur].sort().pop()!;
      for (let m = from; m <= toMonth; m = addMonths(m, 1)) {
        if (!inCalendar(r, m)) continue;
        if (billedMonths.has(`${r.fin_project_id}|${m}`)) continue;
        let date = addTerms(dayIn(m, r.billing_day || 1), r.payment_terms_days || 0);
        if (date < today) date = today; // pendiente: se espera en cuanto se active
        if (date.slice(0, 7) > toMonth) continue;
        out.push({
          key: `rec-${r.id}-${m}`,
          billedOn: dayIn(m, r.billing_day || 1),
          date,
          direction: "entrada",
          concept: probable ? `Mensualidad por activar${r.title ? ` · ${r.title}` : ""}` : `Mensualidad · pendiente del primer cobro`,
          counterparty: projName(r.fin_project_id),
          eur: r.client_eur_month,
          probable,
          probability: probable ? (r.probability ?? 50) : 100,
          overdue: false,
          source: "mensualidad",
          recurrenceId: r.id,
          finProjectId: r.fin_project_id,
        });
      }
      continue;
    }
    if (r.status !== "activa") continue;
    const days = r.payment_terms_days || 0;
    // Con días de pago, lo cobrado en meses anteriores puede llegar este mes
    for (let m = addMonths(cur, -Math.ceil(days / 28)); m <= toMonth; m = addMonths(m, 1)) {
      if (!inCalendar(r, m)) continue;
      if (billedMonths.has(`${r.fin_project_id}|${m}`)) continue;
      const billedOn = dayIn(m, r.billing_day || 1);
      const date = addTerms(billedOn, days);
      if (date.slice(0, 7) < cur || date.slice(0, 7) > toMonth) continue;
      out.push({
        key: `rec-${r.id}-${m}`,
        billedOn,
        date,
        direction: "entrada",
        concept: `Mensualidad${r.title ? ` · ${r.title}` : ""}`,
        counterparty: projName(r.fin_project_id),
        eur: r.client_eur_month,
        probable: false,
        probability: 100,
        overdue: false,
        source: "mensualidad",
        recurrenceId: r.id,
        finProjectId: r.fin_project_id,
      });
    }
  }

  // 3) Programados (entradas y salidas, confirmados y probables)
  for (const s of scheduled) {
    // Lo vencido viene de cualquier fecha anterior; lo futuro, hasta toMonth
    for (const date of occurrences(s, s.date.slice(0, 7), toMonth)) {
      if (done.has(`${s.id}|${date}`)) continue;
      const probable = s.certainty === "probable";
      const overdue = date.slice(0, 7) < cur;
      if (overdue && probable) continue; // un probable que no llegó no es "vencido"
      out.push({
        key: `sch-${s.id}-${date}`,
        date,
        direction: s.direction,
        concept: s.concept,
        counterparty: s.counterparty || projName(s.fin_project_id),
        eur: amountEur(s, fx),
        usd: s.amount_usd,
        probable,
        probability: probable ? (s.probability ?? 50) : 100,
        overdue,
        source: "programado",
        scheduledId: s.id,
        period: date,
        finProjectId: s.fin_project_id,
        kind: s.kind,
        frequency: s.frequency,
      });
    }
  }

  // 4) Oportunidades abiertas con importe (siempre probables)
  for (const v of opportunityViews(input.opsProjects || [], input.opportunities || [], today)) {
    if (v.state !== "abierta" || !v.opp?.amount_eur) continue;
    const o = v.opp;
    const label = v.project.client ? `${v.project.client} · ${v.project.name}` : v.project.name;
    const delivery = addMonths(v.closeMonth, o.delivery_months);
    const base = { direction: "entrada" as const, counterparty: label, probable: true, probability: v.probability, overdue: false, source: "oportunidad" as const, opsProjectId: v.project.id };
    const first = (o.amount_eur! * o.first_payment_pct) / 100;
    const rest = o.amount_eur! - first;
    const at = (m: string) => { const d = dayIn(m, 15); return d < today ? today : d; };
    if (first > 0 && v.closeMonth <= toMonth)
      out.push({ ...base, key: `opp-${o.id}-1`, date: at(v.closeMonth), concept: `Primer pago (${o.first_payment_pct}%)`, eur: first });
    if (rest > 0 && delivery <= toMonth)
      out.push({ ...base, key: `opp-${o.id}-2`, date: at(delivery), concept: "Pago a la entrega", eur: rest });
    if (o.monthly_eur)
      for (let m = addMonths(delivery, 1); m <= toMonth; m = addMonths(m, 1))
        out.push({ ...base, key: `opp-${o.id}-m-${m}`, date: dayIn(m, 1), concept: "Mensualidad", eur: o.monthly_eur });
  }

  return out.sort((a, b) => a.date.localeCompare(b.date) || (a.direction === "entrada" ? -1 : 1));
}

export type MonthFlow = {
  month: string;
  label: string;
  isPast: boolean;
  isCurrent: boolean;
  inConfirmed: number; // entradas confirmadas (o reales, en el pasado)
  outConfirmed: number; // salidas comprometidas (o reales)
  inProbable: number; // ponderado
  outProbable: number; // ponderado
  net: number; // solo confirmado
  netWithProbable: number;
  // solo mes actual: ya llegado / ya pagado
  inArrived: number;
  outPaid: number;
};

/** Meses del gráfico: `back` meses reales, el actual y `ahead - 1` siguientes. */
export function monthlyFlows(input: ForecastInput, back = 4, ahead = 6, today = todayISO()) {
  const { fx, invoices, payments } = input;
  const cur = today.slice(0, 7);
  const last = addMonths(cur, ahead - 1);
  const moves = forecastMovements(input, last, today);
  // Caja: lo cobrado cuenta en el mes en que llegó
  const cobradas = (m: string) =>
    invoices.filter((f) => f.status === "cobrada" && cashDate(f).slice(0, 7) === m).reduce((s, f) => s + f.eur, 0);
  const pagados = (m: string) => payments.filter((p) => p.date.slice(0, 7) === m).reduce((s, p) => s + amountEur(p, fx), 0);

  const rows: MonthFlow[] = [];
  for (let k = -back; k < ahead; k++) {
    const m = addMonths(cur, k);
    const isPast = m < cur;
    const isCurrent = m === cur;
    // En el mes actual entra también lo vencido
    const inMonth = moves.filter((x) => (isCurrent ? x.date.slice(0, 7) <= m : x.date.slice(0, 7) === m));
    const conf = (dir: Movement["direction"]) => inMonth.filter((x) => x.direction === dir && !x.probable).reduce((s, x) => s + x.eur, 0);
    const prob = (dir: Movement["direction"]) =>
      inMonth.filter((x) => x.direction === dir && x.probable).reduce((s, x) => s + (x.eur * x.probability) / 100, 0);
    let inC: number, outC: number, inP = 0, outP = 0, arrived = 0, paid = 0;
    if (isPast) {
      inC = cobradas(m);
      outC = pagados(m);
    } else {
      arrived = isCurrent ? cobradas(m) : 0;
      paid = isCurrent ? pagados(m) : 0;
      inC = arrived + conf("entrada");
      outC = paid + conf("salida");
      inP = prob("entrada");
      outP = prob("salida");
    }
    rows.push({
      month: m,
      label: monthLabel(m),
      isPast,
      isCurrent,
      inConfirmed: inC,
      outConfirmed: outC,
      inProbable: inP,
      outProbable: outP,
      net: inC - outC,
      netWithProbable: inC - outC + inP - outP,
      inArrived: arrived,
      outPaid: paid,
    });
  }
  return rows;
}

/** Mensualidades "por activar": se avisan aparte, nunca en lo confirmado. */
export function pendingActivations(projects: FinProject[], recs: FinRecurrence[], status: RecurrenceStatus = "por_activar") {
  // Una por proyecto: el primer tramo con ese estado
  const seen = new Set<string>();
  return recs
    .filter((r) => r.status === status)
    .sort((a, b) => a.slot - b.slot)
    .filter((r) => (seen.has(r.fin_project_id) ? false : (seen.add(r.fin_project_id), true)))
    .map((r) => ({ recurrence: r, name: projects.find((p) => p.id === r.fin_project_id)?.name || "", eur: r.client_eur_month }));
}

// --- Próximos 60 días, por mes ----------------------------------------------
// Una tarjeta por mes natural. Entra: las mensualidades juntas (una etiqueta
// por cliente) y lo demás fila a fila. Sale: los pagos únicos fila a fila y el
// resto agrupado por tipo. Lo probable, aparte. En el mes actual entran también
// lo ya cobrado / pagado y lo vencido, así que su "queda" es el mismo que el
// de "Este mes" y el de la línea del tiempo.

export type OutGroup = "gasto_fijo" | "infra_dev" | "comercial" | "comision" | "otro";
export const OUT_GROUPS: { id: OutGroup; label: string }[] = [
  { id: "gasto_fijo", label: "Gastos fijos" },
  { id: "infra_dev", label: "Infra y devs" },
  { id: "comercial", label: "Comercial" },
  { id: "comision", label: "Comisiones" },
  { id: "otro", label: "Otros" },
];
const groupOf = (kind?: OutKind): OutGroup =>
  kind === "dev" || kind === "infra" ? "infra_dev" : kind === "gasto_fijo" || kind === "comercial" || kind === "comision" ? kind : "otro";

export type CardLine = {
  key: string;
  date: string;
  concept: string;
  counterparty: string;
  eur: number;
  usd?: number | null;
  done: boolean; // ya cobrado / pagado
  overdue: boolean;
  movement?: Movement;
  invoice?: FinInvoice;
  payment?: FinPayment;
};

export type MonthCard = {
  month: string;
  label: string;
  isCurrent: boolean;
  isPast?: boolean;
  mensualidades: CardLine[];
  mensTotal: number;
  otherIn: CardLine[];
  inTotal: number;
  singleOut: CardLine[];
  groups: { id: OutGroup; label: string; lines: CardLine[]; total: number }[];
  outTotal: number;
  probable: CardLine[];
  net: number;
  /** ¿Queda algo por cobrar o pagar (o algo probable)? */
  pending: boolean;
  /** Lo que no es habitual (la tarjeta enseña como mucho 3). */
  alerts: CardAlert[];
};

export type CardAlert = { key: string; tone: "danger" | "warn" | "info" | "probable"; text: string };

/** Pago único a partir del cual se avisa en la tarjeta del mes. */
export const BIG_ONE_OFF_EUR = 300;

const sumEur = (ls: CardLine[]) => ls.reduce((s, l) => s + l.eur, 0);
const byDate = (a: CardLine, b: CardLine) => a.date.localeCompare(b.date);

/** Tarjetas desde el mes actual hasta el mes que contiene hoy + `days`. */
export function monthCards(input: ForecastInput, days = 60, today = todayISO(), range?: { from: string; to: string }) {
  const { fx, invoices, payments, scheduled } = input;
  const cur = today.slice(0, 7);
  const end = new Date(`${today}T12:00:00`);
  end.setDate(end.getDate() + days);
  const lastMonth = range ? range.to : todayISO(end).slice(0, 7);
  const firstMonth = range ? range.from : cur;
  const moves = forecastMovements(input, lastMonth, today);
  const sched = new Map(scheduled.map((s) => [s.id, s]));

  const fromMove = (m: Movement): CardLine => ({
    key: m.key,
    date: m.date,
    concept: m.concept,
    counterparty: m.counterparty,
    eur: m.eur,
    usd: m.usd,
    done: false,
    overdue: m.overdue,
    movement: m,
  });
  const fromInvoice = (f: FinInvoice): CardLine => ({
    key: `inv-${f.id}`,
    date: cashDate(f),
    concept: f.concept || `Factura ${f.number}`,
    counterparty: f.client,
    eur: f.eur,
    usd: f.usd,
    done: true,
    overdue: false,
    invoice: f,
  });
  const fromPayment = (p: FinPayment): CardLine => ({
    key: `pay-${p.id}`,
    date: p.date,
    concept: p.concept,
    counterparty: p.counterparty,
    eur: amountEur(p, fx),
    usd: p.amount_usd,
    done: true,
    overdue: false,
    payment: p,
  });

  const cards: MonthCard[] = [];
  for (let m = firstMonth; m <= lastMonth; m = addMonths(m, 1)) {
    const isCurrent = m === cur;
    // Meses pasados: solo lo que llegó y lo que se pagó (lo vencido cuenta en el mes actual)
    const ofMonth = m < cur ? [] : moves.filter((x) => (isCurrent ? x.date.slice(0, 7) <= m : x.date.slice(0, 7) === m));
    const isMens = (x: Movement) =>
      !x.overdue &&
      (x.source === "mensualidad" ||
        (x.source === "factura" && invoices.find((f) => f.id === x.invoiceId)?.kind === "mensualidad"));
    const cobradas = invoices.filter((f) => f.status === "cobrada" && cashDate(f).slice(0, 7) === m);
    const pagos = payments.filter((p) => p.date.slice(0, 7) === m);

    const mensualidades = [
      ...cobradas.filter((f) => f.kind === "mensualidad").map(fromInvoice),
      ...ofMonth.filter((x) => x.direction === "entrada" && !x.probable && isMens(x)).map(fromMove),
    ].sort(byDate);
    const otherIn = [
      ...cobradas.filter((f) => f.kind !== "mensualidad").map(fromInvoice),
      ...ofMonth.filter((x) => x.direction === "entrada" && !x.probable && !isMens(x)).map(fromMove),
    ].sort(byDate);

    // Salidas: únicas y anuales fila a fila; el resto, por tipo
    const oneOff = (f?: FinScheduled["frequency"]) => f === "unica" || f === "anual";
    const out: { line: CardLine; single: boolean; group: OutGroup }[] = [
      ...pagos.map((p) => {
        const s = p.scheduled_id ? sched.get(p.scheduled_id) : undefined;
        return { line: fromPayment(p), single: !s || oneOff(s.frequency), group: groupOf(p.kind) };
      }),
      ...ofMonth
        .filter((x) => x.direction === "salida" && !x.probable)
        .map((x) => ({ line: fromMove(x), single: oneOff(x.frequency), group: groupOf(x.kind) })),
    ];
    const singleOut = out.filter((o) => o.single).map((o) => o.line).sort(byDate);
    const groups = OUT_GROUPS.map((g) => {
      const lines = out.filter((o) => !o.single && o.group === g.id).map((o) => o.line).sort(byDate);
      return { ...g, lines, total: sumEur(lines) };
    }).filter((g) => g.lines.length);

    const probable = ofMonth.filter((x) => x.probable).map(fromMove).sort(byDate);
    const inTotal = sumEur(mensualidades) + sumEur(otherIn);
    const outTotal = sumEur(singleOut) + groups.reduce((s, g) => s + g.total, 0);
    const all = [...mensualidades, ...otherIn, ...singleOut, ...groups.flatMap((g) => g.lines)];

    // Avisos, por orden de importancia
    const alerts: CardAlert[] = [];
    all.filter((l) => l.overdue).forEach((l) =>
      alerts.push({ key: `v-${l.key}`, tone: "danger", text: `Vencido: ${l.concept}${l.counterparty ? ` · ${l.counterparty}` : ""} · ${eur0(l.eur)}` }),
    );
    singleOut
      .filter((l) => !l.done && l.eur >= BIG_ONE_OFF_EUR)
      .forEach((l) =>
        alerts.push({
          key: `u-${l.key}`,
          tone: "warn",
          text: `Pago ${l.movement?.frequency === "anual" ? "anual" : "único"}: ${l.concept} · ${eur0(l.eur)}`,
        }),
      );
    scheduled
      .filter((sc) => !sc.closed && sc.frequency !== "unica" && sc.end_date?.slice(0, 7) === m)
      .forEach((sc) => alerts.push({ key: `e-${sc.id}`, tone: "info", text: `Último mes: ${sc.concept}` }));
    if (m === addMonths(cur, 1)) {
      pendingActivations(input.projects, input.recs, "confirmada").forEach((a) =>
        alerts.push({ key: `c-${a.recurrence.id}`, tone: "info", text: `Pendiente del primer cobro: ${a.name} · ${eur0(a.eur)}/mes` }),
      );
    }
    // Probable: las oportunidades, una línea por proyecto ("si se cierra X")
    const oppSum = new Map<string, { name: string; eur: number; p: number }>();
    probable.forEach((l) => {
      const mv = l.movement;
      if (mv?.source === "oportunidad") {
        const k = mv.opsProjectId || l.counterparty;
        const prev = oppSum.get(k);
        oppSum.set(k, { name: l.counterparty, eur: (prev?.eur || 0) + l.eur, p: mv.probability });
      } else if (mv?.source === "mensualidad")
        alerts.push({ key: `p-${l.key}`, tone: "probable", text: `Si se activa ${l.counterparty}: +${eur0(l.eur)}/mes · ${mv.probability}%` });
      else
        alerts.push({ key: `p-${l.key}`, tone: "probable", text: `Probable: ${l.concept} · ${eur0(l.eur)} · ${mv?.probability}%` });
    });
    oppSum.forEach((v, k2) =>
      alerts.push({ key: `o-${k2}`, tone: "probable", text: `Si se cierra ${v.name}: +${eur0(v.eur)} · ${v.p}%` }),
    );
    cards.push({
      month: m,
      label: monthLabel(m),
      isCurrent,
      isPast: m < cur,
      mensualidades,
      mensTotal: sumEur(mensualidades),
      otherIn,
      inTotal,
      singleOut,
      groups,
      outTotal,
      probable,
      net: inTotal - outTotal,
      pending: all.some((l) => !l.done) || probable.length > 0,
      alerts,
    });
  }
  return cards;
}

// --- Lo que pide atención -----------------------------------------------------

export type StaleItem = {
  key: string;
  scheduled: FinScheduled;
  period: string; // fecha de la cuota
  eur: number;
  probable: boolean;
};

/**
 * Programados con fecha pasada sin pago hecho (ni factura, si es entrada):
 * los confirmados están "sin confirmar"; los probables, "fecha pasada:
 * actualizar o descartar". Las cuotas saltadas o cerradas no salen.
 */
export function staleScheduled(input: ForecastInput, today = todayISO(), bankGraceDays = 0) {
  const { fx, scheduled, payments, invoices } = input;
  // Con el banco conectado, una salida no se pregunta hasta pasados unos días: se espera su cargo
  const d = new Date(today);
  d.setDate(d.getDate() - bankGraceDays);
  const outCutoff = todayISO(d);
  const done = new Set<string>();
  payments.forEach((p) => p.scheduled_id && p.period && done.add(`${p.scheduled_id}|${p.period}`));
  invoices.forEach((f) => f.scheduled_id && f.scheduled_period && done.add(`${f.scheduled_id}|${f.scheduled_period}`));
  const out: StaleItem[] = [];
  for (const sc of scheduled) {
    for (const period of occurrences(sc, sc.date.slice(0, 7), today.slice(0, 7))) {
      if (period >= today || done.has(`${sc.id}|${period}`)) continue;
      if (sc.direction === "salida" && period > outCutoff) continue;
      out.push({ key: `${sc.id}|${period}`, scheduled: sc, period, eur: amountEur(sc, fx), probable: sc.certainty === "probable" });
    }
  }
  return out.sort((a, b) => a.period.localeCompare(b.period));
}
