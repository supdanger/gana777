import type { AdminLiveStatus } from './admin-live';
import { AttentionCenter, attentionPages } from './attention-center';
import './admin.css';
import './admin-system.css';
import { useEffect, useRef, useState, type ReactNode } from 'react';
import {
  ArrowDownToLine, ArrowUpFromLine, Clock3, Disc, Gift, History, Landmark, Link2,
  LayoutDashboard, LogOut, Menu, MessagesSquare, PhoneCall, UserCog,
  Users, X, PanelsTopLeft, Layers3, BellRing, Palette, RefreshCw, Settings2,
  Search, ChevronDown,
} from 'lucide-react';
import { titles, type Page } from './user-shell';
import { canOpenAdminPage, type StaffPermissions } from './staff';

function PanelWordmark() {
  return <span className="admin-wordmark" aria-hidden="true">GANA777<span className="is-bet">bet</span><span className="is-role">PANEL</span></span>;
}
function PanelHomeBrand({ onHome }: { onHome: () => void }) {
  return <button type="button" className="admin-home-brand" onClick={onHome} aria-label="GANA777bet Panel. Ir a Inicio"><PanelWordmark /></button>;
}

const garlandLights = [
  { x: 78, y: 20, delay: '0s', duration: '2.4s' },
  { x: 214, y: 28, delay: '-1.3s', duration: '3.1s' },
  { x: 372, y: 20, delay: '-0.6s', duration: '2.7s' },
  { x: 522, y: 28, delay: '-1.9s', duration: '3.4s' },
  { x: 678, y: 20, delay: '-0.4s', duration: '2.2s' },
  { x: 822, y: 28, delay: '-1.6s', duration: '3.6s' },
  { x: 978, y: 20, delay: '-0.9s', duration: '2.9s' },
  { x: 1124, y: 26, delay: '-2.2s', duration: '3.2s' },
];
const garlandCharms = [
  { x: 150, fill: '#d4b56a', edge: '#f3e2b6', delay: '0s', duration: '4.6s' },
  { x: 450, fill: '#8d2432', edge: '#e7b3b4', delay: '-1.4s', duration: '5.3s' },
  { x: 750, fill: '#efe0bc', edge: '#c6a25c', delay: '-0.7s', duration: '4.2s' },
  { x: 1050, fill: '#8d2432', edge: '#e7b3b4', delay: '-2.1s', duration: '5.6s' },
];
function HomeGarland() {
  return <div className="admin-garland" aria-hidden="true">
    <svg viewBox="0 0 1200 72" role="presentation">
      <defs>
        <filter id="garland-bulb" x="-120%" y="-120%" width="340%" height="340%">
          <feGaussianBlur stdDeviation="2.4" result="bloom" />
          <feMerge>
            <feMergeNode in="bloom" />
            <feMergeNode in="bloom" />
            <feMergeNode in="SourceGraphic" />
          </feMerge>
        </filter>
      </defs>
      <path d="M0 10 Q150 68 300 10 Q450 68 600 10 Q750 68 900 10 Q1050 68 1200 10" fill="none" stroke="#0c2416" strokeWidth="16" strokeLinecap="round" />
      <path d="M0 10 Q150 68 300 10 Q450 68 600 10 Q750 68 900 10 Q1050 68 1200 10" fill="none" stroke="#246b3d" strokeWidth="12" strokeLinecap="round" />
      <path d="M0 8 Q150 58 300 8 Q450 58 600 8 Q750 58 900 8 Q1050 58 1200 8" fill="none" stroke="#8fce9a" strokeWidth="2" strokeLinecap="round" opacity="0.55" />
      {garlandLights.map(light => <g className="admin-garland-light" key={light.x} style={{ animationDelay: light.delay, animationDuration: light.duration }}>
        <circle cx={light.x} cy={light.y} r="8" fill="#ffd56a" filter="url(#garland-bulb)" />
        <circle cx={light.x} cy={light.y} r="3.2" fill="#fff6d2" />
        <circle cx={light.x} cy={light.y} r="1.3" fill="#fff" />
      </g>)}
      {garlandCharms.map(charm => <g className="admin-garland-charm" key={charm.x} style={{ animationDelay: charm.delay, animationDuration: charm.duration }}>
        <ellipse cx={charm.x} cy="30" rx="7" ry="3" fill="#173726" />
        <circle cx={charm.x} cy="42" r="7.5" fill={charm.fill} stroke={charm.edge} strokeWidth="1.2" />
      </g>)}
    </svg>
  </div>;
}

