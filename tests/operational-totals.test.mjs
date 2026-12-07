import { test } from 'node:test';
import assert from 'node:assert/strict';
import { operationalMonthStart, readOperationalMonthTotals, summarizeOperationalMonth } from '../src/operational-totals.ts';

const now = new Date('2026-12-07T15:00:00Z');

test('el mes operativo empieza a la medianoche de Paraguay', () => {
  assert.equal(operationalMonthStart(now).toISOString(), '2026-12-01T03:00:00.000Z');
});

test('el cargado del mes suma solo el importe acreditado y deja afuera el bono', () => {
  const totals = summarizeOperationalMonth([
    { status: 'approved', amount: 10000, approvedAt: '2026-12-02T15:00:00Z' },
    { status: 'approved', amount: 40000, approvedAt: '2026-12-03T15:00:00Z' },
    { status: 'approved', amount: 8000, approvedAt: '2026-11-30T15:00:00Z' },
    { status: 'pending', amount: 5000, approvedAt: null },
    { status: 'rejected', amount: 9000, approvedAt: '2026-12-04T15:00:00Z' },
  ], [
    { amount: 7000, paidAt: '2026-12-05T15:00:00Z' },
    { amount: 3000, paidAt: null },
    { amount: 2000, paidAt: '2026-11-20T15:00:00Z' },
  ], now);
  assert.deepEqual(totals, { loaded: 50000, withdrawals: 7000 });
});

test('un cruce de medianoche en Paraguay no entra en el mes siguiente', () => {
  const totals = summarizeOperationalMonth([
    { status: 'approved', amount: 1000, approvedAt: '2026-12-01T02:59:00Z' },
    { status: 'approved', amount: 2000, approvedAt: '2026-12-01T03:00:00Z' },
  ], [], now);
  assert.equal(totals.loaded, 2000);
});

test('rechaza una respuesta que no trae los dos totales', () => {
  assert.equal(readOperationalMonthTotals([]), null);
  assert.equal(readOperationalMonthTotals({ loaded: 10 }), null);
  assert.deepEqual(readOperationalMonthTotals({ loaded: '1500.50', withdrawals: 20 }), { loaded: 1500.5, withdrawals: 20 });
});
