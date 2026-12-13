begin;
set local lock_timeout = '3s';

create function app_private.wheel_week_start(p_at timestamptz)
returns timestamptz
language sql stable set search_path = '' as $$
  select (
    date_trunc('week', (p_at at time zone 'America/Argentina/Buenos_Aires') + interval '1 day')
    - interval '1 day'
  ) at time zone 'America/Argentina/Buenos_Aires';
$$;
revoke all on function app_private.wheel_week_start(timestamptz) from public, anon, authenticated;

create function app_private.player_wheel_weekly_progress(p_at timestamptz)
returns jsonb
language sql stable set search_path = '' as $$
  select case
    when auth.uid() is not null and auth.role() = 'authenticated' and not public.is_panel_user(auth.uid())
    then jsonb_build_object(
      'approved', coalesce((
        select sum(r.amount)
        from public.requests r
        where r.user_id = auth.uid()
          and r.kind = 'deposit'
          and r.status = 'approved'
          and r.approved_at >= app_private.wheel_week_start(p_at)
          and r.approved_at <= p_at
      ), 0),
      'goal', 150000
    )
  end;
$$;
revoke all on function app_private.player_wheel_weekly_progress(timestamptz) from public, anon, authenticated;

create or replace function public.player_wheel_eligible()
returns boolean
language sql stable security definer set search_path = '' as $$
  select coalesce((progress->>'approved')::numeric >= (progress->>'goal')::numeric, false)
  from (select app_private.player_wheel_weekly_progress(statement_timestamp()) as progress) weekly;
$$;

create or replace function public.player_wheel_progress()
returns jsonb
language sql stable security definer set search_path = '' as $$
  select case when (select s.wheel_enabled from public.app_settings s where s.id)
    then app_private.player_wheel_weekly_progress(statement_timestamp())
  end;
$$;

drop function app_private.player_wheel_weekly_progress();

create function app_private.player_wheel_spin_gate(p_at timestamptz)
returns table (message text, error_code text, next_spin_at timestamptz)
language plpgsql stable set search_path = '' as $$
declare
  v_user uuid := auth.uid();
  v_last timestamptz;
  v_progress jsonb;
begin
  if public.is_panel_user(v_user) then
    message := 'La ruleta es solo para jugadores.';
    error_code := '42501';
  elsif not coalesce((select s.wheel_enabled from public.app_settings s where s.id), false) then
    message := 'La ruleta está apagada.';
    error_code := '22023';
  else
    v_progress := app_private.player_wheel_weekly_progress(p_at);
    if (v_progress->>'approved')::numeric < (v_progress->>'goal')::numeric then
      message := 'La ruleta se habilita al cargar 150.000 fichas en la semana, sin contar bonos. El acumulado se reinicia cada domingo.';
      error_code := '42501';
    else
      select s.created_at into v_last
      from public.wheel_spins s
      where s.user_id = v_user
        and s.created_at >= app_private.wheel_week_start(p_at)
        and s.created_at <= p_at
      order by s.created_at desc limit 1;

      if v_last + interval '24 hours' > p_at then
        next_spin_at := v_last + interval '24 hours';
      elsif v_last is not null and not exists (
        select 1 from public.requests r
        where r.user_id = v_user
          and r.kind = 'deposit'
          and r.status = 'approved'
          and r.approved_at >= v_last + interval '12 hours'
          and r.approved_at <= p_at
          and r.created_at >= v_last + interval '12 hours'
          and r.created_at <= r.approved_at
      ) then
        message := 'Para volver a girar, necesitás una carga aprobada que hayas hecho al menos 12 horas después de tu último giro.';
        error_code := '22023';
      end if;
    end if;
  end if;
  return next;
end;
$$;
revoke all on function app_private.player_wheel_spin_gate(timestamptz) from public, anon, authenticated;

create or replace function public.spin_wheel()
returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare
  v_user uuid := auth.uid();
  v_now timestamptz;
  v_gate record;
  v_cycle public.wheel_cycles%rowtype;
  v_layout jsonb;
  v_sequence numeric[];
  v_amount numeric;
  v_spin_id uuid;