type PendingCounts = { deposit: number; withdrawal: number; chat: number; externalChat: number; access: number };
type NavItem = { page: Page; Icon: typeof LayoutDashboard; count?: keyof PendingCounts | 'attention'; label?: string };
const groups: Array<{ label: string; items: NavItem[] }> = [
  { label: 'Resumen', items: [{ page: 'home', Icon: LayoutDashboard }] },
  { label: 'Operaciones', items: [
    { page: 'deposit', Icon: ArrowDownToLine, count: 'deposit' },
    { page: 'withdrawal', Icon: ArrowUpFromLine, count: 'withdrawal' },
    { page: 'history', Icon: History },
    { page: 'shifts', Icon: Clock3 },
  ] },
  { label: 'Atención', items: [{ page: 'chat', Icon: MessagesSquare, label: 'Centro de atención', count: 'attention' }] },
  { label: 'Jugadores', items: [
    { page: 'users', Icon: Users },
    { page: 'platform', Icon: Layers3 },
    { page: 'link', Icon: Link2 },
  ] },
  { label: 'Promociones', items: [
    { page: 'bonuses', Icon: Gift },
    { page: 'referrals', Icon: Gift },
    { page: 'wheel', Icon: Disc },
    { page: 'announcements', Icon: BellRing },
  ] },
  { label: 'Configuración', items: [
    { page: 'accounts', Icon: Landmark },
    { page: 'contacts', Icon: PhoneCall },
    { page: 'portal', Icon: PanelsTopLeft },
    { page: 'themes', Icon: Palette },
    { page: 'telegram', Icon: BellRing },
  ] },
  { label: 'Administración', items: [
    { page: 'cashiers', Icon: UserCog },
    { page: 'external-chat-admin', Icon: Settings2, label: 'Opciones de chat' },
  ] },
];
function sectionLabel(page: Page): string {
  if (attentionPages.includes(page)) return 'Atención';
  return groups.find(group => group.items.some(item => item.page === page))?.label ?? 'Panel';
}

