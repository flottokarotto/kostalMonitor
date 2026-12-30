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
import { fmtKWh, fmtNum, fmtPower, fmtTimeAxis, fmtTimestampFull } from '../format';
import { PhasorDiagram } from './PhasorDiagram';

interface KsemTabProps {
  live: LiveSnapshot;
  phases: KsemPhasesResponse | null;
  rangeMs: number;
}

export function KsemTab({ live, phases, rangeMs }: KsemTabProps) {
  const k = live.ksem;
  const pts = phases?.points ?? [];
  const cards = [
    { label: 'Phase L1', data: k.l1, color: 'var(--phase-1)' },
    { label: 'Phase L2', data: k.l2, color: 'var(--phase-2)' },
    { label: 'Phase L3', data: k.l3, color: 'var(--phase-3)' },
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
              {fmtNum(c.data.voltage_v, 1, 'V')} · {fmtNum(c.data.current_a, 2, 'A')} · cos φ {fmtNum(c.data.pf, 3)}
            </div>
          </div>
        ))}
      </section>

      <div className="panel-grid">
        <div className="col-12">
          <PhasorDiagram
            title="Status: Netz (KSEM G2)"
            subtitle="Exakte 4-Quadranten-Phasenwinkel aus P & Q je Außenleiter"
            statusLabel={live.stats.ksem.connected ? 'Operational' : 'Offline'}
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
            <h2 className="panel-title">Phasenleistung (L1 / L2 / L3)</h2>
            <span className="panel-meta">{pts.length} Punkte</span>
          </div>
          <div className="chart-box">
            <ResponsiveContainer width="100%" height="100%">
              <LineChart data={pts}>
                <CartesianGrid stroke="rgba(148,163,184,0.12)" strokeDasharray="3 3" />
                <XAxis
                  dataKey="ts_ms"
                  type="number"
                  domain={['dataMin', 'dataMax']}
                  tickFormatter={(v) => fmtTimeAxis(Number(v), rangeMs)}
                  stroke="#94a3b8"
                  fontSize={11}
                />
                <YAxis stroke="#94a3b8" fontSize={11} tickFormatter={(v) => `${v} W`} />
                <ReferenceLine y={0} stroke="rgba(148,163,184,0.4)" />
                <Tooltip
                  contentStyle={{ background: '#0f172a', border: '1px solid rgba(148,163,184,0.25)', borderRadius: 10, fontSize: 12 }}
                  labelFormatter={(v) => fmtTimestampFull(Number(v))}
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
            <h2 className="panel-title">Phasenspannungen (L-N)</h2>
            <span className="panel-meta">L-L Ø {fmtNum(k.voltage_ll_v, 1, 'V')}</span>
          </div>
          <div className="chart-box">
            <ResponsiveContainer width="100%" height="100%">
              <LineChart data={pts}>
                <CartesianGrid stroke="rgba(148,163,184,0.12)" strokeDasharray="3 3" />
                <XAxis
                  dataKey="ts_ms"
                  type="number"
                  domain={['dataMin', 'dataMax']}
                  tickFormatter={(v) => fmtTimeAxis(Number(v), rangeMs)}
                  stroke="#94a3b8"
                  fontSize={11}
                />
                <YAxis stroke="#94a3b8" fontSize={11} domain={['auto', 'auto']} tickFormatter={(v) => `${v} V`} />
                <ReferenceLine y={230} stroke="rgba(148,163,184,0.4)" strokeDasharray="4 4" />
                <Tooltip
                  contentStyle={{ background: '#0f172a', border: '1px solid rgba(148,163,184,0.25)', borderRadius: 10, fontSize: 12 }}
                  labelFormatter={(v) => fmtTimestampFull(Number(v))}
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
              Netzfrequenz (hochauflösend)
            </h2>
            <span className="panel-meta">Aktuell: {fmtNum(k.freq_hz, 3, 'Hz')}</span>
          </div>
          <div className="chart-box compact">
            <ResponsiveContainer width="100%" height="100%">
              <LineChart data={pts}>
                <CartesianGrid stroke="rgba(148,163,184,0.12)" strokeDasharray="3 3" />
                <XAxis
                  dataKey="ts_ms"
                  type="number"
                  domain={['dataMin', 'dataMax']}
                  tickFormatter={(v) => fmtTimeAxis(Number(v), rangeMs)}
                  stroke="#94a3b8"
                  fontSize={11}
                />
                <YAxis stroke="#94a3b8" fontSize={11} domain={[49.85, 50.15]} tickFormatter={(v) => `${Number(v).toFixed(2)} Hz`} />
                <ReferenceLine y={50} stroke="rgba(16,185,129,0.5)" strokeDasharray="4 4" />
                <Tooltip
                  contentStyle={{ background: '#0f172a', border: '1px solid rgba(148,163,184,0.25)', borderRadius: 10, fontSize: 12 }}
                  labelFormatter={(v) => fmtTimestampFull(Number(v))}
                  formatter={(v: unknown) => [typeof v === 'number' ? `${v.toFixed(3)} Hz` : String(v), 'Frequenz']}
                />
                <Line type="monotone" dataKey="freq_hz" name="Frequenz" stroke="#10b981" strokeWidth={2} dot={false} isAnimationActive={false} connectNulls />
              </LineChart>
            </ResponsiveContainer>
          </div>
        </div>

        <div className="panel col-12">
          <div className="panel-header">
            <h2 className="panel-title">Zählerstände &amp; Leistungsqualität</h2>
          </div>
          <div className="kv-list">
            <div className="kv-item"><div className="kv-label">Netzbezug gesamt</div><div className="kv-val">{fmtKWh(k.total_imp_wh, 2)}</div></div>
            <div className="kv-item"><div className="kv-label">Netzeinspeisung gesamt</div><div className="kv-val">{fmtKWh(k.total_exp_wh, 2)}</div></div>
            <div className="kv-item"><div className="kv-label">Wirkleistung gesamt</div><div className="kv-val">{fmtPower(k.total_power_w)}</div></div>
            <div className="kv-item"><div className="kv-label">Scheinleistung</div><div className="kv-val">{fmtNum(k.total_va, 0, 'VA')}</div></div>
            <div className="kv-item"><div className="kv-label">Blindleistung</div><div className="kv-val">{fmtNum(k.total_var, 0, 'var')}</div></div>
            <div className="kv-item"><div className="kv-label">Leistungsfaktor (cos φ)</div><div className="kv-val">{fmtNum(k.total_pf, 3)}</div></div>
          </div>
        </div>
      </div>
    </>
  );
}
