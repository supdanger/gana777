begin;
set local lock_timeout = '3s';

create or replace function app_private.player_wheel_weekly_progress(p_at timestamptz)
returns jsonb
language sql stable set search_path = '' as $$
  with deposits as (
    select r.amount, r.created_at, r.approved_at,
      sum(r.amount) over (order by r.approved_at) as accumulated
    from public.requests r
    where r.user_id = auth.uid()
      and r.kind = 'deposit'
      and r.status = 'approved'
      and r.approved_at >= app_private.wheel_week_start(p_at)
      and r.approved_at <= p_at
  ), totals as (
    select coalesce(sum(amount), 0) as approved,
      min(approved_at) filter (where accumulated >= 150000) as goal_at
    from deposits
  )
  select case
    when auth.uid() is not null and auth.role() = 'authenticated' and not public.is_panel_user(auth.uid())
    then jsonb_build_object(
      'approved', totals.approved,
      'goal', 150000,
      'activated', totals.approved >= 150000 and exists (
        select 1 from deposits d
        where d.created_at >= totals.goal_at + interval '12 hours'
          and d.created_at <= d.approved_at
      )
    )
  end
  from totals;
$$;

create or replace function public.player_wheel_eligible()
returns boolean
language sql stable security definer set search_path = '' as $$
  select coalesce((app_private.player_wheel_weekly_progress(statement_timestamp())->>'activated')::boolean, false);
$$;

create or replace function app_private.player_wheel_spin_gate(p_at timestamptz)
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
    if coalesce((v_progress->>'approved')::numeric, 0) < 150000 then
      message := 'La ruleta se habilita al cargar 150.000 fichas en la semana, sin contar bonos. El acumulado se reinicia cada domingo.';
      error_code := '42501';
    elsif not coalesce((v_progress->>'activated')::boolean, false) then
      message := 'Para habilitar la ruleta, necesitás una carga aprobada que hayas hecho al menos 12 horas después de alcanzar las 150.000 fichas.';
      error_code := '22023';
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

commit;
