import Link from "next/link";
import { Badge, Kpi, Tip } from "@/components/ui";
import { addMoney, expEnd, isDone, ZERO } from "@/lib/commission";
import { loadWorld, requireVay } from "@/lib/data";
import { brl, fmtDate, fmtDateTime, plural } from "@/lib/format";
import { createClient } from "@/lib/supabase/server";
import { ExpeditionList } from "@/components/ExpeditionList";
import { SyncButton } from "./SyncButton";
import { MoveDeal } from "../expedicoes/[id]/MoveDeal";

export const metadata = { title: "Visão geral" };

export default async function OverviewPage() {
  await requireVay();
  const world = await loadWorld();
  const { partners, exps, ledger } = world;
  const supabase = await createClient();
  const { data: lastRun } = await supabase
    .from("sync_runs")
    .select("started_at, ok, error")
    .order("started_at", { ascending: false })
    .limit(1)
    .maybeSingle();
  const lastTxt = !lastRun
    ? "Ainda não sincronizado"
    : lastRun.ok === false
      ? `Última tentativa ${fmtDateTime(lastRun.started_at)} falhou: ${lastRun.error ?? "erro"}`
      : `Última sincronização: ${fmtDateTime(lastRun.started_at)}`;
  const partnerById = new Map(partners.map((p) => [p.id, p]));

  const total = ledger.paid.reduce((a, r) => addMoney(a, r.com), ZERO);
  const allStats = exps.map((e) => ledger.expStats(e));
  const clientCount = allStats.reduce((a, t) => a + t.n, 0);
  const negotiating = allStats.reduce((a, t) => a + (t.stages.negociacao ?? 0) + (t.stages.em_contato ?? 0), 0);
  // Expedições que já terminaram e esperam a Vay confirmar (fechamento libera os créditos)
  const toFinish = exps.filter((e) => isDone(e) && !e.finished_at);
  const pendingExps = exps
    .map((e) => ({ e, n: ledger.pendingFor(e) }))
    .filter((x) => x.n > 0);
  const toReview = pendingExps.reduce((a, x) => a + x.n, 0);
  // Negócios da agência (sinalizados) sem expedição compatível: corrigir datas/destino no HubSpot ou criar a expedição
  const noExp = partners.flatMap((p) => ledger.withoutExpedition(p.id));
  const portal = process.env.HUBSPOT_PORTAL_ID ?? "44656712";

  const partnerRows = partners.map((p) => {
    const ex = exps.filter((e) => e.partner_id === p.id);
    const st = ex.map((e) => ledger.expStats(e));
    const m = st.reduce((a, t) => addMoney(a, t), ZERO);
    return { p, exps: ex.length, clients: st.reduce((a, t) => a + t.n, 0), sold: m.sold, com: m.total };
  });

  return (
    <>
      <div className="page-head">
        <div>
          <div className="eyebrow">Painel Vay Agora</div>
          <div className="ttl">
            <h1 className="page-title">Visão geral dos parceiros</h1>
            <Tip>Resultados de todos os parceiros, com base nos negócios do HubSpot marcados como de agência parceira.</Tip>
          </div>
        </div>
        <SyncButton last={lastTxt} />
      </div>

      <div className="grid-kpi">
        <Kpi accent label="Volume vendido pelas agências" value={brl(total.sold)} sub={plural(ledger.paid.length, "negócio vinculado", "negócios vinculados") + " a expedições"} />
        <Kpi label="Comissões dos parceiros" value={brl(total.total)} sub={`Liberadas e a liberar · ${plural(partners.length, "parceiro", "parceiros")}`} />
        <Kpi label="Clientes" value={String(clientCount)} sub={`Negócios das agências no HubSpot, em ${plural(exps.length, "expedição", "expedições")}`} />
        <Kpi label="Em contato ou negociação" value={String(negotiating)} sub="Pela etapa do negócio no HubSpot" />
      </div>

      {toFinish.length > 0 ? (
        <section className="card pad stack" role="status" style={{ borderColor: "var(--yellow-300)", background: "var(--yellow-50)" }}>
          <div className="ttl">
            <h2 className="section-title">
              {toFinish.length === 1 ? "1 expedição já terminou e precisa ser concluída" : `${toFinish.length} expedições já terminaram e precisam ser concluídas`}
            </h2>
            <Tip>A data de fim já passou. Abra a expedição e use “Concluir expedição”: a Vay confirma que ela aconteceu e registra o valor apurado; depois, a equipe lança os créditos no HubSpot.</Tip>
          </div>
          <div className="row">
            {toFinish.map((e) => (
              <Link key={e.id} href={`/expedicoes/${e.id}`} className="btn outline sm">
                {e.name} · {partnerById.get(e.partner_id)?.name} · terminou em {fmtDate(expEnd(e))} · {brl(ledger.earnings(e.id).total)}
              </Link>
            ))}
          </div>
        </section>
      ) : null}

      {toReview > 0 ? (
        <section className="card pad stack" style={{ borderColor: "var(--yellow-300)", background: "var(--yellow-50)" }}>
          <div className="ttl">
            <h2 className="section-title">{plural(toReview, "passageiro a conferir", "passageiros a conferir")}</h2>
            <Tip>Passageiros de negócios com vários passageiros ou não sinalizados no HubSpot, com destino e datas de uma expedição. Corrija no HubSpot (vão para Passageiros na próxima sincronização) ou marque como conferido.</Tip>
          </div>
          <div className="row">
            {pendingExps.map(({ e, n }) => (
              <Link key={e.id} href={`/expedicoes/${e.id}?aba=conferir`} className="btn outline sm">
                {e.name} · {partnerById.get(e.partner_id)?.name} · {n} a conferir
              </Link>
            ))}
          </div>
        </section>
      ) : null}

      {noExp.length > 0 ? (
        <section className="card pad stack" style={{ borderColor: "var(--red-300)", background: "var(--red-50)" }}>
          <div className="ttl">
            <h2 className="section-title">{plural(noExp.length, "negócio da agência sem expedição", "negócios da agência sem expedição")}</h2>
            <Tip>Negócios da agência com viagem futura cujo destino e datas não combinam com nenhuma expedição do parceiro (nem a até 30 dias de uma). Corrija o roteiro no HubSpot, crie a expedição ou use “Mover para outra expedição”.</Tip>
          </div>
          <div className="stack" style={{ gap: 8 }}>
            {noExp.map((r) => (
              <div key={r.deal.id} className="row" style={{ gap: 10 }}>
                <a href={r.deal.hubspot_id ? `https://app.hubspot.com/contacts/${portal}/record/0-3/${r.deal.hubspot_id}` : undefined} target="_blank" rel="noreferrer" className="btn outline sm">
                  {r.deal.name || `#${r.deal.hubspot_id}`} · {r.partner?.name}
                </a>
                <MoveDeal
                  dealId={r.deal.id}
                  no=""
                  current="auto"
                  options={[
                    { value: "auto", label: "Automático (regra do sistema)" },
                    ...exps
                      .filter((e) => e.partner_id === r.partner?.id)
                      .sort((a, b) => (a.start_date < b.start_date ? -1 : 1))
                      .map((e) => ({ value: e.id, label: `${e.name} · ${fmtDate(e.start_date)}` })),
                    { value: "none", label: "Nenhuma expedição (não remunera)" },
                  ]}
                />
              </div>
            ))}
          </div>
        </section>
      ) : null}

      <section className="card">
        <div className="card-head"><h2 className="section-title">Resultado por parceiro</h2></div>
        <div className="table-wrap">
          <table className="tbl" style={{ minWidth: 760 }}>
            <thead>
              <tr>
                <th>Parceiro</th>
                <th className="num">Expedições</th>
                <th className="num">Clientes</th>
                <th className="num">Volume vendido</th>
                <th className="num">Comissão do parceiro</th>
              </tr>
            </thead>
            <tbody>
              {partnerRows.map((r) => (
                <tr key={r.p.id}>
                  <td>
                    <Link href={`/parceiros/${r.p.id}`} className="strong">{r.p.name}</Link>
                    <div className="sub">{r.p.contact_email}</div>
                  </td>
                  <td className="num">{r.exps}</td>
                  <td className="num">{r.clients}</td>
                  <td className="num">{brl(r.sold)}</td>
                  <td className="num strong">{brl(r.com)}</td>
                </tr>
              ))}
              {partnerRows.length === 0 ? (
                <tr><td colSpan={5} className="empty">Nenhum parceiro ainda. <Link href="/parceiros">Cadastrar parceiro</Link></td></tr>
              ) : null}
            </tbody>
          </table>
        </div>
      </section>

      <section className="stack exp-sec" aria-label="Expedições">
        <div className="sec-head">
          <div className="ttl">
            <h2 className="section-title">Expedições</h2>
            <Badge tone="neutral">{exps.length}</Badge>
            <Tip>Para iniciar uma expedição, entre no parceiro.</Tip>
          </div>
        </div>
        <ExpeditionList exps={exps} world={world} isVay showPartner emptyText="Nenhuma expedição ainda." />
      </section>
    </>
  );
}
