"use client";

// Vay: "Mover para outra expedição" (SPEC 2.9). Lista as expedições da agência, "Nenhuma expedição" e "Automático".
import { useState, useTransition } from "react";
import { moveDeal } from "../../actions";

export type MoveOption = { value: string; label: string };

export function MoveDeal({ dealId, no, current, options }: { dealId: string; no: string; current: string; options: MoveOption[] }) {
  const [open, setOpen] = useState(false);
  const [value, setValue] = useState(current);
  const [pending, start] = useTransition();
  const [err, setErr] = useState("");
  if (!open)
    return (
      <button type="button" className="btn ghost sm nowrap" onClick={() => setOpen(true)}>
        Mover para outra expedição{no ? ` · ${no}` : ""}
      </button>
    );
  const save = () =>
    start(async () => {
      const r = await moveDeal(dealId, value);
      setErr(r?.error ?? "");
      if (r?.ok) setOpen(false);
    });
  return (
    <div className="stack" style={{ gap: 6, minWidth: 220 }}>
      <label className="sr-only" htmlFor={`mv-${dealId}`}>Expedição do negócio {no}</label>
      <select id={`mv-${dealId}`} className="select cell-sel" value={value} disabled={pending} onChange={(e) => setValue(e.target.value)}>
        {options.map((o) => <option key={o.value} value={o.value}>{o.label}</option>)}
      </select>
      <div className="row" style={{ gap: 6 }}>
        <button type="button" className="btn primary sm" disabled={pending || value === current} onClick={save}>
          {pending ? "Movendo…" : "Mover"}
        </button>
        <button type="button" className="btn ghost sm" disabled={pending} onClick={() => { setOpen(false); setValue(current); }}>
          Cancelar
        </button>
      </div>
      {err ? <div className="sub" role="alert" style={{ color: "var(--red-700)" }}>{err}</div> : null}
    </div>
  );
}
