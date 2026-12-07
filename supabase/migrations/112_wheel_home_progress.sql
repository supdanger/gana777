begin;

create function app_private.player_wheel_weekly_progress()
returns jsonb
language sql stable set search_path = '' as $$
  with current_week as (
    select (
      date_trunc('week', (now() at time zone 'America/Argentina/Buenos_Aires') + interval '1 day')
      - interval '1 day'
    ) at time zone 'America/Argentina/Buenos_Aires' as starts_at
  )
  select case
    when auth.uid() is not null and auth.role() = 'authenticated' and not public.is_panel_user(auth.uid())
    then jsonb_build_object(
      'approved', coalesce((
        select sum(r.amount)
        from public.requests r
        where r.user_id = auth.uid()
          and r.kind = 'deposit'
          and r.status = 'approved'
          and r.approved_at >= current_week.starts_at
          and r.approved_at <= now()
      ), 0),
      'goal', 100000
    )
  end
  from current_week;
$$;
revoke all on function app_private.player_wheel_weekly_progress() from public, anon, authenticated;

create or replace function public.player_wheel_eligible()
returns boolean
language sql stable security definer set search_path = '' as $$
  select coalesce((progress->>'approved')::numeric >= (progress->>'goal')::numeric, false)
  from (select app_private.player_wheel_weekly_progress() as progress) weekly;
$$;

create function public.player_wheel_progress()
returns jsonb
language sql stable security definer set search_path = '' as $$
  select case when (select s.wheel_enabled from public.app_settings s where s.id)
    then app_private.player_wheel_weekly_progress()
  end;
$$;
revoke all on function public.player_wheel_progress() from public, anon, authenticated;
grant execute on function public.player_wheel_progress() to authenticated;

commit;
