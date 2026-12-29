-- Cards da expedição (só Vay, SPEC 2.10). Calculados a cada sincronização; o parceiro não lê nada daqui.
-- (Pode ser rodada de novo sem erro.)

-- "Clientes adquiridos": primeira compra na Vay de cada contato do HubSpot (menor data de fechamento entre os
-- negócios ganhos associados a ele).
create table if not exists public.contact_first_purchase (
  hubspot_contact_id text primary key,
  first_won_on       date,
  synced_at          timestamptz not null default now()
);
alter table public.contact_first_purchase enable row level security;
drop policy if exists contact_first_purchase_vay on public.contact_first_purchase;
create policy contact_first_purchase_vay on public.contact_first_purchase for all
  using (is_vay()) with check (is_vay());

-- "Margem": receita, custos e base (Valor − VM) de cada negócio ganho da agência, pela regra do financeiro.
-- estimated: usou o custo do milheiro mais antigo cadastrado (negócio fechado antes da tabela do Notion).
-- missing_miles: milhas de programa sem custo cadastrado (o negócio fica fora da margem).
create table if not exists public.deal_margins (
  deal_id       uuid primary key references public.deals (id) on delete cascade,
  revenue       numeric(12,2) not null default 0,
  cost          numeric(12,2) not null default 0,
  base          numeric(12,2) not null default 0,
  estimated     boolean not null default false,
  missing_miles boolean not null default false,
  synced_at     timestamptz not null default now()
);
alter table public.deal_margins enable row level security;
drop policy if exists deal_margins_vay on public.deal_margins;
create policy deal_margins_vay on public.deal_margins for all
  using (is_vay()) with check (is_vay());
