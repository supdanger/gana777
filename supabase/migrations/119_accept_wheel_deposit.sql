begin;
set local lock_timeout = '3s';

alter table app_private.wheel_deposit_claims add column credit_started_at timestamptz;
create trigger wheel_deposit_accept_live after update on app_private.wheel_deposit_claims
  referencing old table as old_changes new table as new_changes
  for each statement execute function public.emit_admin_change('deposit');

create or replace function app_private.wheel_deposit_row(p_spin_id uuid) returns jsonb
language sql stable set search_path = '' as $$
  select jsonb_build_object(
    'id', s.id, 'user_id', s.user_id, 'kind', 'deposit', 'source', 'wheel', 'amount', s.amount,
    'user_name', coalesce(nullif(p.username, ''), nullif(p.display_name, ''), 'Jugador'),
    'wheel_username', nullif(p.username, ''), 'credit_started_at', c.credit_started_at,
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

create or replace function public.operate_wheel_deposit(p_spin_id uuid, p_action text, p_token uuid default null) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare v_spin public.wheel_spins%rowtype;
begin
  if auth.uid() is null or auth.role() is distinct from 'authenticated' or not public.has_admin_permission('deposit') then
    raise exception using errcode = '42501', message = 'No tenés permiso para operar esta carga.';
  end if;
  if p_action is null or p_action not in ('take', 'accept', 'release', 'credit') then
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
  if p_action = 'accept' then
    if v_spin.status <> 'reserved' then raise exception 'La carga ya no está disponible.'; end if;
    update app_private.wheel_deposit_claims
      set credit_started_at = clock_timestamp()
      where spin_id = p_spin_id and credit_started_at is null;
    return app_private.wheel_deposit_row(p_spin_id);
  end if;
  if p_action = 'release' then
    if v_spin.status <> 'reserved' then raise exception 'La carga ya no está disponible.'; end if;
    delete from app_private.wheel_deposit_claims where spin_id = p_spin_id;
    update public.wheel_spins set status = 'pending', reserved_at = null, reserved_by = null where id = p_spin_id;
    return null;
  end if;
  return jsonb_build_object('notification_id', app_private.record_wheel_credit(v_spin), 'newly_credited', v_spin.status <> 'credited');
end $$;

commit;
