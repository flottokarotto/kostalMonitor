import { useEffect, useState } from 'react';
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
import {
  api,
  type EnergyDay,
  type EnergySummaryResponse,
  type HistoryResponse,
  type LiveSnapshot,
} from '../api';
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
  const { lang, locale, t } = useI18n();
  const [showEnvelope, setShowEnvelope] = useState(false);
  const [balanceGranularity, setBalanceGranularity] = useState<'day' | 'month' | 'year'>('day');
  const [periodEnergy, setPeriodEnergy] = useState<EnergySummaryResponse | null>(null);

  useEffect(() => {
    if (balanceGranularity === 'day') return;
    let cancelled = false;
    const count = balanceGranularity === 'month' ? 12 : 10;
    api
      .energySummary(count, balanceGranularity)
      .then((res) => {
        if (!cancelled) setPeriodEnergy(res);
      })
      .catch(() => {});
    return () => {
      cancelled = true;
    };
  }, [balanceGranularity, energy]);

  const activeEnergy = balanceGranularity === 'day' ? energy : periodEnergy;
  const pt = activeEnergy?.period_totals;
  const fmtBucketLabel = (key: string) => {
    if (balanceGranularity === 'month' && /^\d{4}-\d{2}$/.test(key)) {
      const [y, m] = key.split('-').map(Number);
      const dt = new Date(y, m - 1, 1);
      return dt.toLocaleDateString(locale, { month: 'short', year: '2-digit' });
    }
    return key;
  };
  const balanceTitle =
    balanceGranularity === 'month'
      ? t.monthlyBalanceTitle
      : balanceGranularity === 'year'
      ? t.yearlyBalanceTitle
      : t.dailyBalanceTitle;
  const balanceUnit =
    balanceGranularity === 'month'
      ? t.monthsRecorded
      : balanceGranularity === 'year'
      ? t.yearsRecorded
      : t.daysRecorded;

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
            <h2 className="panel-title">{balanceTitle}</h2>
            <div style={{ display: 'flex', alignItems: 'center', gap: '0.5rem', flexWrap: 'wrap' }}>
              {(['day', 'month', 'year'] as const).map((g) => (
                <button
                  key={g}
                  type="button"
                  className={`toggle-chip ${balanceGranularity === g ? 'active' : ''}`}
                  onClick={() => setBalanceGranularity(g)}
                >
                  {g === 'day' ? t.granDay : g === 'month' ? t.granMonth : t.granYear}
                </button>
              ))}
              <span className="panel-meta">
                {activeEnergy ? `${activeEnergy.days.length} ${balanceUnit}` : '—'}
              </span>
            </div>
          </div>
          {pt && (
            <div className="kv-list" style={{ marginBottom: '0.9rem' }}>
              <div className="kv-item">
                <div className="kv-label">{t.periodYield}</div>
                <div className="kv-val">
                  {pt.yield_kwh.toFixed(2)} kWh
                  {pt.self_consumption_pct != null ? ` · ${pt.self_consumption_pct.toFixed(1)}%` : ''}
                </div>
              </div>
              <div className="kv-item">
                <div className="kv-label">{t.periodImportExport}</div>
                <div className="kv-val">
                  {pt.import_kwh.toFixed(2)} / {pt.export_kwh.toFixed(2)} kWh
                </div>
              </div>
              <div className="kv-item">
                <div className="kv-label">{t.periodAutarky}</div>
                <div className="kv-val">
                  {pt.autarky_pct != null ? `${pt.autarky_pct.toFixed(1)}%` : '—'} · {pt.consumption_kwh.toFixed(2)} kWh
                </div>
              </div>
              <div className="kv-item">
                <div className="kv-label">{t.periodPeaks}</div>
                <div className="kv-val">
                  {pt.peak_pv_w != null ? fmtPower(pt.peak_pv_w) : '—'} / {pt.peak_load_w != null ? fmtPower(pt.peak_load_w) : '—'}
                </div>
              </div>
              <div className="kv-item">
                <div className="kv-label">{t.periodGridRange}</div>
                <div className="kv-val">
                  {pt.voltage_min_v != null && pt.voltage_max_v != null
                    ? `${pt.voltage_min_v.toFixed(1)}–${pt.voltage_max_v.toFixed(1)} V`
                    : '—'}
                  {' · '}
                  {pt.freq_min_hz != null && pt.freq_max_hz != null
                    ? `${pt.freq_min_hz.toFixed(2)}–${pt.freq_max_hz.toFixed(2)} Hz`
                    : '—'}
                </div>
              </div>
            </div>
          )}
          <div className="chart-box compact">
            <ResponsiveContainer width="100%" height="100%">
              <BarChart data={activeEnergy?.days ?? []} margin={{ top: 8, right: 16, left: 0, bottom: 0 }}>
                <CartesianGrid stroke="rgba(148,163,184,0.12)" strokeDasharray="3 3" />
                <XAxis dataKey="date" tickFormatter={fmtBucketLabel} stroke="#94a3b8" fontSize={11} />
                <YAxis stroke="#94a3b8" fontSize={11} tickFormatter={(v) => `${v} kWh`} />
                <Tooltip
                  content={({ active, payload }) => {
                    if (!active || !payload || payload.length === 0) return null;
                    const row = payload[0]?.payload as EnergyDay | undefined;
                    if (!row) return null;
                    return (
                      <div
                        style={{
                          background: '#0f172a',
                          border: '1px solid rgba(148,163,184,0.25)',
                          borderRadius: 10,
                          padding: '0.6rem 0.75rem',
                          fontSize: 12,
                          lineHeight: 1.5,
                        }}
                      >
                        <div style={{ fontWeight: 600, marginBottom: '0.25rem' }}>{fmtBucketLabel(row.date)}</div>
                        <div style={{ color: '#fcd34d' }}>{t.pvYield}: {row.yield_kwh.toFixed(3)} kWh</div>
                        <div style={{ color: '#6ee7b7' }}>{t.exportLabel}: {row.export_kwh.toFixed(3)} kWh</div>
                        <div style={{ color: '#fca5a5' }}>{t.importLabel}: {row.import_kwh.toFixed(3)} kWh</div>
                        {row.autarky_pct != null && (
                          <div style={{ color: '#c7d2fe' }}>{t.autarky}: {row.autarky_pct.toFixed(1)}%</div>
                        )}
                        {(row.peak_pv_w != null || row.peak_load_w != null) && (
                          <div style={{ color: '#94a3b8' }}>
                            {t.peakPv}: {row.peak_pv_w != null ? fmtPower(row.peak_pv_w) : '—'} · {t.peakLoad}: {row.peak_load_w != null ? fmtPower(row.peak_load_w) : '—'}
                          </div>
                        )}
                        {((row.voltage_min_v != null && row.voltage_max_v != null) ||
                          (row.freq_min_hz != null && row.freq_max_hz != null)) && (
                          <div style={{ color: '#94a3b8' }}>
                            {row.voltage_min_v != null && row.voltage_max_v != null
                              ? `${row.voltage_min_v.toFixed(1)}–${row.voltage_max_v.toFixed(1)} V`
                              : '—'}
                            {' · '}
                            {row.freq_min_hz != null && row.freq_max_hz != null
                              ? `${row.freq_min_hz.toFixed(3)}–${row.freq_max_hz.toFixed(3)} Hz`
                              : '—'}
                          </div>
                        )}
                      </div>
                    );
                  }}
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
