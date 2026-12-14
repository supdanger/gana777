begin;
set local lock_timeout = '3s';
set local statement_timeout = '15s';

create index if not exists referral_rewards_credited_at_idx
  on public.referral_rewards (credited_at) where status = 'credited';

create index if not exists wheel_spins_credited_at_idx
  on public.wheel_spins (credited_at) where status = 'credited';

create or replace function public.operational_month_totals()
returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare
  v_month timestamp := date_trunc('month', now() at time zone 'America/Asuncion');
  v_start timestamptz := v_month at time zone 'America/Asuncion';
  v_end timestamptz := (v_month + interval '1 month') at time zone 'America/Asuncion';
  v_loaded numeric;
  v_withdrawals numeric;
  v_bonuses numeric;
begin
  if auth.uid() is null or auth.role() is distinct from 'authenticated' or not public.has_admin_permission('home') then
    raise exception using errcode = '42501', message = 'No tenés permiso para ver el resumen operativo.';
  end if;

  select coalesce(sum(r.amount), 0), coalesce(sum(case
    when r.bonus_reward_type = 'free_spins' then 0
    when r.bonus_percent > 0 then round(r.amount * r.bonus_percent / 100, 2)
    else r.bonus_amount
  end), 0) into v_loaded, v_bonuses
  from public.deposit_credits dc
  join public.requests r on r.id = dc.request_id
  where r.kind = 'deposit' and r.status = 'approved'
    and dc.credited_at >= v_start and dc.credited_at < v_end;

  select v_bonuses + coalesce(sum(reward.amount), 0) into v_bonuses
  from (
    select r.amount from public.referral_rewards r
    where r.status = 'credited' and r.credited_at >= v_start and r.credited_at < v_end
    union all
    select s.amount from public.wheel_spins s
    where s.status = 'credited' and s.credited_at >= v_start and s.credited_at < v_end
  ) reward;

  select coalesce(sum(p.amount), 0) into v_withdrawals
  from public.withdrawal_parts p
  where p.paid_at >= v_start and p.paid_at < v_end;

  return jsonb_build_object('loaded', v_loaded, 'withdrawals', v_withdrawals, 'bonuses', v_bonuses);
end;
$$;

commit;
