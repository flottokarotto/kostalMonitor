import { Activity, BatteryCharging, Compass, Cpu, Gauge, LayoutDashboard, Sun, Zap } from 'lucide-react';
import type { LiveSnapshot } from '../api';
import { TIME_RANGES } from '../format';

export type TabId = 'overview' | 'phasor' | 'inverter' | 'ksem' | 'battery' | 'system';

interface HeaderProps {
  live: LiveSnapshot | null;
  activeTab: TabId;
  onTabChange: (tab: TabId) => void;
  refreshMs: number;
  onRefreshChange: (ms: number) => void;
  rangeMs: number;
  onRangeChange: (ms: number) => void;
}

const REFRESH_OPTIONS = [
  { label: '250ms', ms: 250 },
  { label: '500ms', ms: 500 },
  { label: '1s', ms: 1000 },
  { label: 'Pause', ms: 0 },
];

const TABS: Array<{ id: TabId; label: string; Icon: typeof LayoutDashboard }> = [
  { id: 'overview', label: 'Übersicht', Icon: LayoutDashboard },
  { id: 'phasor', label: 'Phasor (HMI)', Icon: Compass },
  { id: 'inverter', label: 'Wechselrichter', Icon: Sun },
  { id: 'ksem', label: 'KSEM / Netz', Icon: Zap },
  { id: 'battery', label: 'Batterie', Icon: BatteryCharging },
  { id: 'system', label: 'System & Export', Icon: Cpu },
];

export function Header({
  live,
  activeTab,
  onTabChange,
  refreshMs,
  onRefreshChange,
  rangeMs,
  onRangeChange,
}: HeaderProps) {
  const inv = live?.stats.inverter;
  const ksem = live?.stats.ksem;

  return (
    <>
      <header className="topbar">
        <div className="brand">
          <div className="brand-icon">
            <Activity size={20} strokeWidth={2.5} />
          </div>
          <div>
            <h1>KostalMonitor</h1>
            <div className="brand-sub">
              Hochauflösende SunSpec-Telemetrie · Ada AWS + SQLite
            </div>
          </div>
        </div>

        <div className="status-pills">
          {live?.simulate && (
            <span className="pill sim">SIMULATION</span>
          )}
          <span className={`pill ${inv?.connected ? 'online' : 'offline'}`}>
            <span className="dot" />
            WR: {inv?.connected ? `${inv.effective_hz.toFixed(1)} Hz · ${inv.last_rtt_ms.toFixed(0)} ms` : 'Offline'}
          </span>
          <span className={`pill ${ksem?.connected ? 'online' : 'offline'}`}>
            <span className="dot" />
            KSEM: {ksem?.connected ? `${ksem.effective_hz.toFixed(1)} Hz · ${ksem.last_rtt_ms.toFixed(0)} ms` : 'Offline'}
          </span>
          {live && (
            <span className="pill">
              <Gauge size={13} />
              {live.derived.autarky_pct.toFixed(0)}% Autarkie
            </span>
          )}
        </div>
      </header>

      <div className="controls-bar">
        <nav className="tabs" aria-label="Navigation">
          {TABS.map(({ id, label, Icon }) => (
            <button
              key={id}
              type="button"
              className={`tab-btn ${activeTab === id ? 'active' : ''}`}
              onClick={() => onTabChange(id)}
            >
              <Icon size={15} />
              {label}
            </button>
          ))}
        </nav>

        <div className="range-group">
          <div className="seg" title="Zeitfenster für Diagramme">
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

          <div className="seg" title="Live-Aktualisierungsrate">
            {REFRESH_OPTIONS.map((opt) => (
              <button
                key={opt.label}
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
