import { useEffect, useState, type ReactNode } from 'react';
import { ArrowDownToLine, ArrowUpFromLine, ArrowUpRight, MessagesSquare, UserRound } from 'lucide-react';
import monthLoadsPanda from './assets/panda-inicio-navideno.webp';
import monthWithdrawPanda from './assets/panda-retiros-ano-nuevo-chino.webp';
import monthBonusesPanda from './assets/panda-bonos.webp';
import { AdminWheelOverview } from './admin-wheel-overview';
import { useAdminRefreshVersion } from './admin-refresh';
import { money, supabase, type RequestRow } from './lib';
import { operationalMonthLabel, readOperationalMonthTotals, summarizeOperationalMonth, type OperationalMonthTotals } from './operational-totals';
import { canOpenAdminPage, type StaffPermissions } from './staff';
import type { Page } from './user-shell';

type Counts = { deposit: number; withdrawal: number; chat: number; externalChat: number; access: number };
type PreviewRow = Pick<RequestRow, 'kind' | 'status' | 'amount' | 'approved_at' | 'credited_at' | 'bonus_percent' | 'bonus_amount' | 'bonus_reward_type'>;
type PreviewPart = { amount: number; paid_at: string | null };
const emptyPreviewRequests: readonly PreviewRow[] = [];
const emptyPreviewParts: readonly PreviewPart[] = [];
const monthCards = [
  { key: 'loaded', title: 'Cargado en el mes', detail: 'Sin bonos', mascot: monthLoadsPanda },
  { key: 'withdrawals', title: 'Retiros en el mes', detail: 'Pagados', mascot: monthWithdrawPanda },
  { key: 'bonuses', title: 'Bonos en el mes', detail: 'Acreditados', mascot: monthBonusesPanda },
] as const;
const snowflakes = [
  { left: '2%', size: 2, opacity: 0.35, duration: '11.5s', delay: '-2.1s', drift: '8px' },
  { left: '7%', size: 2, opacity: 0.55, duration: '9.2s', delay: '-6.4s', drift: '-6px' },
  { left: '12%', size: 3, opacity: 0.4, duration: '13.4s', delay: '-1.2s', drift: '10px' },
  { left: '17%', size: 2, opacity: 0.3, duration: '10.6s', delay: '-8.8s', drift: '-8px' },
  { left: '22%', size: 2, opacity: 0.5, duration: '12.2s', delay: '-4.5s', drift: '6px' },
  { left: '27%', size: 2, opacity: 0.28, duration: '14.1s', delay: '-0.6s', drift: '-10px' },
  { left: '32%', size: 3, opacity: 0.42, duration: '9.8s', delay: '-7.1s', drift: '7px' },
  { left: '37%', size: 2, opacity: 0.34, duration: '12.8s', delay: '-3.3s', drift: '-5px' },
  { left: '42%', size: 2, opacity: 0.48, duration: '11.1s', delay: '-9.4s', drift: '9px' },
  { left: '47%', size: 2, opacity: 0.26, duration: '13.8s', delay: '-5.2s', drift: '-7px' },
  { left: '52%', size: 3, opacity: 0.38, duration: '10.2s', delay: '-1.8s', drift: '5px' },
  { left: '57%', size: 2, opacity: 0.46, duration: '14.6s', delay: '-8.1s', drift: '-9px' },
  { left: '62%', size: 2, opacity: 0.32, duration: '9.6s', delay: '-4.0s', drift: '8px' },
  { left: '67%', size: 2, opacity: 0.5, duration: '12.4s', delay: '-6.8s', drift: '-4px' },
  { left: '72%', size: 3, opacity: 0.3, duration: '11.8s', delay: '-2.7s', drift: '11px' },
  { left: '77%', size: 2, opacity: 0.4, duration: '13.2s', delay: '-9.9s', drift: '-6px' },
  { left: '82%', size: 2, opacity: 0.28, duration: '10.8s', delay: '-3.6s', drift: '7px' },
  { left: '87%', size: 2, opacity: 0.45, duration: '14.4s', delay: '-7.7s', drift: '-8px' },
  { left: '92%', size: 3, opacity: 0.34, duration: '9.4s', delay: '-1.5s', drift: '6px' },
  { left: '97%', size: 2, opacity: 0.4, duration: '12.6s', delay: '-5.9s', drift: '-5px' },
];
export function AdminOverview({ counts, permissions, superAdmin, navigate, note, bonuses, leaderboard, demo = false, previewRequests = emptyPreviewRequests, previewParts = emptyPreviewParts }: {
  counts: Counts; permissions: StaffPermissions; superAdmin: boolean;
  navigate: (page: Page) => void; note: ReactNode; bonuses: ReactNode; leaderboard: ReactNode;
  demo?: boolean; previewRequests?: readonly PreviewRow[]; previewParts?: readonly PreviewPart[];
}) {
  const can = (page: Page) => canOpenAdminPage(page, permissions, superAdmin);
  const refreshVersion = useAdminRefreshVersion('home');
  const [monthTotals, setMonthTotals] = useState<OperationalMonthTotals | null>(null);
  const [monthState, setMonthState] = useState<'loading' | 'ready' | 'missing' | 'error'>(demo ? 'ready' : 'loading');
  const [monthSlide, setMonthSlide] = useState(0);

  useEffect(() => {
    const timer = window.setInterval(() => {
      if (document.visibilityState === 'visible') setMonthSlide(current => (current + 1) % monthCards.length);
    }, 12_000);
    return () => window.clearInterval(timer);
  }, []);

  useEffect(() => {
    if (demo) {
      setMonthTotals(summarizeOperationalMonth(
        previewRequests.filter(row => row.kind === 'deposit').map(row => ({
          status: row.status, amount: row.amount,
          creditedAt: row.credited_at === undefined ? row.approved_at : row.credited_at,
          bonusPercent: row.bonus_percent, bonusAmount: row.bonus_amount, bonusRewardType: row.bonus_reward_type,
        })),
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
  const visibleMonthCards = [monthCards[monthSlide], monthCards[(monthSlide + 1) % monthCards.length]];
  const monthValue = (key: keyof OperationalMonthTotals) => {
    const value = monthTotals?.[key];
    return typeof value === 'number' ? money(value) : monthState === 'loading' ? '…' : '—';
  };
  return <section className="admin-overview" aria-labelledby="admin-overview-title">
    <div className="admin-overview-heading">
      <div className="overview-snow" aria-hidden="true">{snowflakes.map(flake => <span key={flake.left} style={{ left: flake.left, width: flake.size, height: flake.size, opacity: flake.opacity, animationDuration: flake.duration, animationDelay: flake.delay, ['--drift' as string]: flake.drift }} />)}</div>
      <div><h1 id="admin-overview-title">Resumen operativo</h1></div><span className="admin-overview-date">{date}</span></div>
    {note}
    <section className="admin-overview-month" aria-label={`Totales de ${monthName}`}>
      <dl className="sr-only">
        {monthCards.map(({ key, title, detail }) => <div key={key}>
          <dt>{title} · {detail}</dt><dd>{monthValue(key)}</dd>
        </div>)}
      </dl>
      <div className="admin-overview-month-cards" key={monthSlide} aria-hidden="true">
        {visibleMonthCards.map(({ key, title, detail, mascot }) => <div className="overview-metric is-month has-mascot" data-month-metric={key} key={key}>
          <img className="overview-metric-mascot" src={mascot} alt="" draggable={false} />
          <span className="overview-metric-label">{title}<small>{detail}</small></span>
          <span className="overview-metric-footer"><strong className="overview-metric-value">{monthValue(key)}</strong></span>
        </div>)}
      </div>
    </section>
    {monthState === 'missing' && <p className="overview-month-status">El total del mes aparece cuando la base tiene la migración 117.</p>}
    {monthState === 'ready' && monthTotals?.bonuses === null && <p className="overview-month-status">El total de bonos aparece cuando la base tiene la migración 120.</p>}
    {monthState === 'error' && <p className="overview-month-status">No pudimos calcular el mes. Usá Actualizar en el menú para reintentar.</p>}
    <div className="admin-overview-metrics">{cards.map(({ page, title, value, Icon }) => <button type="button" className={`overview-metric${value > 0 ? ' has-pending' : ''}`} key={page} onClick={() => navigate(page)} aria-label={`${title}: ${value}. Abrir sección`}>
      <span className="overview-metric-label">{title}</span><span className="overview-metric-icon"><Icon size={16} aria-hidden="true" /></span>
      <span className="overview-metric-footer"><strong className="overview-metric-value">{value}</strong><span className="overview-metric-action">Ver sección<ArrowUpRight size={13} aria-hidden="true" /></span></span>
    </button>)}</div>
    {can('wheel') && <AdminWheelOverview demo={demo} />}
    <div className="admin-overview-grid"><div>{bonuses}</div><div>{leaderboard}</div></div>
  </section>;
}
