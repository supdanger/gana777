-- Totales del mes operativo: cargas acreditadas sin bonos, y retiros ya pagados.
begin;
set local lock_timeout = '3s';
set local statement_timeout = '15s';

create index if not exists deposit_credits_credited_at_idx
  on public.deposit_credits (credited_at);

create index if not exists withdrawal_parts_paid_month_idx
  on public.withdrawal_parts (paid_at)
  where paid_at is not null;

create function public.operational_month_totals()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_start timestamptz := date_trunc('month', now() at time zone 'America/Asuncion') at time zone 'America/Asuncion';
  v_loaded numeric;
  v_withdrawals numeric;
begin
  if auth.uid() is null or auth.role() is distinct from 'authenticated' or not public.has_admin_permission('home') then
    raise exception using errcode = '42501', message = 'No tenés permiso para ver el resumen operativo.';
  end if;
  -- amount es el importe de la carga. bonus_amount queda fuera a propósito.
  select coalesce(sum(r.amount), 0) into v_loaded
  from public.deposit_credits dc
  join public.requests r on r.id = dc.request_id
  where r.kind = 'deposit'
    and r.status = 'approved'
    and dc.credited_at >= v_start
    and dc.credited_at < v_start + interval '1 month';
  select coalesce(sum(p.amount), 0) into v_withdrawals
  from public.withdrawal_parts p
  where p.paid_at >= v_start
    and p.paid_at < v_start + interval '1 month';
  return jsonb_build_object('loaded', v_loaded, 'withdrawals', v_withdrawals);
end;
$$;
revoke all on function public.operational_month_totals() from public, anon, authenticated;
grant execute on function public.operational_month_totals() to authenticated;

commit;
