begin;
set local lock_timeout = '3s';

create index if not exists requests_wheel_weekly_overview_idx
  on public.requests (approved_at, user_id) include (amount, created_at)
  where kind = 'deposit' and status = 'approved';
create index if not exists wheel_spins_weekly_overview_idx
  on public.wheel_spins (created_at, user_id);

create function public.admin_wheel_overview(p_page integer default 0, p_status text default 'all', p_search text default '')
returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  v_now timestamptz := statement_timestamp();
  v_start timestamptz := app_private.wheel_week_start(v_now);
  v_enabled boolean := coalesce((select s.wheel_enabled from public.app_settings s where s.id), false)
    and coalesce(jsonb_array_length(public.wheel_layout()), 0) > 0;
begin
  if auth.uid() is null or auth.role() is distinct from 'authenticated'
     or not public.has_admin_permission('home') or not public.has_admin_permission('wheel') then
    raise exception using errcode = '42501', message = 'No tenés permiso para ver el resumen de la ruleta.';
  end if;
  if p_page is null or p_page < 0 or p_page > 100000 or p_status is null
     or p_status not in ('all','progress','waiting_load','ready','cooldown','off') then
    raise exception using errcode = '22023', message = 'Filtro de ruleta no válido.';
  end if;

  return (
    with deposits as materialized (
      select r.user_id, r.amount, r.created_at, r.approved_at,
        sum(r.amount) over (partition by r.user_id order by r.approved_at) as accumulated
      from public.requests r
      where r.kind = 'deposit' and r.status = 'approved'
        and r.approved_at between v_start and v_now
    ), totals as (
      select user_id, sum(amount) as approved,
        min(approved_at) filter (where accumulated >= 150000) as goal_at,
        max(created_at) filter (where created_at <= approved_at) as last_valid_load
      from deposits group by user_id
    ), spins as (
      select user_id, max(created_at) as last_spin_at, count(*) as spin_count,
        sum(amount) as prizes_won,
        count(*) filter (where status = 'credited') as credited_count,
        coalesce(sum(amount) filter (where status = 'credited'), 0) as credited_amount
      from public.wheel_spins where created_at between v_start and v_now group by user_id
    ), players as (
      select coalesce(t.user_id, s.user_id) as user_id,
        coalesce(t.approved, 0) as approved, t.goal_at, t.last_valid_load,
        s.last_spin_at, coalesce(s.spin_count, 0) as spin_count,
        coalesce(s.prizes_won, 0) as prizes_won,
        coalesce(s.credited_count, 0) as credited_count,
        coalesce(s.credited_amount, 0) as credited_amount,
        coalesce(t.approved >= 150000 and t.last_valid_load >= t.goal_at + interval '12 hours', false) as activated
      from totals t full join spins s using (user_id)
    ), classified as materialized (
      select p.*, case
        when p.approved < 150000 then 'progress'
        when not p.activated then 'waiting_load'
        when not v_enabled then 'off'
        when p.last_spin_at + interval '24 hours' > v_now then 'cooldown'
        when p.last_spin_at is not null and p.last_valid_load < p.last_spin_at + interval '12 hours' then 'waiting_load'
        else 'ready'
      end as status,
      case when p.last_spin_at + interval '24 hours' > v_now then p.last_spin_at + interval '24 hours' end as next_spin_at,
      coalesce(nullif(btrim(u.username), ''), nullif(btrim(u.display_name), ''), 'Jugador') as user_name
      from players p left join public.user_profiles u on u.user_id = p.user_id
      where not public.is_panel_user(p.user_id)
    ), filtered as materialized (
      select * from classified c
      where (p_status = 'all' or c.status = p_status)
        and (coalesce(p_search, '') = '' or strpos(lower(c.user_name), lower(left(p_search, 80))) > 0)
    ), page as (
      select * from filtered order by approved desc, user_id limit 20 offset p_page * 20
    ), details as (
      select p.*, last_load.created_at as last_load_at, last_load.approved_at as last_load_approved_at,
        last_load.status as last_load_status
      from page p left join lateral (
        select r.created_at, r.approved_at, r.status from public.requests r
        where r.user_id = p.user_id and r.kind = 'deposit' and r.created_at <= v_now
        order by r.created_at desc, r.id desc limit 1
      ) last_load on true
    )
    select jsonb_build_object(
      'week_start', v_start, 'as_of', v_now, 'enabled', v_enabled,
      'summary', (select jsonb_build_object(
        'activated', count(*) filter (where activated),
        'ready', count(*) filter (where status = 'ready'),
        'cooldown', count(*) filter (where status = 'cooldown'),
        'waiting_load', count(*) filter (where status = 'waiting_load'),
        'progress', count(*) filter (where status = 'progress'),
        'off', count(*) filter (where status = 'off'),
        'played', count(*) filter (where spin_count > 0),
        'spins', coalesce(sum(spin_count), 0),
        'credited_players', count(*) filter (where credited_count > 0),
        'credited_count', coalesce(sum(credited_count), 0),
        'credited_amount', coalesce(sum(credited_amount), 0)
      ) from classified),
      'total', (select count(*) from filtered),
      'players', coalesce((select jsonb_agg(to_jsonb(d) order by d.approved desc, d.user_id) from details d), '[]'::jsonb)
    )
  );
end;
$$;
revoke all on function public.admin_wheel_overview(integer, text, text) from public, anon, authenticated;
grant execute on function public.admin_wheel_overview(integer, text, text) to authenticated;
commit;
