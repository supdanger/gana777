begin;
set local lock_timeout = '3s';

-- Los premios anteriores conservan su lugar en Ruleta. Los giros nuevos usan Cargas.
alter table public.wheel_spins add column in_deposit_queue boolean not null default false;
alter table public.wheel_spins alter column in_deposit_queue set default true;
create index wheel_spins_deposit_queue on public.wheel_spins (created_at desc, id desc) where in_deposit_queue;

create table app_private.wheel_deposit_claims (
  spin_id uuid primary key references public.wheel_spins(id) on delete cascade,
  token uuid not null default gen_random_uuid()
);
revoke all on app_private.wheel_deposit_claims from public, anon, authenticated;

alter table public.telegram_alerts drop constraint telegram_alerts_event_type_check;
alter table public.telegram_alerts add constraint telegram_alerts_event_type_check
  check (event_type in ('deposit', 'withdrawal', 'shift_start', 'shift_end', 'wheel_prize'));

create function app_private.enqueue_wheel_prize_telegram() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  insert into public.telegram_alerts(event_key, route, event_type, payload)
    select 'wheel:' || new.id || ':deposits_all', r.route, 'wheel_prize',
      jsonb_build_object('spin_id', new.id, 'amount', new.amount,
        'user_name', coalesce(nullif(p.username, ''), nullif(p.display_name, ''), 'Jugador'))
    from public.telegram_routes r
    left join public.user_profiles p on p.user_id = new.user_id
    where r.route = 'deposits_all' and r.enabled and r.chat_id is not null
    on conflict (event_key) do nothing;
  return new;
end $$;
revoke all on function app_private.enqueue_wheel_prize_telegram() from public, anon, authenticated;
create trigger enqueue_wheel_prize_telegram after insert on public.wheel_spins
  for each row when (new.in_deposit_queue) execute function app_private.enqueue_wheel_prize_telegram();

create trigger wheel_deposit_live_insert after insert on public.wheel_spins
  referencing new table as new_changes for each statement execute function public.emit_admin_change('deposit');
create trigger wheel_deposit_live_update after update on public.wheel_spins
  referencing old table as old_changes new table as new_changes for each statement execute function public.emit_admin_change('deposit');

create function app_private.wheel_deposit_row(p_spin_id uuid) returns jsonb
language sql stable set search_path = '' as $$
  select jsonb_build_object(
    'id', s.id, 'user_id', s.user_id, 'kind', 'deposit', 'source', 'wheel', 'amount', s.amount,
    'user_name', coalesce(nullif(p.username, ''), nullif(p.display_name, ''), 'Jugador'),
    'created_at', s.created_at, 'status', case when s.status = 'credited' then 'approved' else 'pending' end,
    'credited_at', s.credited_at, 'bonus_percent', 0, 'bonus_amount', 0,
    'claimed_by', s.reserved_by, 'claimed_name', app_private.deposit_actor_name(s.reserved_by),
    'claimed_at', s.reserved_at, 'claim_token', c.token, 'wheel_notification_id', n.id
  )
  from public.wheel_spins s
  left join public.user_profiles p on p.user_id = s.user_id
  left join app_private.wheel_deposit_claims c on c.spin_id = s.id
  left join public.user_notifications n on n.wheel_spin_id = s.id and n.kind = 'wheel_credited'
  where s.id = p_spin_id and s.in_deposit_queue;
$$;
revoke all on function app_private.wheel_deposit_row(uuid) from public, anon, authenticated;

create function public.count_pending_deposit_work() returns bigint
language plpgsql stable security definer set search_path = '' as $$
begin
  if auth.uid() is null or not public.has_admin_permission('deposit') then
    raise exception using errcode = '42501', message = 'No tenés permiso para operar esta carga.';
  end if;
  return (select count(*) from public.requests where kind = 'deposit' and status = 'pending')
    + (select count(*) from public.wheel_spins where in_deposit_queue and status in ('pending', 'reserved'));