export function AdminShell({ liveStatus, page, counts, permissions, superAdmin, staffName, avatarUrl, busy, navigate, logout, onRefresh, children }: {
  liveStatus: AdminLiveStatus; page: Page; counts: PendingCounts; permissions: StaffPermissions; superAdmin: boolean;
  staffName: string; avatarUrl: string | null; busy: boolean; navigate: (page: Page) => void;
  logout: () => void; onRefresh: () => void; children: ReactNode;
}) {
  const [menuOpen, setMenuOpen] = useState(false);
  const [compact, setCompact] = useState(() => window.matchMedia('(max-width: 1024px)').matches);
  const [search, setSearch] = useState('');
  const [collapsed, setCollapsed] = useState<Set<string>>(() => new Set());
  const sidebar = useRef<HTMLElement>(null);
  const menuButton = useRef<HTMLButtonElement>(null);
  const searchInput = useRef<HTMLInputElement>(null);
  useEffect(() => {
    setMenuOpen(false);
    setCollapsed(old => { const next = new Set(old); next.delete(sectionLabel(page)); return next; });
  }, [page]);
  useEffect(() => {
    const media = window.matchMedia('(max-width: 1024px)');
    const resize = () => { setCompact(media.matches); if (!media.matches) setMenuOpen(false); };
    media.addEventListener('change', resize);
    return () => media.removeEventListener('change', resize);
  }, []);
  useEffect(() => {
    if (!menuOpen || !compact) return;
    const previous = document.body.style.overflow;
    document.body.style.overflow = 'hidden';
    searchInput.current?.focus();
    const onKey = (event: KeyboardEvent) => {
      if (event.key === 'Escape') { event.preventDefault(); setMenuOpen(false); menuButton.current?.focus(); }
      if (event.key !== 'Tab') return;
      const items = [...(sidebar.current?.querySelectorAll<HTMLElement>('button:not(:disabled), input, select, a[href]') ?? [])].filter(item => item.getClientRects().length > 0);
      const first = items[0]; const last = items.at(-1);
      if (event.shiftKey && document.activeElement === first) { event.preventDefault(); last?.focus(); }
      else if (!event.shiftKey && document.activeElement === last) { event.preventDefault(); first?.focus(); }
    };
    document.addEventListener('keydown', onKey);
    return () => { document.body.style.overflow = previous; document.removeEventListener('keydown', onKey); };
  }, [menuOpen, compact]);

  function closeMenu() { setMenuOpen(false); menuButton.current?.focus(); }
  function go(next: Page) {
    navigate(next); setMenuOpen(false); setSearch('');
    if (compact) requestAnimationFrame(() => document.getElementById('admin-main-content')?.focus({ preventScroll: true }));
  }
  const displayCounts = { ...counts, attention: (canOpenAdminPage('chat', permissions, superAdmin) ? counts.chat : 0) + (canOpenAdminPage('external-chat', permissions, superAdmin) ? counts.externalChat : 0) + (canOpenAdminPage('access-requests', permissions, superAdmin) ? counts.access : 0) };
  const query = search.trim().toLocaleLowerCase('es');
  const attention = attentionPages.includes(page);
  const attentionEntry = attentionPages.find(item => canOpenAdminPage(item, permissions, superAdmin));
  const visibleGroups = groups.map(group => ({ ...group, items: group.items.map(item => group.label === 'Atención' && attentionEntry ? { ...item, page: attentionEntry } : item).filter(item =>
    canOpenAdminPage(item.page, permissions, superAdmin) && (!query || `${item.label ?? titles[item.page]} ${group.label} ${group.label === 'Atención' ? 'chat jugadores externo solicitudes accesos' : ''}`.toLocaleLowerCase('es').includes(query)),
  ) })).filter(group => group.items.length > 0);

  return <div className={`admin-shell${attention ? ' attention-shell' : ''}`}>
    <a className="admin-skip-link" href="#admin-main-content">Ir al contenido</a>
    <button className={`admin-menu-backdrop ${menuOpen ? 'visible' : ''}`} aria-label="Cerrar menú" aria-hidden={!menuOpen} tabIndex={menuOpen ? 0 : -1} onClick={closeMenu} />
    <aside ref={sidebar} id="admin-sidebar" className={`admin-sidebar ${menuOpen ? 'open' : ''}`} aria-label="Menú del panel" inert={compact && !menuOpen}>
      <div className="admin-sidebar-brand"><div><PanelHomeBrand onHome={() => go('home')} /><small className="admin-brand-caption">Centro de gestión</small></div><button className="admin-sidebar-close" aria-label="Cerrar menú" onClick={closeMenu}><X /></button></div>
      <label className="admin-menu-search"><Search size={16} aria-hidden="true" /><span className="sr-only">Buscar sección del panel</span><input ref={searchInput} type="search" value={search} onChange={event => setSearch(event.target.value)} placeholder="Buscar sección…" /></label>
      <nav className="admin-navigation" aria-label="Navegación principal">
        {visibleGroups.map((group, index) => {
          const expanded = !!query || !collapsed.has(group.label);
          const groupId = `admin-nav-${index}`;
          const total = group.items.reduce((sum, item) => sum + (item.count ? displayCounts[item.count] : 0), 0);
          return <section className="admin-nav-group" key={group.label}>
            <h2><button type="button" className="admin-nav-group-toggle" aria-expanded={expanded} aria-controls={groupId} onClick={() => setCollapsed(old => { const next = new Set(old); if (next.has(group.label)) next.delete(group.label); else next.add(group.label); return next; })}><span>{group.label}</span>{!expanded && total > 0 && <small>{total}</small>}<ChevronDown size={12} className={expanded ? 'is-expanded' : ''} aria-hidden="true" /></button></h2>
            <div id={groupId} hidden={!expanded}>{group.items.map(({ page: itemPage, Icon, count, label }) => <button type="button" key={itemPage} className={(page === itemPage || (group.label === 'Atención' && attention)) ? 'active' : ''} aria-current={(page === itemPage || (group.label === 'Atención' && attention)) ? 'page' : undefined} onClick={() => go(itemPage)}>
              <Icon aria-hidden="true" /><span>{label ?? titles[itemPage]}</span>
              {count && displayCounts[count] > 0 && <strong className="admin-nav-count has-pending" aria-label={`${displayCounts[count]} pendientes`}>{displayCounts[count]}</strong>}
            </button>)}</div>
          </section>;
        })}
        {!visibleGroups.length && <p className="admin-menu-empty">No hay secciones con ese nombre.</p>}
      </nav>
      <div className="admin-sidebar-footer">
        <button className="admin-logout" disabled={busy} onClick={logout}><LogOut aria-hidden="true" /><span>Salir</span></button>
      </div>
    </aside>
    <section className="admin-workspace">
      <header className="admin-topbar">
        <button ref={menuButton} className="admin-menu-toggle" aria-label="Abrir menú" aria-expanded={menuOpen} aria-controls="admin-sidebar" onClick={() => setMenuOpen(true)}><Menu /></button>
        <div className="admin-breadcrumb"><PanelHomeBrand onHome={() => go('home')} />{attention ? <h1 className="admin-attention-title">Centro de atención</h1> : <strong>{page === 'external-chat-admin' ? 'Opciones de chat' : titles[page]}</strong>}</div>
        <span className={`admin-live-status is-${liveStatus}`} role="status" title={liveStatus === 'live' ? 'Los cambios llegan automáticamente. No se consultan novedades periódicamente.' : liveStatus === 'demo' ? 'Vista previa sin conexión a datos reales.' : 'La conexión se está recuperando. Podés usar Actualizar como respaldo.'}><i aria-hidden="true" /><span>{liveStatus === 'live' ? 'En vivo' : liveStatus === 'connecting' ? 'Conectando' : liveStatus === 'demo' ? 'Vista previa' : 'Reconectando'}</span></span>
        <button type="button" className="admin-refresh" disabled={busy} onClick={onRefresh} title="Actualizar los datos del panel"><RefreshCw size={15} aria-hidden="true" /><span>Actualizar</span></button>
        <div className="admin-staff-identity"><span className="admin-staff-avatar">{avatarUrl ? <img src={avatarUrl} alt="" /> : staffName.slice(0, 1).toUpperCase()}</span><span><strong>{staffName}</strong><small>{superAdmin ? 'Superadministrador' : 'Cajero'}</small></span></div>
      </header>
      {page === 'home' && <HomeGarland />}
      <main id="admin-main-content" tabIndex={-1} className={`app admin admin-content page-${page}`}>{attention ? <AttentionCenter page={page} counts={counts} permissions={permissions} superAdmin={superAdmin} navigate={go}>{children}</AttentionCenter> : children}</main>
    </section>
  </div>;
}
