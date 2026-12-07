-- Suma premios acreditados como bono del turno, sin incrementar las cargas.
begin;

create index wheel_spins_bonus_shift on public.wheel_spins(credited_at) include (amount)
  where in_deposit_queue and status = 'credited';

create or replace function public.bonus_counter_shift_summary(p_started_at timestamptz, p_ended_at timestamptz)
returns jsonb
language sql stable security definer set search_path = '' as $$
  with grouped as (
    select
      coalesce(r.bonus_id::text, 'none') as bonus_key,
      case when r.bonus_id is null then 'Sin bono'
        else coalesce(nullif(max(p.title), ''), nullif(max(r.bonus_reward_label), ''), 'Bono') end as title,
      r.bonus_reward_type as reward_type,
      r.bonus_reward_label as reward_label,
      count(*)::integer as loads,
      case when r.bonus_reward_type = 'free_spins' then 0::numeric
        when r.bonus_percent > 0 then sum(round(r.amount * r.bonus_percent / 100, 2))
        else count(*) * r.bonus_amount end as bonus_total,
      count(*) filter (where r.bonus_reward_type = 'free_spins')::integer as free_spins
    from public.requests r
    left join public.promotions p on p.id = r.bonus_id
    where r.kind = 'deposit' and r.status = 'approved'
      and r.approved_at >= p_started_at and r.approved_at < p_ended_at
    group by r.bonus_id, r.bonus_percent, r.bonus_amount, r.bonus_reward_type, r.bonus_reward_label
    union all
    select 'wheel', 'Premios de Ruleta', 'cash', '', count(*)::integer, sum(s.amount), 0
    from public.wheel_spins s
    where s.in_deposit_queue and s.status = 'credited'
      and s.credited_at >= p_started_at and s.credited_at < p_ended_at
    having count(*) > 0
  ), totals as (
    select coalesce(sum(loads) filter (where bonus_key <> 'wheel'), 0)::integer as total_loads,
      coalesce(sum(loads) filter (where bonus_key = 'none'), 0)::integer as without_bonus,
      coalesce(sum(bonus_total), 0)::numeric as total_bonus,
      coalesce(sum(free_spins), 0)::integer as total_free_spins
    from grouped
  )
  select jsonb_build_object(
    'counters', coalesce((select jsonb_agg(jsonb_build_object(
      'key', bonus_key || ':' || reward_type || ':' || coalesce(reward_label, ''),
      'title', title,
      'loads', loads,
      'bonusTotal', bonus_total,
      'rewardType', reward_type,
      'rewardLabel', reward_label,
      'freeSpins', free_spins
    ) order by loads desc, title) from grouped), '[]'::jsonb),
    'totalLoads', totals.total_loads,
    'withoutBonus', totals.without_bonus,
    'totalBonusGranted', totals.total_bonus,
    'freeSpinsGranted', totals.total_free_spins
  ) from totals;
$$;
revoke all on function public.bonus_counter_shift_summary(timestamptz,timestamptz) from public, anon, authenticated;

commit;
