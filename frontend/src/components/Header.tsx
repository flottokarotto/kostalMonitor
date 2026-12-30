import { Activity, AlertTriangle, BatteryCharging, Compass, Cpu, Gauge, LayoutDashboard, Sun, Zap } from 'lucide-react';
import type { LiveSnapshot } from '../api';
import { TIME_RANGES } from '../format';
import { useI18n } from '../i18n';

export type TabId = 'overview' | 'phasor' | 'inverter' | 'ksem' | 'battery' | 'events' | 'system';

interface HeaderProps {
  live: LiveSnapshot | null;
  activeTab: TabId;
  onTabChange: (tab: TabId) => void;
  refreshMs: number;
  onRefreshChange: (ms: number) => void;
  rangeMs: number;
  onRangeChange: (ms: number) => void;
}

export function Header({
  live,
  activeTab,
  onTabChange,
  refreshMs,
  onRefreshChange,
  rangeMs,
  onRangeChange,
}: HeaderProps) {
  const { lang, setLang, t } = useI18n();
  const inv = live?.stats.inverter;
  const ksem = live?.stats.ksem;

  const refreshOptions = [
    { label: '250ms', ms: 250 },
    { label: '500ms', ms: 500 },
    { label: '1s', ms: 1000 },
    { label: t.pause, ms: 0 },
  ];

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
          <div className="brand-icon">
            <Activity size={20} strokeWidth={2.5} />
          </div>
          <div>
            <h1>KostalMonitor</h1>
          </div>
        </div>

        <div className="status-pills">
          {live?.simulate && (
            <span className="pill sim">{t.simulation}</span>
          )}
          <span className={`pill ${inv?.connected ? 'online' : 'offline'}`}>
            <span className="dot" />
            {t.invShort}: {inv?.connected ? `${inv.effective_hz.toFixed(1)} Hz · ${inv.last_rtt_ms.toFixed(0)} ms` : t.offline}
          </span>
          <span className={`pill ${ksem?.connected ? 'online' : 'offline'}`}>
            <span className="dot" />
            {t.ksemShort}: {ksem?.connected ? `${ksem.effective_hz.toFixed(1)} Hz · ${ksem.last_rtt_ms.toFixed(0)} ms` : t.offline}
          </span>
          {live && (
            <span className="pill">
              <Gauge size={13} />
              {live.derived.autarky_pct.toFixed(0)}% {t.autarky}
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

          <div className="seg" title={t.refreshTitle}>
            {refreshOptions.map((opt) => (
              <button
                key={opt.ms}
                type="button"
                className={`seg-btn ${refreshMs === opt.ms ? 'active' : ''}`}
                onClick={() => onRefreshChange(opt.ms)}
              >
                {opt.label}
              </button>
            ))}
          </div>
        </div>
      </div>
    </>
  );
}
