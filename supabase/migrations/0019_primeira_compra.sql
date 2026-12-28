-- Cards da expedição (só Vay): "Clientes adquiridos" = passageiros da expedição cuja primeira compra na Vay
-- (menor data de fechamento entre os negócios ganhos associados ao contato no HubSpot) é a desta expedição.
-- Calculado a cada sincronização. Só a Vay lê: o parceiro não vê o histórico de compras dos clientes na Vay.
create table public.contact_first_purchase (
  hubspot_contact_id text primary key,
  first_won_on       date,
  synced_at          timestamptz not null default now()
);
alter table public.contact_first_purchase enable row level security;
create policy contact_first_purchase_vay on public.contact_first_purchase for all
  using (is_vay()) with check (is_vay());
