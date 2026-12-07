export const operationalTimeZone = 'America/Asuncion';

export type OperationalMonthTotals = { loaded: number; withdrawals: number };
export type OperationalDeposit = { status: string; amount: number; approvedAt: string | null };
export type OperationalWithdrawal = { amount: number; paidAt: string | null };

function zoneOffsetMinutes(timeZone: string, instant: Date) {
  const parts = new Intl.DateTimeFormat('en-US', {
    timeZone, hourCycle: 'h23', year: 'numeric', month: '2-digit', day: '2-digit',
    hour: '2-digit', minute: '2-digit', second: '2-digit',
  }).formatToParts(instant);
  const pick = (type: string) => Number(parts.find(part => part.type === type)?.value);
  const asUtc = Date.UTC(pick('year'), pick('month') - 1, pick('day'), pick('hour'), pick('minute'), pick('second'));
  return Math.round((asUtc - instant.getTime()) / 60000);
}

export function operationalMonthStart(now = new Date()) {
  const parts = new Intl.DateTimeFormat('en-US', { timeZone: operationalTimeZone, year: 'numeric', month: 'numeric' }).formatToParts(now);
  const year = Number(parts.find(part => part.type === 'year')?.value);
  const month = Number(parts.find(part => part.type === 'month')?.value);
  const utcMidnight = Date.UTC(year, month - 1, 1);
  const offset = zoneOffsetMinutes(operationalTimeZone, new Date(utcMidnight));
  return new Date(utcMidnight - offset * 60000);
}

export function operationalMonthLabel(now = new Date()) {
  const label = new Intl.DateTimeFormat('es-PY', { month: 'long', timeZone: operationalTimeZone }).format(now);
  return label.charAt(0).toUpperCase() + label.slice(1);
}

function inOperationalMonth(value: string | null, start: Date, end: Date) {
  if (!value) return false;
  const time = new Date(value).getTime();
  return Number.isFinite(time) && time >= start.getTime() && time < end.getTime();
}

export function summarizeOperationalMonth(deposits: readonly OperationalDeposit[], withdrawals: readonly OperationalWithdrawal[], now = new Date()): OperationalMonthTotals {
  const start = operationalMonthStart(now);
  const end = operationalMonthStart(new Date(start.getTime() + 32 * 24 * 60 * 60 * 1000));
  return {
    loaded: deposits.reduce((sum, row) => sum + (row.status === 'approved' && inOperationalMonth(row.approvedAt, start, end) ? Number(row.amount) || 0 : 0), 0),
    withdrawals: withdrawals.reduce((sum, row) => sum + (inOperationalMonth(row.paidAt, start, end) ? Number(row.amount) || 0 : 0), 0),
  };
}

export function readOperationalMonthTotals(data: unknown): OperationalMonthTotals | null {
  if (!data || typeof data !== 'object' || Array.isArray(data)) return null;
  const row = data as { loaded?: unknown; withdrawals?: unknown };
  const loaded = Number(row.loaded);
  const withdrawals = Number(row.withdrawals);
  if (!Number.isFinite(loaded) || !Number.isFinite(withdrawals)) return null;
  return { loaded, withdrawals };
}
