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
import { fmtNum, fmtPower, fmtPowerFactor, fmtTimeAxis, fmtTimestampFull } from '../format';
import { useI18n } from '../i18n';
import { EnergyFlow } from './EnergyFlow';

interface OverviewTabProps {
  live: LiveSnapshot;
  history: HistoryResponse | null;
  energy: EnergySummaryResponse | null;
  rangeMs: number;
}

export function OverviewTab({ live, history, energy, rangeMs }: OverviewTabProps) {
  const { lang, t } = useI18n();
  const [showEnvelope, setShowEnvelope] = useState(false);

  const gridW = live.derived.grid_power_w;
  const gridImport = gridW >= 0;
  const batW = live.derived.battery_power_w;
  const now = new Date();
  const localTodayStr = `${now.getFullYear()}-${String(now.getMonth() + 1).padStart(2, '0')}-${String(now.getDate()).padStart(2, '0')}`;
  const todayStr = energy?.today || localTodayStr;
  const todayRow = energy?.days.find((d) => d.date === todayStr);

  const chartData = (history?.points ?? []).map((p) => ({ ...p }));

  return (
    <>
      <section className="kpi-grid">
        <div className="kpi-card" style={{ ['--accent' as string]: 'var(--solar)' }}>
          <div className="kpi-head">
            <span>{t.pvPower}</span>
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
            <span>{t.homeConsumption}</span>
            <Home size={16} color="var(--home)" />
          </div>
          <div className="kpi-value" style={{ color: '#c7d2fe' }}>
            {fmtPower(live.derived.home_consumption_w)}
          </div>
          <div className="kpi-sub">
            {t.autarky} {fmtNum(live.derived.autarky_pct, 1, '%')} · {t.selfConsumption} {fmtNum(live.derived.self_consumption_pct, 1, '%')}
          </div>
        </div>

        <div className="kpi-card" style={{ ['--accent' as string]: gridImport ? 'var(--grid-import)' : 'var(--grid-export)' }}>
          <div className="kpi-head">
            <span>{gridImport ? t.gridImport : t.gridExport}</span>
            <Zap size={16} color={gridImport ? 'var(--grid-import)' : 'var(--grid-export)'} />
          </div>
          <div className="kpi-value" style={{ color: gridImport ? '#fca5a5' : '#6ee7b7' }}>
            {fmtPower(Math.abs(gridW))}
          </div>
          <div className="kpi-sub">
            {fmtNum(live.ksem.freq_hz, 3, 'Hz')} · cos φ {fmtPowerFactor(live.ksem.total_pf, live.ksem.total_power_w, live.ksem.total_va, live.ksem.total_var, Math.max(Math.abs(live.ksem.l1.current_a), Math.abs(live.ksem.l2.current_a), Math.abs(live.ksem.l3.current_a)), t.inductive, t.capacitive)}
          </div>
        </div>

        <div className="kpi-card" style={{ ['--accent' as string]: 'var(--battery)' }}>
          <div className="kpi-head">
            <span>{t.batteryStorage}</span>
            <BatteryCharging size={16} color="var(--battery)" />
          </div>
          <div className="kpi-value" style={{ color: '#67e8f9' }}>
            {live.inverter.has_storage ? `${live.inverter.battery.soc_pct.toFixed(1)}%` : '—'}
          </div>
          <div className="kpi-sub">
            {live.inverter.has_storage
              ? `${batW > 15 ? t.charging : batW < -15 ? t.discharging : t.standby} · ${fmtPower(Math.abs(batW))}`
              : t.noBatteryDetected}
          </div>
        </div>

        <div className="kpi-card" style={{ ['--accent' as string]: '#34d399' }}>
          <div className="kpi-head">
            <span>{t.dailyYield}</span>
            <TrendingUp size={16} color="#34d399" />
          </div>
          <div className="kpi-value">
            {todayRow ? `${todayRow.yield_kwh.toFixed(2)} kWh` : energy ? '0.00 kWh' : '—'}
          </div>
          <div className="kpi-sub">
            {t.total}: {energy ? `${energy.totals.yield_kwh.toFixed(1)} kWh` : '—'}
          </div>
        </div>
      </section>

      <div className="panel-grid">
        <div className="panel col-12">
          <div className="panel-header">
            <h2 className="panel-title">{t.liveEnergyFlow}</h2>
            <span className="panel-meta">
              {t.asOf}: {fmtTimestampFull(live.now_ms, lang)}
            </span>
          </div>
          <EnergyFlow live={live} />
        </div>

        <div className="panel col-12">
          <div className="panel-header">
            <h2 className="panel-title">{t.powerTimelineTitle}</h2>
            <div style={{ display: 'flex', alignItems: 'center', gap: '0.6rem' }}>
              <button
                type="button"
                className={`toggle-chip ${showEnvelope ? 'active' : ''}`}
                onClick={() => setShowEnvelope((v) => !v)}
              >
                {t.minMaxEnvelope}
              </button>
              <span className="panel-meta">
                {history
                  ? `${history.points.length} ${t.points} · ${t.bucket} ${history.bucket_ms} ms`
                  : t.loadingData}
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
                  tickFormatter={(v) => fmtTimeAxis(Number(v), rangeMs, lang)}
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
                  labelFormatter={(v) => fmtTimestampFull(Number(v), lang)}
                  formatter={(value: unknown, name: string) => [
                    typeof value === 'number' ? `${value.toFixed(1)} W` : String(value),
                    name,
                  ]}
                />
                <Legend wrapperStyle={{ fontSize: 12 }} />
                <Area
                  type="monotone"
                  dataKey="pv_w"
                  name={t.pvDc}
                  stroke="#f59e0b"
                  fill="rgba(245,158,11,0.18)"
                  strokeWidth={2}
                  isAnimationActive={false}
                  connectNulls
                />
                <Area
                  type="monotone"
                  dataKey="home_w"
                  name={t.home}
                  stroke="#818cf8"
                  fill="rgba(129,140,248,0.14)"
                  strokeWidth={2}
                  isAnimationActive={false}
                  connectNulls
                />
                <Line
                  type="monotone"
                  dataKey="grid_w"
                  name={t.gridLegend}
                  stroke="#10b981"
                  strokeWidth={2}
                  dot={false}
                  isAnimationActive={false}
                  connectNulls
                />
                <Line
                  type="monotone"
                  dataKey="bat_w"
                  name={t.batteryChargeLegend}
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
                      name={t.pvMax}
                      stroke="rgba(251,191,36,0.55)"
                      strokeDasharray="4 4"
                      dot={false}
                      isAnimationActive={false}
                      connectNulls
                    />
                    <Line
                      type="monotone"
                      dataKey="pv_min_w"
                      name={t.pvMin}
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
            <h2 className="panel-title">{t.dailyBalanceTitle}</h2>
            <span className="panel-meta">
              {energy ? `${energy.days.length} ${t.daysRecorded}` : '—'}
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
                <Bar dataKey="yield_kwh" name={t.pvYield} fill="#f59e0b" radius={[4, 4, 0, 0]} isAnimationActive={false} />
                <Bar dataKey="export_kwh" name={t.exportLabel} fill="#10b981" radius={[4, 4, 0, 0]} isAnimationActive={false} />
                <Bar dataKey="import_kwh" name={t.importLabel} fill="#ef4444" radius={[4, 4, 0, 0]} isAnimationActive={false} />
              </BarChart>
            </ResponsiveContainer>
          </div>
        </div>
      </div>
    </>
  );
}
