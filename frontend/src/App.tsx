import { useCallback, useEffect, useState } from 'react';
import { api, setOnUnauthorized } from './api';
import { BatteryTab } from './components/BatteryTab';
import { EventsTab } from './components/EventsTab';
import { Header, type TabId } from './components/Header';
import { InverterTab } from './components/InverterTab';
import { KsemTab } from './components/KsemTab';
import { LoginView } from './components/LoginView';
import { OverviewTab } from './components/OverviewTab';
import { PhasorTab } from './components/PhasorTab';
import { SystemTab } from './components/SystemTab';
import { useMonitorData } from './hooks/useMonitorData';
import { useI18n } from './i18n';

interface DashboardProps {
  authRequired: boolean;
  onLogout: () => void;
}

function Dashboard({ authRequired, onLogout }: DashboardProps) {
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
        authRequired={authRequired}
        onLogout={onLogout}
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

export function App() {
  const { t } = useI18n();
  const [authChecked, setAuthChecked] = useState(false);
  const [authRequired, setAuthRequired] = useState(false);
  const [authenticated, setAuthenticated] = useState(false);

  const checkAuth = useCallback(async () => {
    try {
      const st = await api.authStatus();
      setAuthRequired(st.auth_required);
      setAuthenticated(st.authenticated || !st.auth_required);
    } catch {
      // Fall back to attempting dashboard if status endpoint is temporarily unreachable
      setAuthRequired(false);
      setAuthenticated(true);
    } finally {
      setAuthChecked(true);
    }
  }, []);

  useEffect(() => {
    setOnUnauthorized(() => {
      setAuthRequired(true);
      setAuthenticated(false);
    });
    void checkAuth();
    return () => {
      setOnUnauthorized(null);
    };
  }, [checkAuth]);

  const handleLogout = useCallback(async () => {
    try {
      await api.logout();
    } finally {
      setAuthenticated(false);
    }
  }, []);

  if (!authChecked) {
    return (
      <div className="login-shell">
        <div className="panel login-card" style={{ textAlign: 'center', color: 'var(--text-muted)' }}>
          {t.connectingBackend}...
        </div>
      </div>
    );
  }

  if (authRequired && !authenticated) {
    return <LoginView onSuccess={() => setAuthenticated(true)} />;
  }

  return <Dashboard authRequired={authRequired} onLogout={handleLogout} />;
}

export default App;