begin
  if v_user is null or auth.role() is distinct from 'authenticated' then
    raise exception using errcode = '42501', message = 'Tenés que ingresar para girar.';
  end if;
  perform pg_advisory_xact_lock(hashtextextended(v_user::text, 60));
  -- Todos los giros usan la misma configuración confirmada. Guardar premios usa
  -- el bloqueo exclusivo con la misma clave; los jugadores comparten la lectura.
  perform pg_advisory_xact_lock_shared(hashtextextended('gana777-wheel-prizes', 60));
  v_now := clock_timestamp();
  select * into v_gate from app_private.player_wheel_spin_gate(v_now);
  if v_gate.message is not null then
    raise exception using errcode = v_gate.error_code, message = v_gate.message;
  end if;
  if v_gate.next_spin_at is not null then
    raise exception using errcode = '22023', message = 'Ya giraste. El próximo giro se habilita 24 horas después.';
  end if;
  v_layout := public.wheel_layout();
  if jsonb_array_length(v_layout) < 1 then
    raise exception using errcode = '22023', message = 'La ruleta no tiene premios activos.';
  end if;

  select * into v_cycle from public.wheel_cycles
    where user_id = v_user and retired_at is null and cursor < cardinality(sequence) for update;
  -- El orden de los sectores solo cambia cómo se dibuja la ruleta.
  if found and (
    select jsonb_agg(jsonb_build_array(prize->'amount', prize->'slots') order by (prize->>'amount')::numeric)
    from jsonb_array_elements(v_cycle.layout) as prize
  ) is distinct from (
    select jsonb_agg(jsonb_build_array(prize->'amount', prize->'slots') order by (prize->>'amount')::numeric)
    from jsonb_array_elements(v_layout) as prize
  ) then
    update public.wheel_cycles set retired_at = clock_timestamp() where id = v_cycle.id;
    v_cycle := null;
  end if;
  if v_cycle.id is null then
    v_sequence := public.wheel_sequence(v_layout);
    insert into public.wheel_cycles(user_id, sequence, layout, cursor)
      values (v_user, v_sequence, v_layout, 0) returning * into v_cycle;
  end if;
  v_amount := v_cycle.sequence[v_cycle.cursor + 1];
  insert into public.wheel_spins(user_id, cycle_id, amount, position, created_at)
    values (v_user, v_cycle.id, v_amount, v_cycle.cursor + 1, v_now) returning id into v_spin_id;
  update public.wheel_cycles set cursor = cursor + 1 where id = v_cycle.id;
  return jsonb_build_object('id', v_spin_id, 'amount', v_amount, 'prizes', v_layout);
end $$;

create or replace function public.wheel_state()
returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  v_user uuid := auth.uid();
  v_gate record;
  v_layout jsonb;
  v_spins jsonb;
begin
  if v_user is null or auth.role() is distinct from 'authenticated' then
    raise exception using errcode = '42501', message = 'Tenés que ingresar para girar.';
  end if;
  v_layout := public.wheel_layout();
  select * into v_gate from app_private.player_wheel_spin_gate(statement_timestamp());
  if v_gate.message is null and jsonb_array_length(v_layout) < 1 then
    v_gate.message := 'La ruleta no tiene premios activos.';
    v_gate.next_spin_at := null;
  end if;
  select coalesce(jsonb_agg(jsonb_build_object(
    'id', id, 'amount', amount, 'status', status, 'created_at', created_at, 'credited_at', credited_at
  ) order by created_at desc), '[]'::jsonb) into v_spins
  from (
    select id, amount, status, created_at, credited_at from public.wheel_spins
    where user_id = v_user order by created_at desc limit 8
  ) recent;
  return jsonb_build_object(
    'can_spin', v_gate.message is null and v_gate.next_spin_at is null,
    'next_spin_at', v_gate.next_spin_at,
    'message', v_gate.message,
    'prizes', v_layout,
    'spins', v_spins
  );
end $$;

commit;
