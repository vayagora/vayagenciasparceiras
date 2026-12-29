import { describe, expect, it } from "vitest";
import { dealMargin, marginParts, milheiroOn, notionMilesRow, programKey, type MilesCost } from "./margin";

// Tabela "Custo das milhas" do Notion (trecho)
const COSTS: MilesCost[] = [
  { program: "Latam Pass", perThousand: 25, start: "2026-01-01", end: "2026-04-09" },
  { program: "Latam Pass", perThousand: 24, start: "2026-04-10", end: null },
  { program: "Iberia", perThousand: 55, start: "2026-01-01", end: null },
];

describe("margem do negócio (regra do financeiro)", () => {
  it("passagem em milhas (caso real): milhas × milheiro da data de fechamento + taxas de embarque", () => {
    const p = {
      programa_de_emissao: "LatamPass",
      quantidade_de_milhas___trecho_1: "57804",
      taxa_de_embarque: "137.22",
      programa_de_emissao_volta: "LatamPass",
      quantidade_de_milhas___trecho_2: "57804",
      taxa_de_embarque___trecho_2: "924.22",
    };
    const m = dealMargin(marginParts(p, 4684.1), "2026-11-24", COSTS);
    // 115.608 milhas × R$ 24/milheiro = 2.774,59 + taxas 1.061,44
    expect(m).toEqual({ revenue: 4684.1, cost: 3836.03, base: 4684.1, estimated: false, missing_miles: false });
  });

  it("receita soma incentivo, DU e comissões; custos somam tarifa, RC/FEE, terrestre, ônibus, adicionais, taxa do fornecedor e Fee/RC; VM sai da base", () => {
    const p = {
      vm: "200",
      tarifa___trecho_1: "464",
      taxa_de_embarque: "588.02",
      rc__trecho_1: "200",
      incentivo___trecho_1: "30",
      du___trecho_1: "20",
      custo_fornecedor__hotel_: "500",
      taxas_fornecedor__terrestre: "50",
      incentivo____hotel_: "80",
      tarifa__trecho_1_onibustransfertrem: "100",
      taxas__trecho_1_onibustransfertrem: "10",
      comissao_onibtransftrem__trecho_3: "15",
      servicos_adicionais__preco_de_custo: "40",
      taxa_do_fornecedor: "5",
      outros_custos_taxa_do_cartao: "7",
    };
    const parts = marginParts(p, 2000);
    expect(parts.base).toBe(1800);
    expect(parts.revenue).toBe(1800 + 30 + 20 + 80 + 15);
    expect(parts.cost).toBeCloseTo(464 + 588.02 + 200 + 500 + 50 + 100 + 10 + 40 + 5 + 7, 2);
    expect(parts.miles).toEqual([]);
  });

  it("custo do milheiro: vale o da data de fechamento; antes da tabela usa o mais antigo (estimado); programa sem custo fica fora", () => {
    expect(milheiroOn(COSTS, "LatamPass", "2026-03-01")).toEqual({ perThousand: 25, estimated: false });
    expect(milheiroOn(COSTS, "LatamPass", "2026-04-10")).toEqual({ perThousand: 24, estimated: false });
    expect(milheiroOn(COSTS, "Latam Pass", "2025-10-01")).toEqual({ perThousand: 25, estimated: true });
    expect(milheiroOn(COSTS, "Iberia Plus", "2026-06-01")).toEqual({ perThousand: 55, estimated: false });
    expect(milheiroOn(COSTS, "Smiles", "2026-06-01")).toBeNull();
    const semCusto = dealMargin(marginParts({ programa_de_emissao: "Smiles", quantidade_de_milhas___trecho_1: "10000" }, 500), "2026-06-01", COSTS);
    expect(semCusto.missing_miles).toBe(true);
    expect(dealMargin(marginParts({ programa_de_emissao: "LatamPass", quantidade_de_milhas___trecho_1: "10000" }, 500), "2025-12-01", COSTS)).toMatchObject({
      cost: 250,
      estimated: true,
    });
  });

  it("nomes dos programas no HubSpot e no Notion", () => {
    expect(programKey("LatamPass")).toBe(programKey("Latam Pass"));
    expect(programKey("LifeMiles")).toBe(programKey("Lifemiles"));
    expect(programKey("Tap Miles&Go")).toBe("tapmilesgo");
  });

  it("lê a linha do Notion", () => {
    expect(
      notionMilesRow({
        Programa: { select: { name: "Smiles" } },
        "R$ por milheiro": { number: 16.6 },
        "Início da vigência": { date: { start: "2026-08-05" } },
        "Fim da vigência": { date: null },
      }),
    ).toEqual({ program: "Smiles", perThousand: 16.6, start: "2026-08-05", end: null });
    expect(notionMilesRow({ Programa: { select: null }, "R$ por milheiro": { number: 1 } })).toBeNull();
  });
});
