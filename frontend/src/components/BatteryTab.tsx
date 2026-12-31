import {
  Area,
  AreaChart,
  CartesianGrid,
  Legend,
  Line,
  LineChart,
  ReferenceLine,
  ResponsiveContainer,
  Tooltip,
  XAxis,
  YAxis,
} from 'recharts';
import { AlertTriangle, BatteryCharging } from 'lucide-react';
import type { HistoryResponse, LiveSnapshot } from '../api';
import { batteryStateLabel, fmtNum, fmtPower, fmtTimeAxis, fmtTimestampFull } from '../format';
import { useI18n } from '../i18n';

interface BatteryTabProps {
  live: LiveSnapshot;
  history: HistoryResponse | null;
  rangeMs: number;
}

export function BatteryTab({ live, history, rangeMs }: BatteryTabProps) {
  const { lang, t } = useI18n();
  const b = live.inverter.battery;
  const pts = history?.points ?? [];
  const socClamped = Math.max(0, Math.min(100, b.soc_pct));

  const ringRadius = 56;
  const ringCirc = 2 * Math.PI * ringRadius;
  const ringOffset = ringCirc * (1 - socClamped / 100);

  if (!live.inverter.has_storage) {
    return (
      <div className="panel">
        <h2 className="panel-title">{t.noBatteryTitle}</h2>
        <p style={{ color: 'var(--text-muted)', fontSize: '0.9rem' }}>
          {t.noBatteryDesc}
        </p>
      </div>
    );
  }

  return (
    <>
      {b.alarm && (
        <div className="error-banner" style={{ display: 'flex', alignItems: 'center', gap: '0.5rem' }}>
          <AlertTriangle size={16} />
          {t.batteryAlarmBanner}
        </div>
      )}

      <div className="panel-grid">
        <div className="panel col-4" style={{ display: 'flex', flexDirection: 'column', alignItems: 'center', justifyContent: 'center' }}>
          <div className="panel-header" style={{ width: '100%' }}>
            <h2 className="panel-title">
              <BatteryCharging size={16} color="var(--battery)" />
              {t.socTitle}
            </h2>
            <span className={`badge ${b.alarm ? 'err' : 'ok'}`}>
              {batteryStateLabel(b.status, lang)}
            </span>
          </div>
          <svg width="160" height="160" viewBox="0 0 160 160">
            <circle cx="80" cy="80" r={ringRadius} fill="none" stroke="rgba(148,163,184,0.16)" strokeWidth="14" />
            <circle
              cx="80"
              cy="80"
              r={ringRadius}
              fill="none"
              stroke={socClamped < 15 ? '#ef4444' : '#06b6d4'}
              strokeWidth="14"
              strokeLinecap="round"
              strokeDasharray={ringCirc}
              strokeDashoffset={ringOffset}
              transform="rotate(-90 80 80)"
            />
            <text x="80" y="78" textAnchor="middle" fill="#f1f5f9" fontSize="28" fontWeight="700">
              {socClamped.toFixed(1)}%
            </text>
            <text x="80" y="100" textAnchor="middle" fill="#94a3b8" fontSize="12">
              {b.power_w > 15 ? `+${fmtPower(b.power_w)}` : b.power_w < -15 ? fmtPower(b.power_w) : t.standby}
            </text>
          </svg>
        </div>

        <div className="panel col-8">
          <div className="panel-header">
            <h2 className="panel-title">{t.batteryMetricsTitle}</h2>
          </div>
          <div className="kv-list">
            <div className="kv-item"><div className="kv-label">{t.batteryPowerLabel}</div><div className="kv-val">{fmtPower(b.power_w)}</div></div>
            <div className="kv-item"><div className="kv-label">{t.voltage}</div><div className="kv-val">{b.voltage_v > 0 ? fmtNum(b.voltage_v, 1, 'V') : '—'}</div></div>
            <div className="kv-item"><div className="kv-label">{t.current}</div><div className="kv-val">{fmtNum(b.current_a, 2, 'A')}</div></div>
            <div className="kv-item"><div className="kv-label">{t.sohLabel}</div><div className="kv-val">{b.soh_pct > 0 ? fmtNum(b.soh_pct, 1, '%') : '—'}</div></div>
            <div className="kv-item"><div className="kv-label">{t.cyclesLabel}</div><div className="kv-val">{b.cycles > 0 ? b.cycles : '—'}</div></div>
            <div className="kv-item"><div className="kv-label">{t.cellVMin}</div><div className="kv-val">{b.cell_v_min > 0 ? fmtNum(b.cell_v_min, 3, 'V') : '—'}</div></div>
            <div className="kv-item"><div className="kv-label">{t.cellVAvg}</div><div className="kv-val">{b.cell_v_avg > 0 ? fmtNum(b.cell_v_avg, 3, 'V') : '—'}</div></div>
            <div className="kv-item"><div className="kv-label">{t.cellVMax}</div><div className="kv-val">{b.cell_v_max > 0 ? fmtNum(b.cell_v_max, 3, 'V') : '—'}</div></div>
          </div>
        </div>

        <div className="panel col-6">
          <div className="panel-header">
            <h2 className="panel-title">{t.socTimelineTitle}</h2>
          </div>
          <div className="chart-box">
            <ResponsiveContainer width="100%" height="100%">
              <AreaChart data={pts}>
                <CartesianGrid stroke="rgba(148,163,184,0.12)" strokeDasharray="3 3" />
                <XAxis
                  dataKey="ts_ms"
                  type="number"
                  domain={['dataMin', 'dataMax']}
                  tickFormatter={(v) => fmtTimeAxis(Number(v), rangeMs, lang)}
                  stroke="#94a3b8"
                  fontSize={11}
                />
                <YAxis stroke="#94a3b8" fontSize={11} domain={[0, 100]} tickFormatter={(v) => `${v}%`} />
                <Tooltip
                  contentStyle={{ background: '#0f172a', border: '1px solid rgba(148,163,184,0.25)', borderRadius: 10, fontSize: 12 }}
                  labelFormatter={(v) => fmtTimestampFull(Number(v), lang)}
                  formatter={(v: unknown) => [typeof v === 'number' ? `${v.toFixed(1)} %` : String(v), 'SOC']}
                />
                <Area type="monotone" dataKey="bat_soc" name="SOC" stroke="#06b6d4" fill="rgba(6,182,212,0.2)" strokeWidth={2} isAnimationActive={false} connectNulls />
              </AreaChart>
            </ResponsiveContainer>
          </div>
        </div>

        <div className="panel col-6">
          <div className="panel-header">
            <h2 className="panel-title">{t.batPowerTimelineTitle}</h2>
          </div>
          <div className="chart-box">
            <ResponsiveContainer width="100%" height="100%">
              <LineChart data={pts}>
                <CartesianGrid stroke="rgba(148,163,184,0.12)" strokeDasharray="3 3" />
                <XAxis
                  dataKey="ts_ms"
                  type="number"
                  domain={['dataMin', 'dataMax']}
                  tickFormatter={(v) => fmtTimeAxis(Number(v), rangeMs, lang)}
                  stroke="#94a3b8"
                  fontSize={11}
                />
                <YAxis stroke="#94a3b8" fontSize={11} tickFormatter={(v) => `${v} W`} />
                <ReferenceLine y={0} stroke="rgba(148,163,184,0.45)" />
                <Tooltip
                  contentStyle={{ background: '#0f172a', border: '1px solid rgba(148,163,184,0.25)', borderRadius: 10, fontSize: 12 }}
                  labelFormatter={(v) => fmtTimestampFull(Number(v), lang)}
                  formatter={(v: unknown) => [typeof v === 'number' ? `${v.toFixed(1)} W` : String(v), t.batteryChargeLegend]}
                />
                <Legend wrapperStyle={{ fontSize: 12 }} />
                <Line type="monotone" dataKey="bat_w" name={t.batteryChargeLegend} stroke="#22d3ee" strokeWidth={2} dot={false} isAnimationActive={false} connectNulls />
              </LineChart>
            </ResponsiveContainer>
          </div>
        </div>
      </div>
    </>
  );
}
