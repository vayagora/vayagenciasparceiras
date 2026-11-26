-- SPEC 2.9: "Mover para outra expedição" (Vay). Reaproveita deals.override_expedition_id / override_none,
-- que a sincronização nunca altera. Os valores antigos (da época em que a Vay atribuía no sistema, ignorados
-- desde a SPEC 2.0) são limpos para não voltarem a valer.
update public.deals set override_expedition_id = null, override_none = false
where override_expedition_id is not null or override_none;

alter table public.deals add column moved_by_name text not null default '';
alter table public.deals add column moved_at timestamptz;
