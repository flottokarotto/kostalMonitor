import { useState } from 'react';
import { BatteryTab } from './components/BatteryTab';
import { EventsTab } from './components/EventsTab';
import { Header, type TabId } from './components/Header';
import { InverterTab } from './components/InverterTab';
import { KsemTab } from './components/KsemTab';
import { OverviewTab } from './components/OverviewTab';
import { PhasorTab } from './components/PhasorTab';
import { SystemTab } from './components/SystemTab';
import { useMonitorData } from './hooks/useMonitorData';
import { useI18n } from './i18n';

export function App() {
  const { t } = useI18n();
  const [activeTab, setActiveTab] = useState<TabId>('overview');
  const [paused, setPaused] = useState<boolean>(false);
  const [rangeMs, setRangeMs] = useState<number>(60_000);

  const data = useMonitorData(paused, rangeMs, activeTab);

  return (
    <div className="app-shell">
      <Header
        live={data.live}
        activeTab={activeTab}
        onTabChange={setActiveTab}
        paused={paused}
        onTogglePause={setPaused}
        wsState={data.wsState}
        onRefreshNow={data.refreshNow}
        rangeMs={rangeMs}
        onRangeChange={setRangeMs}
      />

      {data.error && (
        <div className="error-banner">
          {t.connIssue}: {data.error}
        </div>
      )}

      {!data.live ? (
        <div className="panel" style={{ textAlign: 'center', padding: '2.5rem' }}>
          <div style={{ color: 'var(--text-muted)', fontSize: '0.95rem' }}>
            {t.connectingBackend} (<code>/api/live</code>)...
          </div>
        </div>
      ) : (
        <>
          {activeTab === 'overview' && (
            <OverviewTab
              live={data.live}
              history={data.history}
              energy={data.energy}
              rangeMs={rangeMs}
            />
          )}
          {activeTab === 'phasor' && <PhasorTab live={data.live} />}
          {activeTab === 'inverter' && (
            <InverterTab
              live={data.live}
              mpptHistory={data.mpptHistory}
              rangeMs={rangeMs}
            />
          )}
          {activeTab === 'ksem' && (
            <KsemTab
              live={data.live}
              phases={data.ksemPhases}
              rangeMs={rangeMs}
              paused={paused}
            />
          )}
          {activeTab === 'battery' && (
            <BatteryTab
              live={data.live}
              history={data.history}
              rangeMs={rangeMs}
            />
          )}
          {activeTab === 'events' && (
            <EventsTab
              events={data.events}
              status={data.status}
              rangeWindow={data.rangeWindow}
              onRefresh={data.refreshNow}
            />
          )}
          {activeTab === 'system' && (
            <SystemTab
              live={data.live}
              status={data.status}
              rangeWindow={data.rangeWindow}
            />
          )}
        </>
      )}
    </div>
  );
}

export default App;
