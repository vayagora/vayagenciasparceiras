-- REFERÊNCIA (não é migração e não roda sozinho): esquema public final após as migrações 0001–0018.
-- Gerado com pg_dump --schema-only. Para instalar, rode supabase/migrations/ em ordem. Ver docs/HANDOFF.md.

--
-- PostgreSQL database dump
--

\restrict fwYZpbqzBEdlALZbD1ZaejjcTv1rUkpsUBvbziTDDEH4ob0sVevtq68cRYiS69w



--
-- Name: public; Type: SCHEMA; Schema: -; Owner: -
--

CREATE SCHEMA public;


--
-- Name: SCHEMA public; Type: COMMENT; Schema: -; Owner: -
--

COMMENT ON SCHEMA public IS 'standard public schema';


--
-- Name: deal_folder_visible_to_partner(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.deal_folder_visible_to_partner(folder text) RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  select exists (select 1 from deals d where d.id::text = folder and d.signaled and d.afiliado = my_afiliado());
$$;


--
-- Name: deal_visible_to_partner(uuid); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.deal_visible_to_partner(d_id uuid) RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  select exists (select 1 from deals d where d.id = d_id and d.signaled and d.afiliado = my_afiliado());
$$;


--
-- Name: fold_name(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.fold_name(s text) RETURNS text
    LANGUAGE sql IMMUTABLE
    AS $$
  select trim(regexp_replace(
    ' ' || regexp_replace(lower(trim(translate(coalesce(s, ''),
      'áàâãäåéèêëíìîïóòôõöúùûüçñÁÀÂÃÄÅÉÈÊËÍÌÎÏÓÒÔÕÖÚÙÛÜÇÑ',
      'aaaaaaeeeeiiiiooooouuuucnAAAAAAEEEEIIIIOOOOOUUUUCN'))), '\s+', ' ', 'g') || ' ',
    ' ((de|da|do|das|dos|e) )+', ' ', 'g'));
$$;


--
-- Name: handle_new_user(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.handle_new_user() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
begin
  insert into profiles (id, email, full_name)
  values (new.id, coalesce(new.email, ''), new.raw_user_meta_data ->> 'full_name');
  return new;
end;
$$;


--
-- Name: is_vay(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.is_vay() RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  select exists (select 1 from profiles where id = auth.uid() and role = 'vay');
$$;


--
-- Name: my_afiliado(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.my_afiliado() RETURNS text
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  select p.afiliado from profiles pr join partners p on p.id = pr.partner_id
  where pr.id = auth.uid() and pr.role = 'parceiro';
$$;


--
-- Name: my_partner_id(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.my_partner_id() RETURNS uuid
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  select partner_id from profiles where id = auth.uid() and role = 'parceiro';
$$;


--
-- Name: names_match(text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.names_match(a text, b text) RETURNS boolean
    LANGUAGE sql IMMUTABLE
    AS $$
  select position(' ' in fold_name(a)) > 0 and fold_name(a) = fold_name(b);
$$;




--
-- Name: deal_passengers; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.deal_passengers (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    deal_id uuid NOT NULL,
    hubspot_contact_id text,
    name text NOT NULL,
    email text DEFAULT ''::text NOT NULL,
    phone text DEFAULT ''::text NOT NULL,
    is_titular boolean DEFAULT false NOT NULL,
    first_seen_at timestamp with time zone DEFAULT now() NOT NULL,
    "position" integer DEFAULT 0 NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    is_buyer boolean DEFAULT false NOT NULL,
    is_passenger boolean DEFAULT true NOT NULL
);


--
-- Name: passenger_visible_to_partner(public.deal_passengers); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.passenger_visible_to_partner(p public.deal_passengers) RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  select public.deal_visible_to_partner(p.deal_id);
$$;


--
-- Name: person_key(text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.person_key(contact_id text, name text) RETURNS text
    LANGUAGE sql IMMUTABLE
    AS $$
  select case when coalesce(contact_id, '') <> '' then 'c:' || contact_id else 'n:' || public.fold_name(name) end;
$$;


--
-- Name: phone_key(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.phone_key(p text) RETURNS text
    LANGUAGE sql IMMUTABLE
    AS $$
  select right(regexp_replace(coalesce(p, ''), '\D', '', 'g'), 11);
$$;


--
-- Name: refresh_passenger_count(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.refresh_passenger_count() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare
  d uuid := coalesce(new.deal_id, old.deal_id);
begin
  update deals set passenger_count = (select count(*) from deal_passengers where deal_id = d and is_passenger)
  where id = d;
  if tg_op = 'UPDATE' and old.deal_id is distinct from new.deal_id then
    update deals set passenger_count = (select count(*) from deal_passengers where deal_id = old.deal_id and is_passenger)
    where id = old.deal_id;
  end if;
  return null;
end;
$$;


--
-- Name: same_person(text, text, text, text, text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.same_person(c_contact text, c_email text, c_phone text, p_contact text, p_email text, p_phone text) RETURNS boolean
    LANGUAGE sql IMMUTABLE
    AS $$
  select case
    when coalesce(c_contact, '') <> '' and coalesce(p_contact, '') <> '' then c_contact = p_contact
    when coalesce(trim(c_email), '') <> '' and coalesce(trim(p_email), '') <> ''
      then lower(trim(c_email)) = lower(trim(p_email))
    when phone_key(c_phone) <> '' and phone_key(p_phone) <> '' then phone_key(c_phone) = phone_key(p_phone)
    else false
  end;
$$;


--
-- Name: balance_entries; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.balance_entries (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    partner_id uuid NOT NULL,
    kind text NOT NULL,
    amount numeric(12,2) NOT NULL,
    entry_date date DEFAULT CURRENT_DATE NOT NULL,
    title text NOT NULL,
    note text DEFAULT ''::text NOT NULL,
    created_by uuid,
    created_by_name text DEFAULT ''::text NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    expedition_id uuid,
    CONSTRAINT balance_entries_amount_check CHECK ((amount > (0)::numeric)),
    CONSTRAINT balance_entries_kind_check CHECK ((kind = ANY (ARRAY['in'::text, 'out'::text])))
);


--
-- Name: credit_entries; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.credit_entries (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    partner_id uuid NOT NULL,
    hubspot_id text NOT NULL,
    created_on timestamp with time zone NOT NULL,
    title text DEFAULT ''::text NOT NULL,
    kind text NOT NULL,
    reason text DEFAULT ''::text NOT NULL,
    amount numeric(12,2) DEFAULT 0 NOT NULL,
    synced_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT credit_entries_kind_check CHECK ((kind = ANY (ARRAY['acumulo'::text, 'uso'::text])))
);


--
-- Name: deal_cashback_history; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.deal_cashback_history (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    deal_id uuid NOT NULL,
    old_value numeric(12,2),
    new_value numeric(12,2),
    calculated numeric(12,2) NOT NULL,
    note text DEFAULT ''::text NOT NULL,
    changed_by uuid,
    changed_by_name text DEFAULT ''::text NOT NULL,
    changed_at timestamp with time zone DEFAULT now() NOT NULL
);


--
-- Name: deal_notes; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.deal_notes (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    deal_id uuid NOT NULL,
    product text NOT NULL,
    body text DEFAULT ''::text NOT NULL,
    file_path text,
    file_name text,
    created_by uuid,
    created_by_name text DEFAULT ''::text NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT deal_notes_check CHECK (((body <> ''::text) OR (file_path IS NOT NULL))),
    CONSTRAINT deal_notes_product_check CHECK ((product = ANY (ARRAY['voo'::text, 'hotel'::text, 'seguro'::text])))
);


--
-- Name: deal_reviews; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.deal_reviews (
    deal_id uuid NOT NULL,
    flags text[] DEFAULT '{}'::text[] NOT NULL,
    reviewed_by uuid,
    reviewed_by_name text DEFAULT ''::text NOT NULL,
    reviewed_at timestamp with time zone DEFAULT now() NOT NULL
);


--
-- Name: deals; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.deals (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    hubspot_id text,
    afiliado text NOT NULL,
    closed_on date,
    legs jsonb NOT NULL,
    end_date date NOT NULL,
    voo numeric(12,2) DEFAULT 0 NOT NULL,
    hotel numeric(12,2) DEFAULT 0 NOT NULL,
    seguro numeric(12,2) DEFAULT 0 NOT NULL,
    override_expedition_id uuid,
    override_none boolean DEFAULT false NOT NULL,
    reviewed boolean DEFAULT false NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    seq bigint NOT NULL,
    passenger_count integer DEFAULT 0 NOT NULL,
    titular_labeled boolean DEFAULT true NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    name text DEFAULT ''::text NOT NULL,
    signaled boolean DEFAULT true NOT NULL,
    hs_origem text DEFAULT ''::text NOT NULL,
    hs_agency text DEFAULT ''::text NOT NULL,
    details jsonb DEFAULT '{}'::jsonb NOT NULL,
    payment_methods text[] DEFAULT '{}'::text[] NOT NULL,
    cashback_override numeric(12,2),
    hs_stage text DEFAULT ''::text NOT NULL,
    stage_kind text DEFAULT 'won'::text NOT NULL,
    partner_note text DEFAULT ''::text NOT NULL,
    matched_expedition_id uuid,
    moved_by_name text DEFAULT ''::text NOT NULL,
    moved_at timestamp with time zone,
    CONSTRAINT deals_cashback_override_check CHECK ((cashback_override >= (0)::numeric)),
    CONSTRAINT deals_legs_check CHECK (((jsonb_typeof(legs) = 'array'::text) AND (jsonb_array_length(legs) > 0))),
    CONSTRAINT deals_stage_kind_check CHECK ((stage_kind = ANY (ARRAY['won'::text, 'open'::text, 'lost'::text])))
);


--
-- Name: deals_seq_seq; Type: SEQUENCE; Schema: public; Owner: -
--

ALTER TABLE public.deals ALTER COLUMN seq ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME public.deals_seq_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: expedition_approvals; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.expedition_approvals (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    expedition_id uuid NOT NULL,
    deal_id uuid NOT NULL,
    passenger_keys text[] NOT NULL,
    approved_by uuid,
    approved_by_name text DEFAULT ''::text NOT NULL,
    approved_at timestamp with time zone DEFAULT now() NOT NULL
);


--
-- Name: expedition_pending; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.expedition_pending (
    expedition_id uuid NOT NULL,
    person_key text NOT NULL,
    person_name text DEFAULT ''::text NOT NULL
);


--
-- Name: expedition_reviews; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.expedition_reviews (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    expedition_id uuid NOT NULL,
    person_key text NOT NULL,
    person_name text DEFAULT ''::text NOT NULL,
    reviewed_by uuid,
    reviewed_by_name text DEFAULT ''::text NOT NULL,
    reviewed_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT expedition_reviews_person_key_check CHECK ((length(person_key) > 2))
);


--
-- Name: expeditions; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.expeditions (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    partner_id uuid NOT NULL,
    name text NOT NULL,
    city text NOT NULL,
    start_date date NOT NULL,
    days integer NOT NULL,
    created_by uuid,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    arrival_airport text,
    departure_airport text,
    finished_at timestamp with time zone,
    finished_by uuid,
    finished_by_name text DEFAULT ''::text NOT NULL,
    finished_amount numeric(12,2),
    CONSTRAINT expeditions_days_check CHECK ((days > 0))
);


--
-- Name: partners; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.partners (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    name text NOT NULL,
    afiliado text NOT NULL,
    contact_email text,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    agreement_path text,
    agreement_name text,
    hubspot_company_id text,
    credit_balance numeric(12,2),
    credit_synced_at timestamp with time zone
);


--
-- Name: profiles; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.profiles (
    id uuid NOT NULL,
    email text NOT NULL,
    full_name text,
    role text DEFAULT 'parceiro'::text NOT NULL,
    partner_id uuid,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT profiles_role_check CHECK ((role = ANY (ARRAY['vay'::text, 'parceiro'::text])))
);


--
-- Name: sync_runs; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.sync_runs (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    started_at timestamp with time zone DEFAULT now() NOT NULL,
    finished_at timestamp with time zone,
    ok boolean,
    deals integer DEFAULT 0 NOT NULL,
    error text
);


--
-- Name: balance_entries balance_entries_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.balance_entries
    ADD CONSTRAINT balance_entries_pkey PRIMARY KEY (id);


--
-- Name: credit_entries credit_entries_hubspot_id_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.credit_entries
    ADD CONSTRAINT credit_entries_hubspot_id_key UNIQUE (hubspot_id);


--
-- Name: credit_entries credit_entries_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.credit_entries
    ADD CONSTRAINT credit_entries_pkey PRIMARY KEY (id);


--
-- Name: deal_cashback_history deal_cashback_history_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.deal_cashback_history
    ADD CONSTRAINT deal_cashback_history_pkey PRIMARY KEY (id);


--
-- Name: deal_notes deal_notes_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.deal_notes
    ADD CONSTRAINT deal_notes_pkey PRIMARY KEY (id);


--
-- Name: deal_passengers deal_passengers_contact_uniq; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.deal_passengers
    ADD CONSTRAINT deal_passengers_contact_uniq UNIQUE (deal_id, hubspot_contact_id);


--
-- Name: deal_passengers deal_passengers_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.deal_passengers
    ADD CONSTRAINT deal_passengers_pkey PRIMARY KEY (id);


--
-- Name: deal_reviews deal_reviews_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.deal_reviews
    ADD CONSTRAINT deal_reviews_pkey PRIMARY KEY (deal_id);


--
-- Name: deals deals_hubspot_id_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.deals
    ADD CONSTRAINT deals_hubspot_id_key UNIQUE (hubspot_id);


--
-- Name: deals deals_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.deals
    ADD CONSTRAINT deals_pkey PRIMARY KEY (id);


--
-- Name: expedition_approvals expedition_approvals_expedition_id_deal_id_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.expedition_approvals
    ADD CONSTRAINT expedition_approvals_expedition_id_deal_id_key UNIQUE (expedition_id, deal_id);


--
-- Name: expedition_approvals expedition_approvals_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.expedition_approvals
    ADD CONSTRAINT expedition_approvals_pkey PRIMARY KEY (id);


--
-- Name: expedition_pending expedition_pending_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.expedition_pending
    ADD CONSTRAINT expedition_pending_pkey PRIMARY KEY (expedition_id, person_key);


--
-- Name: expedition_reviews expedition_reviews_expedition_id_person_key_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.expedition_reviews
    ADD CONSTRAINT expedition_reviews_expedition_id_person_key_key UNIQUE (expedition_id, person_key);


--
-- Name: expedition_reviews expedition_reviews_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.expedition_reviews
    ADD CONSTRAINT expedition_reviews_pkey PRIMARY KEY (id);


--
-- Name: expeditions expeditions_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.expeditions
    ADD CONSTRAINT expeditions_pkey PRIMARY KEY (id);


--
-- Name: partners partners_afiliado_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.partners
    ADD CONSTRAINT partners_afiliado_key UNIQUE (afiliado);


--
-- Name: partners partners_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.partners
    ADD CONSTRAINT partners_pkey PRIMARY KEY (id);


--
-- Name: profiles profiles_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.profiles
    ADD CONSTRAINT profiles_pkey PRIMARY KEY (id);


--
-- Name: sync_runs sync_runs_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.sync_runs
    ADD CONSTRAINT sync_runs_pkey PRIMARY KEY (id);


--
-- Name: balance_entries_expedition_key; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX balance_entries_expedition_key ON public.balance_entries USING btree (expedition_id) WHERE (expedition_id IS NOT NULL);


--
-- Name: balance_entries_partner_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX balance_entries_partner_idx ON public.balance_entries USING btree (partner_id, entry_date);


--
-- Name: credit_entries_partner_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX credit_entries_partner_idx ON public.credit_entries USING btree (partner_id, created_on DESC);


--
-- Name: deal_cashback_history_deal_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX deal_cashback_history_deal_idx ON public.deal_cashback_history USING btree (deal_id, changed_at);


--
-- Name: deal_notes_deal_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX deal_notes_deal_idx ON public.deal_notes USING btree (deal_id);


--
-- Name: deal_passengers_deal_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX deal_passengers_deal_idx ON public.deal_passengers USING btree (deal_id);


--
-- Name: deal_passengers_one_titular; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX deal_passengers_one_titular ON public.deal_passengers USING btree (deal_id) WHERE is_titular;


--
-- Name: deals_afiliado_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX deals_afiliado_idx ON public.deals USING btree (afiliado);


--
-- Name: expeditions_partner_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX expeditions_partner_idx ON public.expeditions USING btree (partner_id);


--
-- Name: deal_passengers deal_passengers_count; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER deal_passengers_count AFTER INSERT OR DELETE OR UPDATE ON public.deal_passengers FOR EACH ROW EXECUTE FUNCTION public.refresh_passenger_count();


--
-- Name: balance_entries balance_entries_created_by_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.balance_entries
    ADD CONSTRAINT balance_entries_created_by_fkey FOREIGN KEY (created_by) REFERENCES auth.users(id) ON DELETE SET NULL;


--
-- Name: balance_entries balance_entries_expedition_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.balance_entries
    ADD CONSTRAINT balance_entries_expedition_id_fkey FOREIGN KEY (expedition_id) REFERENCES public.expeditions(id) ON DELETE RESTRICT;


--
-- Name: balance_entries balance_entries_partner_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.balance_entries
    ADD CONSTRAINT balance_entries_partner_id_fkey FOREIGN KEY (partner_id) REFERENCES public.partners(id) ON DELETE CASCADE;


--
-- Name: credit_entries credit_entries_partner_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.credit_entries
    ADD CONSTRAINT credit_entries_partner_id_fkey FOREIGN KEY (partner_id) REFERENCES public.partners(id) ON DELETE CASCADE;


--
-- Name: deal_cashback_history deal_cashback_history_changed_by_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.deal_cashback_history
    ADD CONSTRAINT deal_cashback_history_changed_by_fkey FOREIGN KEY (changed_by) REFERENCES auth.users(id) ON DELETE SET NULL;


--
-- Name: deal_cashback_history deal_cashback_history_deal_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.deal_cashback_history
    ADD CONSTRAINT deal_cashback_history_deal_id_fkey FOREIGN KEY (deal_id) REFERENCES public.deals(id) ON DELETE CASCADE;


--
-- Name: deal_notes deal_notes_created_by_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.deal_notes
    ADD CONSTRAINT deal_notes_created_by_fkey FOREIGN KEY (created_by) REFERENCES auth.users(id) ON DELETE SET NULL;


--
-- Name: deal_notes deal_notes_deal_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.deal_notes
    ADD CONSTRAINT deal_notes_deal_id_fkey FOREIGN KEY (deal_id) REFERENCES public.deals(id) ON DELETE CASCADE;


--
-- Name: deal_passengers deal_passengers_deal_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.deal_passengers
    ADD CONSTRAINT deal_passengers_deal_id_fkey FOREIGN KEY (deal_id) REFERENCES public.deals(id) ON DELETE CASCADE;


--
-- Name: deal_reviews deal_reviews_deal_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.deal_reviews
    ADD CONSTRAINT deal_reviews_deal_id_fkey FOREIGN KEY (deal_id) REFERENCES public.deals(id) ON DELETE CASCADE;


--
-- Name: deal_reviews deal_reviews_reviewed_by_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.deal_reviews
    ADD CONSTRAINT deal_reviews_reviewed_by_fkey FOREIGN KEY (reviewed_by) REFERENCES auth.users(id) ON DELETE SET NULL;


--
-- Name: deals deals_matched_expedition_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.deals
    ADD CONSTRAINT deals_matched_expedition_id_fkey FOREIGN KEY (matched_expedition_id) REFERENCES public.expeditions(id) ON DELETE SET NULL;


--
-- Name: deals deals_override_expedition_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.deals
    ADD CONSTRAINT deals_override_expedition_id_fkey FOREIGN KEY (override_expedition_id) REFERENCES public.expeditions(id) ON DELETE SET NULL;


--
-- Name: expedition_approvals expedition_approvals_approved_by_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.expedition_approvals
    ADD CONSTRAINT expedition_approvals_approved_by_fkey FOREIGN KEY (approved_by) REFERENCES auth.users(id) ON DELETE SET NULL;


--
-- Name: expedition_approvals expedition_approvals_deal_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.expedition_approvals
    ADD CONSTRAINT expedition_approvals_deal_id_fkey FOREIGN KEY (deal_id) REFERENCES public.deals(id) ON DELETE CASCADE;


--
-- Name: expedition_approvals expedition_approvals_expedition_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.expedition_approvals
    ADD CONSTRAINT expedition_approvals_expedition_id_fkey FOREIGN KEY (expedition_id) REFERENCES public.expeditions(id) ON DELETE CASCADE;


--
-- Name: expedition_pending expedition_pending_expedition_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.expedition_pending
    ADD CONSTRAINT expedition_pending_expedition_id_fkey FOREIGN KEY (expedition_id) REFERENCES public.expeditions(id) ON DELETE CASCADE;


--
-- Name: expedition_reviews expedition_reviews_expedition_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.expedition_reviews
    ADD CONSTRAINT expedition_reviews_expedition_id_fkey FOREIGN KEY (expedition_id) REFERENCES public.expeditions(id) ON DELETE CASCADE;


--
-- Name: expedition_reviews expedition_reviews_reviewed_by_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.expedition_reviews
    ADD CONSTRAINT expedition_reviews_reviewed_by_fkey FOREIGN KEY (reviewed_by) REFERENCES auth.users(id) ON DELETE SET NULL;


--
-- Name: expeditions expeditions_created_by_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.expeditions
    ADD CONSTRAINT expeditions_created_by_fkey FOREIGN KEY (created_by) REFERENCES auth.users(id) ON DELETE SET NULL;


--
-- Name: expeditions expeditions_finished_by_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.expeditions
    ADD CONSTRAINT expeditions_finished_by_fkey FOREIGN KEY (finished_by) REFERENCES auth.users(id) ON DELETE SET NULL;


--
-- Name: expeditions expeditions_partner_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.expeditions
    ADD CONSTRAINT expeditions_partner_id_fkey FOREIGN KEY (partner_id) REFERENCES public.partners(id) ON DELETE CASCADE;


--
-- Name: profiles profiles_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.profiles
    ADD CONSTRAINT profiles_id_fkey FOREIGN KEY (id) REFERENCES auth.users(id) ON DELETE CASCADE;


--
-- Name: profiles profiles_partner_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.profiles
    ADD CONSTRAINT profiles_partner_id_fkey FOREIGN KEY (partner_id) REFERENCES public.partners(id) ON DELETE SET NULL;


--
-- Name: balance_entries; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.balance_entries ENABLE ROW LEVEL SECURITY;

--
-- Name: balance_entries balance_entries_select; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY balance_entries_select ON public.balance_entries FOR SELECT USING ((public.is_vay() OR (partner_id = public.my_partner_id())));


--
-- Name: balance_entries balance_entries_write; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY balance_entries_write ON public.balance_entries USING (public.is_vay()) WITH CHECK (public.is_vay());


--
-- Name: credit_entries; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.credit_entries ENABLE ROW LEVEL SECURITY;

--
-- Name: credit_entries credit_entries_select; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY credit_entries_select ON public.credit_entries FOR SELECT USING ((public.is_vay() OR (partner_id = public.my_partner_id())));


--
-- Name: deal_cashback_history; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.deal_cashback_history ENABLE ROW LEVEL SECURITY;

--
-- Name: deal_cashback_history deal_cashback_history_vay; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY deal_cashback_history_vay ON public.deal_cashback_history USING (public.is_vay()) WITH CHECK (public.is_vay());


--
-- Name: deal_notes; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.deal_notes ENABLE ROW LEVEL SECURITY;

--
-- Name: deal_notes deal_notes_select; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY deal_notes_select ON public.deal_notes FOR SELECT USING ((public.is_vay() OR public.deal_visible_to_partner(deal_id)));


--
-- Name: deal_notes deal_notes_write; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY deal_notes_write ON public.deal_notes USING (public.is_vay()) WITH CHECK (public.is_vay());


--
-- Name: deal_passengers; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.deal_passengers ENABLE ROW LEVEL SECURITY;

--
-- Name: deal_passengers deal_passengers_select; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY deal_passengers_select ON public.deal_passengers FOR SELECT USING ((public.is_vay() OR public.passenger_visible_to_partner(deal_passengers.*)));


--
-- Name: deal_passengers deal_passengers_write; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY deal_passengers_write ON public.deal_passengers USING (public.is_vay()) WITH CHECK (public.is_vay());


--
-- Name: deal_reviews; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.deal_reviews ENABLE ROW LEVEL SECURITY;

--
-- Name: deal_reviews deal_reviews_vay; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY deal_reviews_vay ON public.deal_reviews USING (public.is_vay()) WITH CHECK (public.is_vay());


--
-- Name: deals; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.deals ENABLE ROW LEVEL SECURITY;

--
-- Name: deals deals_select; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY deals_select ON public.deals FOR SELECT USING ((public.is_vay() OR (signaled AND (afiliado = public.my_afiliado()))));


--
-- Name: deals deals_write; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY deals_write ON public.deals USING (public.is_vay()) WITH CHECK (public.is_vay());


--
-- Name: expedition_approvals; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.expedition_approvals ENABLE ROW LEVEL SECURITY;

--
-- Name: expedition_approvals expedition_approvals_select; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY expedition_approvals_select ON public.expedition_approvals FOR SELECT USING ((public.is_vay() OR (EXISTS ( SELECT 1
   FROM public.expeditions e
  WHERE ((e.id = expedition_approvals.expedition_id) AND (e.partner_id = public.my_partner_id()))))));


--
-- Name: expedition_approvals expedition_approvals_write; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY expedition_approvals_write ON public.expedition_approvals USING (public.is_vay()) WITH CHECK (public.is_vay());


--
-- Name: expedition_pending; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.expedition_pending ENABLE ROW LEVEL SECURITY;

--
-- Name: expedition_pending expedition_pending_select; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY expedition_pending_select ON public.expedition_pending FOR SELECT USING ((public.is_vay() OR (EXISTS ( SELECT 1
   FROM public.expeditions e
  WHERE ((e.id = expedition_pending.expedition_id) AND (e.partner_id = public.my_partner_id()))))));


--
-- Name: expedition_pending expedition_pending_write; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY expedition_pending_write ON public.expedition_pending USING (public.is_vay()) WITH CHECK (public.is_vay());


--
-- Name: expedition_reviews; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.expedition_reviews ENABLE ROW LEVEL SECURITY;

--
-- Name: expedition_reviews expedition_reviews_vay; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY expedition_reviews_vay ON public.expedition_reviews USING (public.is_vay()) WITH CHECK (public.is_vay());


--
-- Name: expeditions; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.expeditions ENABLE ROW LEVEL SECURITY;

--
-- Name: expeditions expeditions_delete; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY expeditions_delete ON public.expeditions FOR DELETE USING (public.is_vay());


--
-- Name: expeditions expeditions_insert; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY expeditions_insert ON public.expeditions FOR INSERT WITH CHECK (public.is_vay());


--
-- Name: expeditions expeditions_select; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY expeditions_select ON public.expeditions FOR SELECT USING ((public.is_vay() OR (partner_id = public.my_partner_id())));


--
-- Name: expeditions expeditions_update; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY expeditions_update ON public.expeditions FOR UPDATE USING (public.is_vay()) WITH CHECK (public.is_vay());


--
-- Name: partners; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.partners ENABLE ROW LEVEL SECURITY;

--
-- Name: partners partners_select; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY partners_select ON public.partners FOR SELECT USING ((public.is_vay() OR (id = public.my_partner_id())));


--
-- Name: partners partners_write; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY partners_write ON public.partners USING (public.is_vay()) WITH CHECK (public.is_vay());


--
-- Name: profiles; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.profiles ENABLE ROW LEVEL SECURITY;

--
-- Name: profiles profiles_select; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY profiles_select ON public.profiles FOR SELECT USING (((id = auth.uid()) OR public.is_vay()));


--
-- Name: profiles profiles_write; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY profiles_write ON public.profiles FOR UPDATE USING (public.is_vay()) WITH CHECK (public.is_vay());


--
-- Name: sync_runs; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.sync_runs ENABLE ROW LEVEL SECURITY;

--
-- Name: sync_runs sync_runs_vay; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY sync_runs_vay ON public.sync_runs USING (public.is_vay()) WITH CHECK (public.is_vay());


--
-- PostgreSQL database dump complete
--

\unrestrict fwYZpbqzBEdlALZbD1ZaejjcTv1rUkpsUBvbziTDDEH4ob0sVevtq68cRYiS69w

