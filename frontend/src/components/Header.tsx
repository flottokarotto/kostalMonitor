import { AlertTriangle, BatteryCharging, Compass, Cpu, Gauge, LayoutDashboard, LogOut, RefreshCw, Sun, Zap } from 'lucide-react';
import type { LiveSnapshot, WsConnectionState } from '../api';
import { TIME_RANGES } from '../format';
import { useI18n } from '../i18n';

export type TabId = 'overview' | 'phasor' | 'inverter' | 'ksem' | 'battery' | 'events' | 'system';

interface HeaderProps {
  live: LiveSnapshot | null;
  activeTab: TabId;
  onTabChange: (tab: TabId) => void;
  paused: boolean;
  onTogglePause: (paused: boolean) => void;
  wsState: WsConnectionState;
  onRefreshNow: () => void;
  rangeMs: number;
  onRangeChange: (ms: number) => void;
  authRequired?: boolean;
  onLogout?: () => void;
}

export function Header({
  live,
  activeTab,
  onTabChange,
  paused,
  onTogglePause,
  wsState,
  onRefreshNow,
  rangeMs,
  onRangeChange,
  authRequired,
  onLogout,
}: HeaderProps) {
  const { lang, setLang, t } = useI18n();
  const inv = live?.stats.inverter;
  const ksem = live?.stats.ksem;

  const wsLabel =
    wsState === 'live'
      ? t.wsLive
      : wsState === 'paused'
        ? t.wsPaused
        : wsState === 'reconnecting'
          ? t.wsReconnecting
          : t.wsConnecting;

  const tabs: Array<{ id: TabId; label: string; Icon: typeof LayoutDashboard }> = [
    { id: 'overview', label: t.tabOverview, Icon: LayoutDashboard },
    { id: 'phasor', label: t.tabPhasor, Icon: Compass },
    { id: 'inverter', label: t.tabInverter, Icon: Sun },
    { id: 'ksem', label: t.tabKsem, Icon: Zap },
    { id: 'battery', label: t.tabBattery, Icon: BatteryCharging },
    { id: 'events', label: t.tabEvents, Icon: AlertTriangle },
    { id: 'system', label: t.tabSystem, Icon: Cpu },
  ];

  return (
    <>
      <header className="topbar">
        <div className="brand">
          <div className="brand-icon" aria-hidden="true">
            <svg viewBox="0 0 32 32" width="28" height="28">
              <circle cx="16" cy="16" r="11" fill="none" stroke="rgba(148,163,184,0.24)" strokeWidth="1" />
              <circle cx="16" cy="16" r="5.5" fill="none" stroke="rgba(148,163,184,0.16)" strokeWidth="0.9" />
              <g>
                <line x1="16" y1="16" x2="23.8" y2="16" stroke="#f59e0b" strokeWidth="2.1" strokeLinecap="round" />
                <polygon points="27.2,16 22.8,13.6 22.8,18.4" fill="#f59e0b" />
              </g>
              <g transform="rotate(120 16 16)">
                <line x1="16" y1="16" x2="23.8" y2="16" stroke="#38bdf8" strokeWidth="2.1" strokeLinecap="round" />
                <polygon points="27.2,16 22.8,13.6 22.8,18.4" fill="#38bdf8" />
              </g>
              <g transform="rotate(-120 16 16)">
                <line x1="16" y1="16" x2="23.8" y2="16" stroke="#a78bfa" strokeWidth="2.1" strokeLinecap="round" />
                <polygon points="27.2,16 22.8,13.6 22.8,18.4" fill="#a78bfa" />
              </g>
              <circle cx="16" cy="16" r="1.9" fill="#f1f5f9" />
            </svg>
          </div>
          <div>
            <h1>KostalMonitor</h1>
          </div>
        </div>

        <div className="status-pills">
          {live?.simulate && (
            <span className="pill sim">{t.simulation}</span>
          )}
          <span className={`pill pill-ws ${wsState === 'live' ? 'online' : wsState === 'paused' ? '' : 'offline'}`} title="WebSocket /ws">
            <span className="dot" />
            <span>{wsLabel}</span>
          </span>
          <span className={`pill pill-inv ${inv?.connected ? 'online' : 'offline'}`}>
            <span className="dot" />
            <span>
              {t.invShort}: {inv?.connected ? (
                <>
                  <span className="pill-num w-hz">{inv.effective_hz.toFixed(1)}</span> Hz · <span className="pill-num w-ms4">{inv.last_rtt_ms.toFixed(0)}</span> ms
                </>
              ) : t.offline}
            </span>
          </span>
          <span className={`pill pill-ksem ${ksem?.connected ? 'online' : 'offline'}`}>
            <span className="dot" />
            <span>
              {t.ksemShort}: {ksem?.connected ? (
                <>
                  <span className="pill-num w-hz">{ksem.effective_hz.toFixed(1)}</span> Hz · <span className="pill-num w-ms3">{ksem.last_rtt_ms.toFixed(0)}</span> ms
                </>
              ) : t.offline}
            </span>
          </span>
          {live && (
            <span className="pill pill-autarky">
              <Gauge size={13} />
              <span>
                <span className="pill-num w-pct">{live.derived.autarky_pct !== null ? `${live.derived.autarky_pct.toFixed(0)}%` : '—'}</span> {t.autarky}
              </span>
            </span>
          )}
          <div className="seg" role="group" aria-label="Language">
            <button
              type="button"
              className={`seg-btn ${lang === 'de' ? 'active' : ''}`}
              onClick={() => setLang('de')}
            >
              DE
            </button>
            <button
              type="button"
              className={`seg-btn ${lang === 'en' ? 'active' : ''}`}
              onClick={() => setLang('en')}
            >
              EN
            </button>
          </div>
          {authRequired && onLogout && (
            <button
              type="button"
              className="btn"
              style={{ padding: '0.35rem 0.55rem' }}
              onClick={onLogout}
              title={t.logout}
              aria-label={t.logout}
            >
              <LogOut size={14} />
            </button>
          )}
        </div>
      </header>

      <div className="controls-bar">
        <nav className="tabs" aria-label={t.navAria}>
          {tabs.map(({ id, label, Icon }) => (
            <button
              key={id}
              type="button"
              className={`tab-btn ${activeTab === id ? 'active' : ''}`}
              onClick={() => onTabChange(id)}
            >
              <Icon size={15} />
              {label}
              {id === 'events' && (live?.active_events ?? 0) > 0 && (
                <span className="tab-badge">{live?.active_events}</span>
              )}
            </button>
          ))}
        </nav>

        <div className="range-group">
          <div className="seg" title={t.rangeTitle}>
            {TIME_RANGES.map((r) => (
              <button
                key={r.id}
                type="button"
                className={`seg-btn ${rangeMs === r.ms ? 'active' : ''}`}
                onClick={() => onRangeChange(r.ms)}
              >
                {r.label}
              </button>
            ))}
          </div>

          <div className="seg" title={t.wsStreamTitle}>
            <button
              type="button"
              className={`seg-btn ${!paused ? 'active' : ''}`}
              onClick={() => onTogglePause(false)}
            >
              Live
            </button>
            <button
              type="button"
              className={`seg-btn ${paused ? 'active' : ''}`}
              onClick={() => onTogglePause(true)}
            >
              {t.pause}
            </button>
          </div>

          <button
            type="button"
            className="btn"
            style={{ padding: '0.35rem 0.6rem' }}
            onClick={onRefreshNow}
            title={t.refreshNow}
            aria-label={t.refreshNow}
          >
            <RefreshCw size={14} />
          </button>
        </div>
      </div>
    </>
  );
}