end $$;
revoke all on function public.count_pending_deposit_work() from public, anon, authenticated;
grant execute on function public.count_pending_deposit_work() to authenticated;

create or replace function public.list_deposit_queue(p_filter text default 'available', p_page integer default 0)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_result jsonb;
begin
  if auth.uid() is null or not public.has_admin_permission('deposit') then
    raise exception using errcode = '42501', message = 'No tenés permiso para operar esta carga.';
  end if;
  if p_filter is null or p_filter not in ('available','mine','all') or p_page is null or p_page < 0 or p_page > 100000 then
    raise exception 'Filtro de cargas inválido.';
  end if;
  with entries as not materialized (
    select r.id, r.created_at, false as wheel
    from public.requests r
    left join public.deposit_claims c on c.request_id = r.id
    where r.kind = 'deposit'
      and not exists (select 1 from public.deposit_queue_archives a where a.request_id = r.id)
      and (
        (p_filter = 'all' and r.status in ('pending','approved','rejected'))
        or (p_filter <> 'all' and r.status = 'pending'
          and not exists (select 1 from public.deposit_credits d where d.request_id = r.id)
          and ((p_filter = 'mine' and c.claimed_by = auth.uid())
            or (p_filter = 'available' and c.claimed_by is null)))
      )
    union all
    select s.id, s.created_at, true
    from public.wheel_spins s
    where s.in_deposit_queue and (p_filter = 'all'
      or (p_filter = 'available' and s.status = 'pending')
      or (p_filter = 'mine' and s.status = 'reserved' and s.reserved_by = auth.uid()))
  ), page as (
    select * from entries order by created_at desc, id desc, wheel limit 30 offset (p_page * 30)
  )
  select jsonb_build_object('total', (select count(*) from entries),
    'pending_count', public.count_pending_deposit_work(),
    'rows', coalesce((select jsonb_agg(case when page.wheel then app_private.wheel_deposit_row(page.id)
      else app_private.deposit_queue_row(page.id) end order by page.created_at desc, page.id desc, page.wheel)
      from page), '[]'::jsonb))
  into v_result;
  return v_result;
end $$;

-- Reutilizado por los flujos de Ruleta y Cargas después de validar la toma con la fila bloqueada.
create function app_private.record_wheel_credit(p_spin public.wheel_spins) returns uuid
language plpgsql set search_path = '' as $$
declare v_notification uuid; v_money text;
begin
  if p_spin.status <> 'credited' then
    if p_spin.in_deposit_queue then
      -- Serializa la acreditación con el cierre del turno de bonos.
      perform id from public.bonus_counter_shifts where ended_at is null for update;
    end if;
    update public.wheel_spins set status = 'credited', credited_at = clock_timestamp(), credited_by = auth.uid() where id = p_spin.id;
    v_money := '$' || replace(to_char(p_spin.amount, 'FM999,999,999,990'), ',', '.');
    insert into public.user_notifications(user_id, kind, title, body, wheel_spin_id)
      values(p_spin.user_id, 'wheel_credited', 'Premio de la ruleta acreditado', 'Ya acreditamos ' || v_money || ' de la ruleta.', p_spin.id)
      on conflict (wheel_spin_id) where kind = 'wheel_credited' do nothing
      returning id into v_notification;
  end if;
  if v_notification is null then
    select id into v_notification from public.user_notifications where wheel_spin_id = p_spin.id and kind = 'wheel_credited';
  end if;
  return v_notification;
end $$;
revoke all on function app_private.record_wheel_credit(public.wheel_spins) from public, anon, authenticated;

