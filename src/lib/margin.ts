// Margem bruta do negócio (SPEC 2.10), pela regra do financeiro:
//   Receita = (Valor do negócio − VM) + Incentivo e DU de cada trecho aéreo
//             + Comissão [Carro/Hosped/Ing/Passeio/Seg/SalaVIP] + Comissão [Ônib/Transf/Trem] trechos 1 a 3
//   Custos  = aéreo, trechos 1 a 6: Tarifa + Taxa de Embarque + RC/FEE + milhas × custo do milheiro do programa
//             + TARIFA e TAXAS [Carro/Hosped/...] + TARIFA e TAXAS [Ônibus/Transfer/Trem] trechos 1 a 3
//             + Serviços adicionais (custo) + Taxa do Fornecedor + Fee/RC [Outros custos de Gestão de Reserva]
//   Margem  = (receita − custos) ÷ (Valor − VM)
// A RAV não entra. VM só vem preenchido nas compras corporativas. A comissão do parceiro não é descontada.
// O custo do milheiro vem do Notion ("Custo das milhas") e vale o da data de fechamento do negócio.

const AIR = [1, 2, 3, 4, 5, 6].map((n) => ({
  tarifa: `tarifa___trecho_${n}`,
  taxa: n === 1 ? "taxa_de_embarque" : `taxa_de_embarque___trecho_${n}`,
  rc: `rc__trecho_${n}`,
  milhas: `quantidade_de_milhas___trecho_${n}`,
  programa: n === 1 ? "programa_de_emissao" : n === 2 ? "programa_de_emissao_volta" : `programa_de_emissao_trecho_${n}`,
  incentivo: `incentivo___trecho_${n}`,
  du: `du___trecho_${n}`,
}));
const GROUND = [1, 2, 3].map((n) => ({
  tarifa: `tarifa__trecho_${n}_onibustransfertrem`,
  taxas: `taxas__trecho_${n}_onibustransfertrem`,
  comissao: n === 3 ? "comissao_onibtransftrem__trecho_3" : `comissao__onib_transf_trem____trecho_${n}__clonado_`,
}));
const OTHER = {
  vm: "vm",
  tarifaTerrestre: "custo_fornecedor__hotel_",
  taxasTerrestre: "taxas_fornecedor__terrestre",
  comissaoTerrestre: "incentivo____hotel_",
  adicionais: "servicos_adicionais__preco_de_custo",
  taxaFornecedor: "taxa_do_fornecedor",
  fee: "outros_custos_taxa_do_cartao",
};

// Campos do negócio que a sincronização precisa ler para a margem
export const MARGIN_PROPS: string[] = [
  ...AIR.flatMap((t) => Object.values(t)),
  ...GROUND.flatMap((t) => Object.values(t)),
  ...Object.values(OTHER),
];

const num = (v: string | null | undefined) => {
  const n = Number(String(v ?? "").replace(",", "."));
  return Number.isFinite(n) ? n : 0;
};

export type MilesUse = { program: string; miles: number };
// Partes da margem tiradas do negócio (sem o custo das milhas, que depende da tabela do Notion)
export type MarginParts = { base: number; revenue: number; cost: number; miles: MilesUse[] };

export function marginParts(p: Record<string, string | null | undefined>, amount: number): MarginParts {
  const base = amount - num(p[OTHER.vm]);
  let revenue = base + num(p[OTHER.comissaoTerrestre]);
  let cost = num(p[OTHER.tarifaTerrestre]) + num(p[OTHER.taxasTerrestre]) + num(p[OTHER.adicionais]) + num(p[OTHER.taxaFornecedor]) + num(p[OTHER.fee]);
  const miles: MilesUse[] = [];
  for (const t of AIR) {
    revenue += num(p[t.incentivo]) + num(p[t.du]);
    cost += num(p[t.tarifa]) + num(p[t.taxa]) + num(p[t.rc]);
    const m = num(p[t.milhas]);
    if (m > 0) miles.push({ program: String(p[t.programa] ?? "").trim(), miles: m });
  }
  for (const t of GROUND) {
    revenue += num(p[t.comissao]);
    cost += num(p[t.tarifa]) + num(p[t.taxas]);
  }
  return { base, revenue, cost, miles };
}

