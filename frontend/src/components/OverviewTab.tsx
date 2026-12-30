import { useState } from 'react';
import {
  Area,
  AreaChart,
  Bar,
  BarChart,
  CartesianGrid,
  Legend,
  Line,
  ResponsiveContainer,
  Tooltip,
  XAxis,
  YAxis,
} from 'recharts';
import { BatteryCharging, Home, Sun, TrendingUp, Zap } from 'lucide-react';
import type { EnergySummaryResponse, HistoryResponse, LiveSnapshot } from '../api';
import { fmtNum, fmtPower, fmtTimeAxis, fmtTimestampFull } from '../format';
import { EnergyFlow } from './EnergyFlow';

interface OverviewTabProps {
  live: LiveSnapshot;
  history: HistoryResponse | null;
  energy: EnergySummaryResponse | null;
  rangeMs: number;
}

export function OverviewTab({ live, history, energy, rangeMs }: OverviewTabProps) {
  const [showEnvelope, setShowEnvelope] = useState(false);

  const gridW = live.derived.grid_power_w;
  const gridImport = gridW >= 0;
  const batW = live.derived.battery_power_w;
  const todayStr = new Date().toISOString().slice(0, 10);
  const todayRow = energy?.days.find((d) => d.date === todayStr) ?? energy?.days[energy.days.length - 1];

  const chartData = (history?.points ?? []).map((p) => ({
    ...p,
    pv_range: p.pv_min_w !== null && p.pv_max_w !== null ? [p.pv_min_w, p.pv_max_w] : undefined,
  }));

  return (
    <>
      <section className="kpi-grid">
        <div className="kpi-card" style={{ ['--accent' as string]: 'var(--solar)' }}>
          <div className="kpi-head">
            <span>PV-Leistung</span>
            <Sun size={16} color="var(--solar)" />
          </div>
          <div className="kpi-value" style={{ color: '#fcd34d' }}>
            {fmtPower(live.derived.pv_power_w)}
          </div>
          <div className="kpi-sub">
            AC: {fmtPower(live.inverter.ac_power_w)} · {live.inverter.mppt.length} MPPT
          </div>
        </div>

        <div className="kpi-card" style={{ ['--accent' as string]: 'var(--home)' }}>
          <div className="kpi-head">
            <span>Hausverbrauch</span>
            <Home size={16} color="var(--home)" />
          </div>
          <div className="kpi-value" style={{ color: '#c7d2fe' }}>
            {fmtPower(live.derived.home_consumption_w)}
          </div>
          <div className="kpi-sub">
            Autarkie {fmtNum(live.derived.autarky_pct, 1, '%')} · Eigenverbrauch {fmtNum(live.derived.self_consumption_pct, 1, '%')}
          </div>
        </div>

        <div className="kpi-card" style={{ ['--accent' as string]: gridImport ? 'var(--grid-import)' : 'var(--grid-export)' }}>
          <div className="kpi-head">
            <span>{gridImport ? 'Netzbezug' : 'Netzeinspeisung'}</span>
            <Zap size={16} color={gridImport ? 'var(--grid-import)' : 'var(--grid-export)'} />
          </div>
          <div className="kpi-value" style={{ color: gridImport ? '#fca5a5' : '#6ee7b7' }}>
            {fmtPower(Math.abs(gridW))}
          </div>
          <div className="kpi-sub">
            {fmtNum(live.ksem.freq_hz, 3, 'Hz')} · cos φ {fmtNum(live.ksem.total_pf, 3)}
          </div>
        </div>

        <div className="kpi-card" style={{ ['--accent' as string]: 'var(--battery)' }}>
          <div className="kpi-head">
            <span>Batteriespeicher</span>
            <BatteryCharging size={16} color="var(--battery)" />
          </div>
          <div className="kpi-value" style={{ color: '#67e8f9' }}>
            {live.inverter.has_storage ? `${live.inverter.battery.soc_pct.toFixed(1)}%` : '—'}
          </div>
          <div className="kpi-sub">
            {live.inverter.has_storage
              ? `${batW > 15 ? 'Lädt' : batW < -15 ? 'Entlädt' : 'Standby'} · ${fmtPower(Math.abs(batW))}`
              : 'Kein Speicher erkannt'}
          </div>
        </div>

        <div className="kpi-card" style={{ ['--accent' as string]: '#34d399' }}>
          <div className="kpi-head">
            <span>Tagesertrag</span>
            <TrendingUp size={16} color="#34d399" />
          </div>
          <div className="kpi-value">
            {todayRow ? `${todayRow.yield_kwh.toFixed(2)} kWh` : '—'}
          </div>
          <div className="kpi-sub">
            Gesamt: {energy ? `${energy.totals.yield_kwh.toFixed(1)} kWh` : '—'}
          </div>
        </div>
      </section>

      <div className="panel-grid">
        <div className="panel col-12">
          <div className="panel-header">
            <h2 className="panel-title">Live-Energiefluss</h2>
            <span className="panel-meta">
              Stand: {fmtTimestampFull(live.now_ms)}
            </span>
          </div>
          <EnergyFlow live={live} />
        </div>

        <div className="panel col-12">
          <div className="panel-header">
            <h2 className="panel-title">Leistungsverlauf (hochauflösend)</h2>
            <div style={{ display: 'flex', alignItems: 'center', gap: '0.6rem' }}>
              <button
                type="button"
                className={`toggle-chip ${showEnvelope ? 'active' : ''}`}
                onClick={() => setShowEnvelope((v) => !v)}
              >
                Min/Max Hüllkurve
              </button>
              <span className="panel-meta">
                {history
                  ? `${history.points.length} Punkte · Bucket ${history.bucket_ms} ms`
                  : 'Lade Daten...'}
              </span>
            </div>
          </div>
          <div className="chart-box">
            <ResponsiveContainer width="100%" height="100%">
              <AreaChart data={chartData} margin={{ top: 8, right: 16, left: 0, bottom: 0 }}>
                <CartesianGrid stroke="rgba(148,163,184,0.12)" strokeDasharray="3 3" />
                <XAxis
                  dataKey="ts_ms"
                  type="number"
                  domain={['dataMin', 'dataMax']}
                  tickFormatter={(v) => fmtTimeAxis(Number(v), rangeMs)}
                  stroke="#94a3b8"
                  fontSize={11}
                />
                <YAxis
                  stroke="#94a3b8"
                  fontSize={11}
                  tickFormatter={(v) => `${Number(v).toFixed(0)} W`}
                />
                <Tooltip
                  contentStyle={{
                    background: '#0f172a',
                    border: '1px solid rgba(148,163,184,0.25)',
                    borderRadius: 10,
                    fontSize: 12,
                  }}
                  labelFormatter={(v) => fmtTimestampFull(Number(v))}
                  formatter={(value: unknown, name: string) => [
                    typeof value === 'number' ? `${value.toFixed(1)} W` : String(value),
                    name,
                  ]}
                />
                <Legend wrapperStyle={{ fontSize: 12 }} />
                <Area
                  type="monotone"
                  dataKey="pv_w"
                  name="PV (DC)"
                  stroke="#f59e0b"
                  fill="rgba(245,158,11,0.18)"
                  strokeWidth={2}
                  isAnimationActive={false}
                  connectNulls
                />
                <Area
                  type="monotone"
                  dataKey="home_w"
                  name="Haus"
                  stroke="#818cf8"
                  fill="rgba(129,140,248,0.14)"
                  strokeWidth={2}
                  isAnimationActive={false}
                  connectNulls
                />
                <Line
                  type="monotone"
                  dataKey="grid_w"
                  name="Netz (+Bezug / -Einsp.)"
                  stroke="#10b981"
                  strokeWidth={2}
                  dot={false}
                  isAnimationActive={false}
                  connectNulls
                />
                <Line
                  type="monotone"
                  dataKey="bat_w"
                  name="Batterie (+Lädt)"
                  stroke="#06b6d4"
                  strokeWidth={1.8}
                  dot={false}
                  isAnimationActive={false}
                  connectNulls
                />
                {showEnvelope && (
                  <>
                    <Line
                      type="monotone"
                      dataKey="pv_max_w"
                      name="PV Max"
                      stroke="rgba(251,191,36,0.55)"
                      strokeDasharray="4 4"
                      dot={false}
                      isAnimationActive={false}
                      connectNulls
                    />
                    <Line
                      type="monotone"
                      dataKey="pv_min_w"
                      name="PV Min"
                      stroke="rgba(217,119,6,0.55)"
                      strokeDasharray="4 4"
                      dot={false}
                      isAnimationActive={false}
                      connectNulls
                    />
                  </>
                )}
              </AreaChart>
            </ResponsiveContainer>
          </div>
        </div>

        <div className="panel col-12">
          <div className="panel-header">
            <h2 className="panel-title">Tages-Energiebilanz (letzte 30 Tage)</h2>
            <span className="panel-meta">
              {energy ? `${energy.days.length} Tage erfasst` : '—'}
            </span>
          </div>
          <div className="chart-box compact">
            <ResponsiveContainer width="100%" height="100%">
              <BarChart data={energy?.days ?? []} margin={{ top: 8, right: 16, left: 0, bottom: 0 }}>
                <CartesianGrid stroke="rgba(148,163,184,0.12)" strokeDasharray="3 3" />
                <XAxis dataKey="date" stroke="#94a3b8" fontSize={11} />
                <YAxis stroke="#94a3b8" fontSize={11} tickFormatter={(v) => `${v} kWh`} />
                <Tooltip
                  contentStyle={{
                    background: '#0f172a',
                    border: '1px solid rgba(148,163,184,0.25)',
                    borderRadius: 10,
                    fontSize: 12,
                  }}
                  formatter={(v: unknown, name: string) => [
                    typeof v === 'number' ? `${v.toFixed(3)} kWh` : String(v),
                    name,
                  ]}
                />
                <Legend wrapperStyle={{ fontSize: 12 }} />
                <Bar dataKey="yield_kwh" name="PV-Ertrag" fill="#f59e0b" radius={[4, 4, 0, 0]} />
                <Bar dataKey="export_kwh" name="Einspeisung" fill="#10b981" radius={[4, 4, 0, 0]} />
                <Bar dataKey="import_kwh" name="Netzbezug" fill="#ef4444" radius={[4, 4, 0, 0]} />
              </BarChart>
            </ResponsiveContainer>
          </div>
        </div>
      </div>
    </>
  );
}