create function public.operate_wheel_deposit(p_spin_id uuid, p_action text, p_token uuid default null) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare v_spin public.wheel_spins%rowtype;
begin
  if auth.uid() is null or auth.role() is distinct from 'authenticated' or not public.has_admin_permission('deposit') then
    raise exception using errcode = '42501', message = 'No tenés permiso para operar esta carga.';
  end if;
  if p_action is null or p_action not in ('take', 'release', 'credit') then
    raise exception using errcode = '22023', message = 'Acción de premio no válida.';
  end if;
  select * into v_spin from public.wheel_spins where id = p_spin_id and in_deposit_queue for update;
  if not found then raise exception 'La carga ya no está disponible.'; end if;
  if p_action = 'take' then
    if v_spin.status = 'credited' then raise exception 'La carga ya no está disponible.'; end if;
    if v_spin.status = 'reserved' and v_spin.reserved_by <> auth.uid() then
      raise exception 'La carga ya fue tomada por otro compañero. Actualizá la bandeja.';
    end if;
    if v_spin.status = 'pending' then
      insert into app_private.wheel_deposit_claims(spin_id) values (p_spin_id);
      update public.wheel_spins set status = 'reserved', reserved_at = now(), reserved_by = auth.uid() where id = p_spin_id;
    end if;
    return app_private.wheel_deposit_row(p_spin_id);
  end if;
  if v_spin.reserved_by is distinct from auth.uid() or not exists (
    select 1 from app_private.wheel_deposit_claims where spin_id = p_spin_id and token = p_token
  ) then
    raise exception 'La asignación de esta carga cambió. Volvé a abrirla.';
  end if;
  if p_action = 'release' then
    if v_spin.status <> 'reserved' then raise exception 'La carga ya no está disponible.'; end if;
    delete from app_private.wheel_deposit_claims where spin_id = p_spin_id;
    update public.wheel_spins set status = 'pending', reserved_at = null, reserved_by = null where id = p_spin_id;
    return null;
  end if;
  return jsonb_build_object('notification_id', app_private.record_wheel_credit(v_spin), 'newly_credited', v_spin.status <> 'credited');
end $$;
revoke all on function public.operate_wheel_deposit(uuid, text, uuid) from public, anon, authenticated;
grant execute on function public.operate_wheel_deposit(uuid, text, uuid) to authenticated;

create or replace function public.credit_wheel_spin(p_spin_id uuid) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare v_spin public.wheel_spins%rowtype;
begin
  if not public.wheel_can_manage() then
    raise exception using errcode = '42501', message = 'No tenés permiso para acreditar premios de la ruleta.';
  end if;
  select * into v_spin from public.wheel_spins where id = p_spin_id and not in_deposit_queue for update;
  if not found then raise exception using errcode = '22023', message = 'El premio ya no existe.'; end if;
  if v_spin.status <> 'credited' and (v_spin.status <> 'reserved' or v_spin.reserved_by <> auth.uid()) then
    raise exception using errcode = '22023', message = 'Tomá el premio antes de acreditar. Si está reservado, debe confirmarlo el mismo operador.';
  end if;
  return jsonb_build_object('id', v_spin.id, 'notification_id', app_private.record_wheel_credit(v_spin));
end $$;

do $$
declare signature regprocedure; definition text;
  claim_lookup text := 'where id = p_spin_id for update';
  pending_filter text := 'p_status = ''pending'' and s.status in (''pending'', ''reserved'')';
begin
  foreach signature in array array['public.reserve_wheel_spin(uuid)'::regprocedure, 'public.release_wheel_spin(uuid)'::regprocedure] loop
    definition := pg_get_functiondef(signature);
    if strpos(definition, claim_lookup) = 0 then raise exception 'No se pudo separar el flujo de %', signature; end if;
    execute replace(definition, claim_lookup, 'where id = p_spin_id and not in_deposit_queue for update');
  end loop;
  definition := pg_get_functiondef('public.list_wheel_spins(text,integer)'::regprocedure);
  if strpos(definition, pending_filter) = 0 then raise exception 'No se pudo separar la cola de Ruleta.'; end if;
  execute replace(definition, pending_filter, pending_filter || ' and not s.in_deposit_queue');
end $$;

commit;
