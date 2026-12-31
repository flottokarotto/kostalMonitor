import {
  CartesianGrid,
  Legend,
  Line,
  LineChart,
  ResponsiveContainer,
  Tooltip,
  XAxis,
  YAxis,
} from 'recharts';
import { Sun, Thermometer } from 'lucide-react';
import type { LiveSnapshot, MpptHistoryResponse } from '../api';
import { fmtKWh, fmtNum, fmtPower, fmtPowerFactor, fmtTimeAxis, fmtTimestampFull, inverterStateLabel } from '../format';
import { useI18n } from '../i18n';
import { PhasorDiagram } from './PhasorDiagram';

interface InverterTabProps {
  live: LiveSnapshot;
  mpptHistory: MpptHistoryResponse | null;
  rangeMs: number;
}

const STRING_COLORS = ['#f59e0b', '#38bdf8', '#a78bfa', '#34d399'];

export function InverterTab({ live, mpptHistory, rangeMs }: InverterTabProps) {
  const { lang, t } = useI18n();
  const inv = live.inverter;
  const ksemActive = live.stats.ksem.enabled && live.ksem.valid;
  const invOff = inv.op_state === 1;
  const acIdle = invOff || Math.abs(inv.ac_power_w) < 10;
  const dcBatOnly = !invOff && acIdle && inv.has_storage && inv.battery.power_w > 15;
  const hasAggDcVI = inv.dc_voltage_v > 1 || inv.dc_current_a > 0.01;
  const activeMpptCount = inv.mppt.filter((s) => s.voltage_v > 1 || s.power_w > 1).length;
  const totalMpptCurrent = inv.mppt.reduce((sum, s) => sum + Math.max(0, s.current_a), 0);

  const stringIds = Object.keys(mpptHistory?.strings ?? {}).sort();
  const mergedMap = new Map<number, Record<string, number | null>>();
  for (const sid of stringIds) {
    for (const pt of mpptHistory?.strings[sid] ?? []) {
      const existing = mergedMap.get(pt.ts_ms) ?? { ts_ms: pt.ts_ms };
      existing[`p_${sid}`] = pt.power_w;
      existing[`v_${sid}`] = pt.voltage_v;
      mergedMap.set(pt.ts_ms, existing);
    }
  }
  const mergedData = Array.from(mergedMap.values()).sort(
    (a, b) => Number(a.ts_ms) - Number(b.ts_ms)
  );

  return (
    <>
      <section className="kpi-grid">
        <div className="kpi-card" style={{ ['--accent' as string]: 'var(--solar)' }}>
          <div className="kpi-head">
            <span>{t.dcInputPower}</span>
            <Sun size={16} color="var(--solar)" />
          </div>
          <div className="kpi-value">{invOff ? '—' : fmtPower(live.derived.pv_power_w)}</div>
          <div className="kpi-sub">
            {invOff
              ? '—'
              : hasAggDcVI
              ? `${fmtNum(inv.dc_voltage_v, 1, 'V')} · ${fmtNum(inv.dc_current_a, 2, 'A')}`
              : inv.mppt.length > 0
              ? `${activeMpptCount} / ${inv.mppt.length} MPPT · ${fmtNum(totalMpptCurrent, 2, 'A')}`
              : '—'}
          </div>
        </div>

        <div className="kpi-card" style={{ ['--accent' as string]: '#38bdf8' }}>
          <div className="kpi-head"><span>{t.acOutputPower}</span></div>
          <div className="kpi-value">{acIdle ? '—' : fmtPower(inv.ac_power_w)}</div>
          <div className="kpi-sub">
            {acIdle
              ? (dcBatOnly ? t.dcBatteryChargingOnly : '—')
              : ksemActive || inv.ac_freq_hz === null
              ? `cos φ ${fmtPowerFactor(inv.ac_pf, inv.ac_power_w, inv.ac_va, inv.ac_var, Math.max(Math.abs(inv.ac_current_a), Math.abs(inv.ac_current_l1_a), Math.abs(inv.ac_current_l2_a), Math.abs(inv.ac_current_l3_a)), t.inductive, t.capacitive, true)}`
              : `${fmtNum(inv.ac_freq_hz, 3, 'Hz')} · cos φ ${fmtPowerFactor(inv.ac_pf, inv.ac_power_w, inv.ac_va, inv.ac_var, Math.max(Math.abs(inv.ac_current_a), Math.abs(inv.ac_current_l1_a), Math.abs(inv.ac_current_l2_a), Math.abs(inv.ac_current_l3_a)), t.inductive, t.capacitive, true)}`}
          </div>
        </div>

        <div className="kpi-card" style={{ ['--accent' as string]: '#34d399' }}>
          <div className="kpi-head"><span>{t.efficiencyAndState}</span></div>
          <div className="kpi-value">{invOff ? '—' : fmtNum(live.derived.efficiency_pct, 1, '%')}</div>
          <div className="kpi-sub">{inverterStateLabel(inv.op_state, lang)}</div>
        </div>

        <div className="kpi-card" style={{ ['--accent' as string]: '#fb7185' }}>
          <div className="kpi-head">
            <span>{t.temperature}</span>
            <Thermometer size={16} color="#fb7185" />
          </div>
          <div className="kpi-value">{fmtNum(inv.cabinet_temp_c, 1, '°C')}</div>
          <div className="kpi-sub">{t.heatsink}: {fmtNum(inv.heatsink_temp_c, 1, '°C')}</div>
        </div>
      </section>

      <div className="phase-grid">
        {inv.mppt.map((s, idx) => {
          const stringActive = s.voltage_v > 1 || s.power_w > 1;
          return (
            <div
              key={s.id}
              className="kpi-card"
              style={{ ['--accent' as string]: stringActive ? STRING_COLORS[idx % STRING_COLORS.length] : 'rgba(148,163,184,0.28)' }}
            >
              <div className="kpi-head">
                <span>MPPT String {s.id}</span>
                <span className={`badge ${stringActive ? 'ok' : 'warn-muted'}`}>
                  {stringActive ? t.active : t.inactive}
                </span>
              </div>
              <div className="kpi-value">{fmtPower(s.power_w)}</div>
              <div className="kpi-sub">
                {fmtNum(s.voltage_v, 1, 'V')} · {fmtNum(s.current_a, 2, 'A')}
              </div>
            </div>
          );
        })}
      </div>

      <div className="panel-grid">
        <div className="panel col-6">
          <div className="panel-header">
            <h2 className="panel-title">{t.mpptPowerPerString}</h2>
            <span className="panel-meta">{mergedData.length} {t.points}</span>
          </div>
          <div className="chart-box">
            <ResponsiveContainer width="100%" height="100%">
              <LineChart data={mergedData}>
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
                <Tooltip
                  contentStyle={{ background: '#0f172a', border: '1px solid rgba(148,163,184,0.25)', borderRadius: 10, fontSize: 12 }}
                  labelFormatter={(v) => fmtTimestampFull(Number(v), lang)}
                  formatter={(v: unknown, n: string) => [typeof v === 'number' ? `${v.toFixed(1)} W` : String(v), n]}
                />
                <Legend wrapperStyle={{ fontSize: 12 }} />
                {stringIds.map((sid, idx) => (
                  <Line
                    key={sid}
                    type="monotone"
                    dataKey={`p_${sid}`}
                    name={`String ${sid}`}
                    stroke={STRING_COLORS[idx % STRING_COLORS.length]}
                    strokeWidth={2}
                    dot={false}
                    isAnimationActive={false}
                    connectNulls
                  />
                ))}
              </LineChart>
            </ResponsiveContainer>
          </div>
        </div>

        <div className="panel col-6">
          <div className="panel-header">
            <h2 className="panel-title">{t.mpptVoltagePerString}</h2>
            <span className="panel-meta">V (DC)</span>
          </div>
          <div className="chart-box">
            <ResponsiveContainer width="100%" height="100%">
              <LineChart data={mergedData}>
                <CartesianGrid stroke="rgba(148,163,184,0.12)" strokeDasharray="3 3" />
                <XAxis
                  dataKey="ts_ms"
                  type="number"
                  domain={['dataMin', 'dataMax']}
                  tickFormatter={(v) => fmtTimeAxis(Number(v), rangeMs, lang)}
                  stroke="#94a3b8"
                  fontSize={11}
                />
                <YAxis stroke="#94a3b8" fontSize={11} domain={['auto', 'auto']} tickFormatter={(v) => `${v} V`} />
                <Tooltip
                  contentStyle={{ background: '#0f172a', border: '1px solid rgba(148,163,184,0.25)', borderRadius: 10, fontSize: 12 }}
                  labelFormatter={(v) => fmtTimestampFull(Number(v), lang)}
                  formatter={(v: unknown, n: string) => [typeof v === 'number' ? `${v.toFixed(1)} V` : String(v), n]}
                />
                <Legend wrapperStyle={{ fontSize: 12 }} />
                {stringIds.map((sid, idx) => (
                  <Line
                    key={sid}
                    type="monotone"
                    dataKey={`v_${sid}`}
                    name={`String ${sid} (V)`}
                    stroke={STRING_COLORS[idx % STRING_COLORS.length]}
                    strokeWidth={2}
                    dot={false}
                    isAnimationActive={false}
                    connectNulls
                  />
                ))}
              </LineChart>
            </ResponsiveContainer>
          </div>
        </div>

        <div className="col-12">
          <PhasorDiagram
            title={t.phasorInvEmbeddedTitle}
            subtitle={`${t.phasorInvEmbeddedSub} · ${inverterStateLabel(inv.op_state, lang)}${dcBatOnly ? ` · ${t.dcBatteryChargingOnly}` : ''}`}
            connected={live.stats.inverter.connected}
            apparentVA={inv.ac_va}
            realW={inv.ac_power_w}
            reactiveVAR={inv.ac_var}
            powerFactor={inv.ac_pf}
            frequencyHz={ksemActive ? live.ksem.freq_hz : (inv.ac_freq_hz ?? 0)}
            showGridMetrics={!ksemActive}
            inactive={acIdle}
            referenceMode="generator"
            phases={[
              { label: '1', voltageV: ksemActive ? live.ksem.l1.voltage_v : (inv.ac_voltage_l1_v ?? 0), currentA: inv.ac_current_l1_a },
              { label: '2', voltageV: ksemActive ? live.ksem.l2.voltage_v : (inv.ac_voltage_l2_v ?? 0), currentA: inv.ac_current_l2_a },
              { label: '3', voltageV: ksemActive ? live.ksem.l3.voltage_v : (inv.ac_voltage_l3_v ?? 0), currentA: inv.ac_current_l3_a },
            ]}
          />
        </div>

        <div className="panel col-12">
          <div className="panel-header">
            <h2 className="panel-title">{t.acMeasurementsTitle}</h2>
          </div>
          <div className="kv-list">
            {ksemActive || inv.ac_voltage_l1_v === null ? (
              <>
                <div className="kv-item"><div className="kv-label">L1 {t.current}</div><div className="kv-val">{acIdle ? '—' : fmtNum(inv.ac_current_l1_a, 2, 'A')}</div></div>
                <div className="kv-item"><div className="kv-label">L2 {t.current}</div><div className="kv-val">{acIdle ? '—' : fmtNum(inv.ac_current_l2_a, 2, 'A')}</div></div>
                <div className="kv-item"><div className="kv-label">L3 {t.current}</div><div className="kv-val">{acIdle ? '—' : fmtNum(inv.ac_current_l3_a, 2, 'A')}</div></div>
              </>
            ) : (
              <>
                <div className="kv-item"><div className="kv-label">L1 {t.voltageCurrent}</div><div className="kv-val">{fmtNum(inv.ac_voltage_l1_v, 1, 'V')} / {acIdle ? '—' : fmtNum(inv.ac_current_l1_a, 2, 'A')}</div></div>
                <div className="kv-item"><div className="kv-label">L2 {t.voltageCurrent}</div><div className="kv-val">{fmtNum(inv.ac_voltage_l2_v, 1, 'V')} / {acIdle ? '—' : fmtNum(inv.ac_current_l2_a, 2, 'A')}</div></div>
                <div className="kv-item"><div className="kv-label">L3 {t.voltageCurrent}</div><div className="kv-val">{fmtNum(inv.ac_voltage_l3_v, 1, 'V')} / {acIdle ? '—' : fmtNum(inv.ac_current_l3_a, 2, 'A')}</div></div>
              </>
            )}
            <div className="kv-item"><div className="kv-label">{t.apparentPower}</div><div className="kv-val">{acIdle ? '—' : fmtNum(inv.ac_va, 0, 'VA')}</div></div>
            <div className="kv-item"><div className="kv-label">{t.reactivePower}</div><div className="kv-val">{acIdle ? '—' : fmtNum(inv.ac_var, 0, 'var')}</div></div>
            <div className="kv-item"><div className="kv-label">{t.totalEnergyAc}</div><div className="kv-val">{fmtKWh(inv.ac_energy_wh, 1)}</div></div>
          </div>
        </div>
      </div>
    </>
  );
}
