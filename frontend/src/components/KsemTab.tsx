import {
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
import { Activity, Zap } from 'lucide-react';
import type { KsemPhasesResponse, LiveSnapshot } from '../api';
import { avgLineToLineVoltage, fmtKWh, fmtNum, fmtPower, fmtPowerFactor, fmtTimeAxis, fmtTimestampFull } from '../format';
import { useI18n } from '../i18n';
import { GridQualityPanel } from './GridQualityPanel';
import { PhasorDiagram } from './PhasorDiagram';

interface KsemTabProps {
  live: LiveSnapshot;
  phases: KsemPhasesResponse | null;
  rangeMs: number;
  paused?: boolean;
}

export function KsemTab({ live, phases, rangeMs, paused = false }: KsemTabProps) {
  const { lang, t } = useI18n();
  const k = live.ksem;
  const pts = phases?.points ?? [];
  const cards = [
    { label: `${t.phase} L1`, data: k.l1, color: 'var(--phase-1)' },
    { label: `${t.phase} L2`, data: k.l2, color: 'var(--phase-2)' },
    { label: `${t.phase} L3`, data: k.l3, color: 'var(--phase-3)' },
  ];

  return (
    <>
      <section className="phase-grid">
        {cards.map((c) => (
          <div key={c.label} className="kpi-card" style={{ ['--accent' as string]: c.color }}>
            <div className="kpi-head">
              <span>{c.label}</span>
              <Zap size={15} color={c.color} />
            </div>
            <div className="kpi-value">{fmtPower(c.data.power_w)}</div>
            <div className="kpi-sub">
              {fmtNum(c.data.voltage_v, 1, 'V')} · {fmtNum(c.data.current_a, 2, 'A')} · cos φ {fmtPowerFactor(c.data.pf, c.data.power_w, c.data.va ?? 0, c.data.var ?? 0, Math.abs(c.data.current_a), t.inductive, t.capacitive)}
            </div>
          </div>
        ))}
      </section>

      <div className="panel-grid">
        <div className="col-12">
          <PhasorDiagram
            title={t.phasorKsemEmbeddedTitle}
            subtitle={t.phasorKsemEmbeddedSub}
            connected={live.stats.ksem.connected}
            apparentVA={k.total_va}
            realW={k.total_power_w}
            reactiveVAR={k.total_var}
            powerFactor={k.total_pf}
            frequencyHz={k.freq_hz}
            phases={[
              { label: '1', voltageV: k.l1.voltage_v, currentA: k.l1.current_a, powerW: k.l1.power_w, reactiveVAR: k.l1.var, pf: k.l1.pf },
              { label: '2', voltageV: k.l2.voltage_v, currentA: k.l2.current_a, powerW: k.l2.power_w, reactiveVAR: k.l2.var, pf: k.l2.pf },
              { label: '3', voltageV: k.l3.voltage_v, currentA: k.l3.current_a, powerW: k.l3.power_w, reactiveVAR: k.l3.var, pf: k.l3.pf },
            ]}
          />
        </div>

        <div className="panel col-6">
          <div className="panel-header">
            <h2 className="panel-title">{t.phasePowerTitle}</h2>
            <span className="panel-meta">{pts.length} {t.points}</span>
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
                <ReferenceLine y={0} stroke="rgba(148,163,184,0.4)" />
                <Tooltip
                  contentStyle={{ background: '#0f172a', border: '1px solid rgba(148,163,184,0.25)', borderRadius: 10, fontSize: 12 }}
                  labelFormatter={(v) => fmtTimestampFull(Number(v), lang)}
                  formatter={(v: unknown, n: string) => [typeof v === 'number' ? `${v.toFixed(1)} W` : String(v), n]}
                />
                <Legend wrapperStyle={{ fontSize: 12 }} />
                <Line type="monotone" dataKey="l1_w" name="L1" stroke="#f59e0b" strokeWidth={2} dot={false} isAnimationActive={false} connectNulls />
                <Line type="monotone" dataKey="l2_w" name="L2" stroke="#38bdf8" strokeWidth={2} dot={false} isAnimationActive={false} connectNulls />
                <Line type="monotone" dataKey="l3_w" name="L3" stroke="#a78bfa" strokeWidth={2} dot={false} isAnimationActive={false} connectNulls />
              </LineChart>
            </ResponsiveContainer>
          </div>
        </div>

        <div className="panel col-6">
          <div className="panel-header">
            <h2 className="panel-title">{t.phaseVoltageTitle}</h2>
            <span className="panel-meta">L-L Ø {fmtNum(avgLineToLineVoltage(k.voltage_ll_v, k.l1.voltage_v, k.l2.voltage_v, k.l3.voltage_v), 1, 'V')}</span>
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
                <YAxis stroke="#94a3b8" fontSize={11} domain={['auto', 'auto']} tickFormatter={(v) => `${v} V`} />
                <ReferenceLine y={230} stroke="rgba(148,163,184,0.4)" strokeDasharray="4 4" />
                <Tooltip
                  contentStyle={{ background: '#0f172a', border: '1px solid rgba(148,163,184,0.25)', borderRadius: 10, fontSize: 12 }}
                  labelFormatter={(v) => fmtTimestampFull(Number(v), lang)}
                  formatter={(v: unknown, n: string) => [typeof v === 'number' ? `${v.toFixed(1)} V` : String(v), n]}
                />
                <Legend wrapperStyle={{ fontSize: 12 }} />
                <Line type="monotone" dataKey="l1_v" name="L1-N" stroke="#f59e0b" strokeWidth={2} dot={false} isAnimationActive={false} connectNulls />
                <Line type="monotone" dataKey="l2_v" name="L2-N" stroke="#38bdf8" strokeWidth={2} dot={false} isAnimationActive={false} connectNulls />
                <Line type="monotone" dataKey="l3_v" name="L3-N" stroke="#a78bfa" strokeWidth={2} dot={false} isAnimationActive={false} connectNulls />
              </LineChart>
            </ResponsiveContainer>
          </div>
        </div>

        <div className="panel col-12">
          <div className="panel-header">
            <h2 className="panel-title">
              <Activity size={16} color="#10b981" />
              {t.gridFreqTitle}
            </h2>
            <span className="panel-meta">{t.currentLabel}: {fmtNum(k.freq_hz, 3, 'Hz')}</span>
          </div>
          <div className="chart-box compact">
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
                <YAxis stroke="#94a3b8" fontSize={11} domain={[49.85, 50.15]} tickFormatter={(v) => `${Number(v).toFixed(2)} Hz`} />
                <ReferenceLine y={50} stroke="rgba(16,185,129,0.5)" strokeDasharray="4 4" />
                <Tooltip
                  contentStyle={{ background: '#0f172a', border: '1px solid rgba(148,163,184,0.25)', borderRadius: 10, fontSize: 12 }}
                  labelFormatter={(v) => fmtTimestampFull(Number(v), lang)}
                  formatter={(v: unknown) => [typeof v === 'number' ? `${v.toFixed(3)} Hz` : String(v), t.frequency]}
                />
                <Line type="monotone" dataKey="freq_hz" name={t.frequency} stroke="#10b981" strokeWidth={2} dot={false} isAnimationActive={false} connectNulls />
              </LineChart>
            </ResponsiveContainer>
          </div>
        </div>

        <div className="panel col-12">
          <div className="panel-header">
            <h2 className="panel-title">{t.countersAndQuality}</h2>
          </div>
          <div className="kv-list">
            <div className="kv-item"><div className="kv-label">{t.totalImport}</div><div className="kv-val">{fmtKWh(k.total_imp_wh, 2)}</div></div>
            <div className="kv-item"><div className="kv-label">{t.totalExport}</div><div className="kv-val">{fmtKWh(k.total_exp_wh, 2)}</div></div>
            <div className="kv-item"><div className="kv-label">{t.totalRealPower}</div><div className="kv-val">{fmtPower(k.total_power_w)}</div></div>
            <div className="kv-item"><div className="kv-label">{t.apparentPower}</div><div className="kv-val">{fmtNum(k.total_va, 0, 'VA')}</div></div>
            <div className="kv-item"><div className="kv-label">{t.reactivePower}</div><div className="kv-val">{fmtNum(k.total_var, 0, 'var')}</div></div>
            <div className="kv-item"><div className="kv-label">{t.powerFactorCosPhi}</div><div className="kv-val">{fmtPowerFactor(k.total_pf, k.total_power_w, k.total_va, k.total_var, Math.max(Math.abs(k.l1.current_a), Math.abs(k.l2.current_a), Math.abs(k.l3.current_a)), t.inductive, t.capacitive)}</div></div>
          </div>
        </div>
      </div>

      <GridQualityPanel paused={paused} />
    </>
  );
}
