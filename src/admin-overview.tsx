import { useEffect, useState, type ReactNode } from 'react';
import { ArrowDownToLine, ArrowUpFromLine, ArrowUpRight, MessagesSquare, UserRound } from 'lucide-react';
import monthLoadsPanda from './assets/panda-inicio-navideno.webp';
import monthWithdrawPanda from './assets/panda-retiros-verano-v2.webp';
import { useAdminRefreshVersion } from './admin-refresh';
import { money, supabase } from './lib';
import { operationalMonthLabel, readOperationalMonthTotals, summarizeOperationalMonth, type OperationalMonthTotals } from './operational-totals';
import { canOpenAdminPage, type StaffPermissions } from './staff';
import type { Page } from './user-shell';

type Counts = { deposit: number; withdrawal: number; chat: number; externalChat: number; access: number };
type PreviewRow = { kind: 'deposit' | 'withdrawal'; status: string; amount: number; approved_at: string | null };
type PreviewPart = { amount: number; paid_at: string | null };
const emptyPreviewRequests: readonly PreviewRow[] = [];
const emptyPreviewParts: readonly PreviewPart[] = [];
const snowflakes = [
  { left: '3%', size: 2, opacity: 0.45, duration: '6.4s', delay: '-1.1s', drift: '10px' },
  { left: '9%', size: 3, opacity: 0.7, duration: '4.8s', delay: '-3.2s', drift: '-8px' },
  { left: '16%', size: 2, opacity: 0.4, duration: '7.2s', delay: '-0.4s', drift: '14px' },
  { left: '22%', size: 4, opacity: 0.8, duration: '5.5s', delay: '-2.6s', drift: '-6px' },
  { left: '29%', size: 2, opacity: 0.5, duration: '6.8s', delay: '-5.1s', drift: '8px' },
  { left: '36%', size: 3, opacity: 0.65, duration: '4.2s', delay: '-1.8s', drift: '-12px' },
  { left: '43%', size: 2, opacity: 0.35, duration: '7.6s', delay: '-4.4s', drift: '6px' },
  { left: '51%', size: 3, opacity: 0.75, duration: '5.1s', delay: '-0.7s', drift: '-10px' },
  { left: '58%', size: 2, opacity: 0.5, duration: '6.1s', delay: '-3.6s', drift: '12px' },
  { left: '65%', size: 4, opacity: 0.6, duration: '4.6s', delay: '-2.1s', drift: '-4px' },
  { left: '72%', size: 2, opacity: 0.4, duration: '7.4s', delay: '-5.8s', drift: '9px' },
  { left: '79%', size: 3, opacity: 0.7, duration: '5.8s', delay: '-1.4s', drift: '-14px' },
  { left: '86%', size: 2, opacity: 0.45, duration: '6.6s', delay: '-4.0s', drift: '7px' },
  { left: '93%', size: 3, opacity: 0.8, duration: '4.4s', delay: '-2.9s', drift: '-8px' },
];
export function AdminOverview({ counts, permissions, superAdmin, navigate, note, bonuses, leaderboard, demo = false, previewRequests = emptyPreviewRequests, previewParts = emptyPreviewParts }: {
  counts: Counts; permissions: StaffPermissions; superAdmin: boolean;
  navigate: (page: Page) => void; note: ReactNode; bonuses: ReactNode; leaderboard: ReactNode;
  demo?: boolean; previewRequests?: readonly PreviewRow[]; previewParts?: readonly PreviewPart[];
}) {
  const can = (page: Page) => canOpenAdminPage(page, permissions, superAdmin);
  const refreshVersion = useAdminRefreshVersion();
  const [monthTotals, setMonthTotals] = useState<OperationalMonthTotals | null>(null);
  const [monthState, setMonthState] = useState<'loading' | 'ready' | 'missing' | 'error'>(demo ? 'ready' : 'loading');
  useEffect(() => {
    if (demo) {
      setMonthTotals(summarizeOperationalMonth(
        previewRequests.filter(row => row.kind === 'deposit').map(row => ({ status: row.status, amount: row.amount, approvedAt: row.approved_at })),
        previewParts.map(part => ({ amount: part.amount, paidAt: part.paid_at })),
      ));
      setMonthState('ready');
      return;
    }
    if (!supabase) { setMonthState('error'); return; }
    let alive = true;
    setMonthState('loading');
    void supabase.rpc('operational_month_totals').then(({ data, error }) => {
      if (!alive) return;
      if (error?.code === 'PGRST202' || error?.code === '42883') { setMonthTotals(null); setMonthState('missing'); return; }
      const parsed = readOperationalMonthTotals(data);
      if (error || !parsed) { setMonthTotals(null); setMonthState('error'); return; }
      setMonthTotals(parsed);
      setMonthState('ready');
    });
    return () => { alive = false; };
  }, [demo, previewParts, previewRequests, refreshVersion]);
  const cards = [
    { page: 'deposit' as Page, title: 'Cargas pendientes', value: counts.deposit, Icon: ArrowDownToLine, visible: can('deposit') },
    { page: 'withdrawal' as Page, title: 'Retiros pendientes', value: counts.withdrawal, Icon: ArrowUpFromLine, visible: can('withdrawal') },
    { page: (can('chat') ? 'chat' : 'external-chat') as Page, title: 'Consultas por responder', value: (can('chat') ? counts.chat : 0) + (can('external-chat') ? counts.externalChat : 0), Icon: MessagesSquare, visible: can('chat') || can('external-chat') },
    { page: 'access-requests' as Page, title: 'Accesos solicitados', value: counts.access, Icon: UserRound, visible: can('access-requests') },
  ].filter(card => card.visible);
  const date = new Intl.DateTimeFormat('es-PY', { weekday: 'long', day: 'numeric', month: 'long', timeZone: 'America/Asuncion' }).format(new Date());
  const monthName = operationalMonthLabel();
  const monthCards = [
    { page: 'deposit' as Page, title: 'Cargado en el mes', note: 'Sin bonos', value: monthTotals?.loaded, mascot: monthLoadsPanda },
    { page: 'withdrawal' as Page, title: 'Retiros en el mes', note: 'Pagados', value: monthTotals?.withdrawals, mascot: monthWithdrawPanda },
  ];
  const monthValue = (value: number | undefined) => monthState === 'loading' ? '…' : monthState === 'ready' && value !== undefined ? money(value) : '—';
  return <section className="admin-overview" aria-labelledby="admin-overview-title">
    <div className="admin-overview-heading">
      <div className="overview-snow" aria-hidden="true">{snowflakes.map(flake => <span key={flake.left} style={{ left: flake.left, width: flake.size, height: flake.size, opacity: flake.opacity, animationDuration: flake.duration, animationDelay: flake.delay, ['--drift' as string]: flake.drift }} />)}</div>
      <div><h1 id="admin-overview-title">Resumen operativo</h1><p>Pendientes y actividad de tus áreas de trabajo.</p></div><span className="admin-overview-date">{date}</span></div>
    {note}
    <div className="admin-overview-metrics admin-overview-month">{monthCards.map(({ page, title, note: detail, value, mascot }) => {
      const label = `${title}, ${detail.toLowerCase()}, ${monthName}: ${monthValue(value)}`;
      const body = <>
        <img className="overview-metric-mascot" src={mascot} alt="" aria-hidden="true" draggable={false} />
        <span className="overview-metric-label">{title}<small>{detail}</small></span>
        <span className="overview-metric-footer"><strong className="overview-metric-value">{monthValue(value)}</strong>{can(page) && <span className="overview-metric-action">Ver sección<ArrowUpRight size={13} aria-hidden="true" /></span>}</span>
      </>;
      const className = 'overview-metric is-month has-mascot';
      return can(page)
        ? <button type="button" className={className} key={page} onClick={() => navigate(page)} aria-label={`${label}. Abrir sección`}>{body}</button>
        : <div className={className} key={page} role="group" aria-label={label}>{body}</div>;
    })}</div>
    {monthState === 'missing' && <p className="overview-month-status">El total del mes aparece cuando la base tiene la migración 117.</p>}
    {monthState === 'error' && <p className="overview-month-status">No pudimos calcular el mes. Usá Actualizar para reintentar.</p>}
    <div className="admin-overview-metrics">{cards.map(({ page, title, value, Icon }) => <button type="button" className={`overview-metric${value > 0 ? ' has-pending' : ''}`} key={page} onClick={() => navigate(page)} aria-label={`${title}: ${value}. Abrir sección`}>
      <span className="overview-metric-label">{title}</span><span className="overview-metric-icon"><Icon size={16} aria-hidden="true" /></span>
      <span className="overview-metric-footer"><strong className="overview-metric-value">{value}</strong><span className="overview-metric-action">Ver sección<ArrowUpRight size={13} aria-hidden="true" /></span></span>
    </button>)}</div>
    <div className="admin-overview-grid"><div>{bonuses}</div><div>{leaderboard}</div></div>
  </section>;
}