// ---------------------------------------------------------------- Custo do milheiro (Notion)

export type MilesCost = { program: string; start: string | null; end: string | null; perThousand: number };

// "LatamPass" (HubSpot) = "Latam Pass" (Notion); "Iberia Plus" = "Iberia"; "LifeMiles" = "Lifemiles"
export const programKey = (s: string) =>
  s.normalize("NFD").replace(/[̀-ͯ]/g, "").toLowerCase().replace(/[^a-z0-9]/g, "").replace(/plus$/, "");

// Custo do milheiro do programa na data. Antes da primeira vigência cadastrada, usa a mais antiga (estimated).
export function milheiroOn(costs: MilesCost[], program: string, day: string): { perThousand: number; estimated: boolean } | null {
  const rows = costs.filter((c) => programKey(c.program) === programKey(program)).sort((a, b) => String(a.start ?? "").localeCompare(String(b.start ?? "")));
  if (!rows.length) return null;
  const hit = rows.find((c) => (!c.start || c.start <= day) && (!c.end || day <= c.end));
  if (hit) return { perThousand: hit.perThousand, estimated: false };
  if (rows[0].start && day < rows[0].start) return { perThousand: rows[0].perThousand, estimated: true };
  // Buraco entre vigências ou depois da última fechada: usa a última que começou antes
  const before = rows.filter((c) => !c.start || c.start <= day).pop();
  return before ? { perThousand: before.perThousand, estimated: true } : null;
}

export type DealMargin = { revenue: number; cost: number; base: number; estimated: boolean; missing_miles: boolean };

// Margem do negócio com o custo das milhas. Programa sem custo cadastrado: missing_miles (fica fora da margem).
export function dealMargin(parts: MarginParts, closedOn: string | null, costs: MilesCost[]): DealMargin {
  let cost = parts.cost;
  let estimated = false;
  let missing = false;
  for (const m of parts.miles) {
    const c = closedOn ? milheiroOn(costs, m.program, closedOn) : null;
    if (!c) missing = true;
    else {
      cost += (m.miles / 1000) * c.perThousand;
      estimated ||= c.estimated;
    }
  }
  const r2 = (n: number) => Math.round(n * 100) / 100;
  return { revenue: r2(parts.revenue), cost: r2(cost), base: r2(parts.base), estimated, missing_miles: missing };
}

// Tabela "Custo das milhas" do Notion (API oficial; a integração precisa ter acesso ao banco de dados).
export async function fetchMilesCosts(token: string, databaseId: string): Promise<MilesCost[]> {
  const out: MilesCost[] = [];
  let cursor: string | undefined;
  do {
    const res = await fetch(`https://api.notion.com/v1/databases/${databaseId}/query`, {
      method: "POST",
      headers: { Authorization: `Bearer ${token}`, "Notion-Version": "2022-06-28", "Content-Type": "application/json" },
      body: JSON.stringify(cursor ? { start_cursor: cursor, page_size: 100 } : { page_size: 100 }),
      cache: "no-store",
    });
    if (!res.ok) throw new Error(`Notion ${res.status}: ${(await res.text()).slice(0, 200)}`);
    const j = (await res.json()) as { results: { properties: Record<string, NotionProp> }[]; has_more: boolean; next_cursor: string | null };
    for (const r of j.results) {
      const row = notionMilesRow(r.properties);
      if (row) out.push(row);
    }
    cursor = j.has_more && j.next_cursor ? j.next_cursor : undefined;
  } while (cursor);
  return out;
}

type NotionProp = { select?: { name?: string } | null; number?: number | null; date?: { start?: string | null } | null };

export function notionMilesRow(p: Record<string, NotionProp>): MilesCost | null {
  const program = p["Programa"]?.select?.name ?? "";
  const perThousand = p["R$ por milheiro"]?.number;
  if (!program || typeof perThousand !== "number") return null;
  const day = (x?: { start?: string | null } | null) => (x?.start ? x.start.slice(0, 10) : null);
  return { program, perThousand, start: day(p["Início da vigência"]?.date), end: day(p["Fim da vigência"]?.date) };
}
