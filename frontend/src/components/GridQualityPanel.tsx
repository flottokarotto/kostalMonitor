import { useEffect, useState } from 'react';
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
import { ShieldCheck, Zap } from 'lucide-react';
import { api, type En50160PhaseVoltage, type GridQualityResponse } from '../api';
import { fmtNum, fmtTimeAxis, fmtTimestampFull } from '../format';
import { useI18n } from '../i18n';

interface GridQualityPanelProps {
  paused?: boolean;
}

const PQ_RANGES: Array<{ id: string; label: string; ms: number }> = [
  { id: '24h', label: '24h', ms: 24 * 60 * 60_000 },
  { id: '7d', label: '7d', ms: 7 * 24 * 60 * 60_000 },
  { id: '30d', label: '30d', ms: 30 * 24 * 60 * 60_000 },
];

export function GridQualityPanel({ paused = false }: GridQualityPanelProps) {
  const { lang, t } = useI18n();
  const [windowMs, setWindowMs] = useState<number>(24 * 60 * 60_000);
  const [data, setData] = useState<GridQualityResponse | null>(null);
  const [loading, setLoading] = useState<boolean>(true);
  const [err, setErr] = useState<string | null>(null);

  useEffect(() => {
    let cancelled = false;
    const load = () => {
      const to = Date.now();
      const from = to - windowMs;
      api
        .gridQuality(from, to)
        .then((res) => {
          if (!cancelled) {
            setData(res);
            setErr(null);
            setLoading(false);
          }
        })
        .catch((e) => {
          if (!cancelled) {
            setErr(e instanceof Error ? e.message : 'Grid quality request failed');
            setLoading(false);
          }
        });
    };

    setLoading(true);
    load();

    if (paused) {
      return () => {
        cancelled = true;
      };
    }

    const timer = window.setInterval(load, 60_000);
    return () => {
      cancelled = true;
      window.clearInterval(timer);
    };
  }, [windowMs, paused]);

  const hasData = (data?.en50160.buckets_10m_count ?? 0) > 0;
  const en = data?.en50160;
  const imp = data?.impedance;
  const asym = data?.phase_asymmetry;
  const tl = data?.timeline ?? [];

  const voltageRows: Array<{ label: string; v: En50160PhaseVoltage }> = en
    ? [
        { label: 'L1–N', v: en.voltages.l1 },
        { label: 'L2–N', v: en.voltages.l2 },
        { label: 'L3–N', v: en.voltages.l3 },
      ]
    : [];

  type TolBadge = { cls: 'ok' | 'warn' | 'err' | ''; label: string };

  const evalMaxTolerance = (val: number | null, okMax: number, warnMax: number): TolBadge => {
    if (val === null || !Number.isFinite(val)) return { cls: '', label: '—' };
    if (val <= okMax) return { cls: 'ok', label: t.pqInSpec };
    if (val <= warnMax) return { cls: 'warn', label: t.pqElevated };
    return { cls: 'err', label: t.pqHigh };
  };

  const rlTol: TolBadge = imp ? evalMaxTolerance(imp.r_l_mohm, 240, 400) : { cls: '', label: '—' };
  const rlnTol: TolBadge = imp ? evalMaxTolerance(imp.r_ln_mohm, 400, 800) : { cls: '', label: '—' };
  const rnTol: TolBadge = imp ? evalMaxTolerance(imp.r_n_mohm, 160, 350) : { cls: '', label: '—' };

  const impOverallTol: TolBadge = (() => {
    const all = [rlTol, rlnTol, rnTol].filter((b) => b.cls !== '');
    if (all.length === 0) return { cls: '', label: t.pqNoData };
    if (all.some((b) => b.cls === 'err')) return { cls: 'err', label: t.pqHigh };
    if (all.some((b) => b.cls === 'warn')) return { cls: 'warn', label: t.pqElevated };
    return { cls: 'ok', label: t.pqInSpec };
  })();

  const asymTol: TolBadge = (() => {
    if (!asym || !hasData) return { cls: '', label: t.pqNoData };
    if (asym.max_spread_w > 4600 || asym.max_spread_a > 20.0) return { cls: 'err', label: t.pqOutOfSpec };
    if (asym.max_spread_w > 3680 || asym.max_spread_a > 16.0) return { cls: 'warn', label: t.pqNearLimit };
    return { cls: 'ok', label: t.pqInSpec };
  })();

  const rmsChartOk =
    hasData &&
    !!en &&
    en.voltages.l1.compliant &&
    en.voltages.l2.compliant &&
    en.voltages.l3.compliant &&
    en.unbalance.compliant;

  return (
    <div style={{ marginTop: '1rem' }}>
      <div className="panel" style={{ marginBottom: '1rem' }}>
        <div className="panel-header" style={{ marginBottom: 0, flexWrap: 'wrap', gap: '0.6rem' }}>
          <div>
            <h2 className="panel-title">
              <ShieldCheck size={16} color={hasData && en?.compliant ? '#22c55e' : '#38bdf8'} />
              {t.pqTitle}
            </h2>
            <div className="panel-meta" style={{ marginTop: '0.2rem' }}>{t.pqSub}</div>
          </div>

          <div style={{ display: 'flex', alignItems: 'center', gap: '0.6rem', flexWrap: 'wrap' }}>
            {data && (
              <>
                <span className="panel-meta">
                  {data.sample_count.toLocaleString(lang === 'de' ? 'de-DE' : 'en-GB')} {t.pqSamples} · {data.en50160.buckets_10m_count} {t.pqBuckets10m}
                </span>
                <span className={`badge ${!hasData ? '' : en?.compliant ? 'ok' : 'err'}`}>
                  {!hasData ? t.pqNoData : en?.compliant ? t.pqCompliant : t.pqNonCompliant}
                </span>
              </>
            )}
            <div className="seg">
              {PQ_RANGES.map((r) => (
                <button
                  key={r.id}
                  type="button"
                  className={`seg-btn ${windowMs === r.ms ? 'active' : ''}`}
                  onClick={() => setWindowMs(r.ms)}
                >
                  {r.label}
                </button>
              ))}
            </div>
          </div>
        </div>
      </div>

      {err && <div className="error-banner">{err}</div>}

      {loading && !data ? (
        <div className="panel" style={{ textAlign: 'center', color: 'var(--text-muted)', padding: '1.75rem' }}>
          {t.pqLoading}
        </div>
      ) : data && en && imp && asym ? (
        <div className="panel-grid">
          <div className="panel col-6">
            <div className="panel-header">
              <h2 className="panel-title">{t.pqTableTitle}</h2>
              <span className="panel-meta">{en.buckets_10s_count} × 10 s</span>
            </div>
            <div className="table-scroll">
              <table className="data-table">
                <thead>
                  <tr>
                    <th>{t.pqMetric}</th>
                    <th>{t.pqLimit}</th>
                    <th>P05 / Ø / P95</th>
                    <th>{t.pqMinMax}</th>
                    <th>{t.pqInBand}</th>
                    <th>{t.pqStatus}</th>
                  </tr>
                </thead>
                <tbody>
                  {voltageRows.map(({ label, v }) => (
                    <tr key={label}>
                      <td><strong>{label}</strong></td>
                      <td style={{ color: 'var(--text-muted)' }}>207–253 V (≥95%)</td>
                      <td style={{ fontVariantNumeric: 'tabular-nums' }}>
                        {v.p05_v.toFixed(1)} / {v.avg_v.toFixed(1)} / {v.p95_v.toFixed(1)} V
                      </td>
                      <td style={{ fontVariantNumeric: 'tabular-nums' }}>
                        {v.min_v.toFixed(1)} / {v.max_v.toFixed(1)} V
                      </td>
                      <td style={{ fontVariantNumeric: 'tabular-nums' }}>{v.in_band_pct.toFixed(1)}%</td>
                      <td>
                        <span className={`badge ${!hasData ? '' : v.compliant ? 'ok' : 'err'}`}>
                          {!hasData ? '—' : v.compliant ? t.pqInSpec : t.pqOutOfSpec}
                        </span>
                      </td>
                    </tr>
                  ))}
                  <tr>
                    <td><strong>{t.pqUnbalance}</strong></td>
                    <td style={{ color: 'var(--text-muted)' }}>≤ 2.0 % (≥95%)</td>
                    <td style={{ fontVariantNumeric: 'tabular-nums' }}>
                      — / {en.unbalance.avg_pct.toFixed(2)} / {en.unbalance.p95_pct.toFixed(2)} %
                    </td>
                    <td style={{ fontVariantNumeric: 'tabular-nums' }}>
                      0.00 / {en.unbalance.max_pct.toFixed(2)} %
                    </td>
                    <td style={{ fontVariantNumeric: 'tabular-nums' }}>{en.unbalance.in_band_pct.toFixed(1)}%</td>
                    <td>
                      <span className={`badge ${!hasData ? '' : en.unbalance.compliant ? 'ok' : 'err'}`}>
                        {!hasData ? '—' : en.unbalance.compliant ? t.pqInSpec : t.pqOutOfSpec}
                      </span>
                    </td>
                  </tr>
                  <tr>
                    <td><strong>{t.frequency}</strong></td>
                    <td style={{ color: 'var(--text-muted)' }}>49.5–50.5 Hz (≥99.5%)</td>
                    <td style={{ fontVariantNumeric: 'tabular-nums' }}>
                      {en.frequency.p005_hz.toFixed(3)} / {en.frequency.avg_hz.toFixed(4)} / {en.frequency.p995_hz.toFixed(3)}
                    </td>
                    <td style={{ fontVariantNumeric: 'tabular-nums' }}>
                      {en.frequency.min_hz.toFixed(3)} / {en.frequency.max_hz.toFixed(3)}
                    </td>
                    <td style={{ fontVariantNumeric: 'tabular-nums' }}>
                      {en.frequency.in_band_pct.toFixed(1)}% ({t.pqTightBand}: {en.frequency.in_tight_pct.toFixed(1)}%)
                    </td>
                    <td>
                      <span className={`badge ${en.buckets_10s_count === 0 ? '' : en.frequency.compliant ? 'ok' : 'err'}`}>
                        {en.buckets_10s_count === 0 ? '—' : en.frequency.compliant ? t.pqInSpec : t.pqOutOfSpec}
                      </span>
                    </td>
                  </tr>
                </tbody>
              </table>
            </div>
          </div>

          <div className="panel col-6">
            <div className="panel-header">
              <div>
                <h2 className="panel-title">
                  <Zap size={16} color="#f59e0b" />
                  {t.pqImpTitle}
                </h2>
                <div className="panel-meta" style={{ marginTop: '0.15rem' }}>{t.pqImpSub}</div>
              </div>
              <span className={`badge ${impOverallTol.cls}`}>{impOverallTol.label}</span>
            </div>

            <div className="pq-mini-grid">
              <div className="pq-mini-tile">
                <div className="pq-mini-label" style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', gap: '0.35rem' }}>
                  <span>{t.pqImpRL}</span>
                  <span className={`badge ${rlTol.cls}`}>{rlTol.label}</span>
                </div>
                <div className="pq-mini-value">{imp.r_l_mohm !== null ? `${imp.r_l_mohm.toFixed(0)} mΩ` : '—'}</div>
                <div className="pq-mini-sub">{imp.steps_3p} {t.pqImpSteps} · {t.pqIecRef} ≤ 240 mΩ</div>
              </div>
              <div className="pq-mini-tile">
                <div className="pq-mini-label" style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', gap: '0.35rem' }}>
                  <span>{t.pqImpRLN}</span>
                  <span className={`badge ${rlnTol.cls}`}>{rlnTol.label}</span>
                </div>
                <div className="pq-mini-value">{imp.r_ln_mohm !== null ? `${imp.r_ln_mohm.toFixed(0)} mΩ` : '—'}</div>
                <div className="pq-mini-sub">{imp.steps_1p} {t.pqImpSteps} · {t.pqIecRef} ≤ 400 mΩ</div>
              </div>
              <div className="pq-mini-tile">
                <div className="pq-mini-label" style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', gap: '0.35rem' }}>
                  <span>{t.pqImpRN}</span>
                  <span className={`badge ${rnTol.cls}`}>{rnTol.label}</span>
                </div>
                <div className="pq-mini-value">{imp.r_n_mohm !== null ? `${imp.r_n_mohm.toFixed(0)} mΩ` : '—'}</div>
                <div className="pq-mini-sub">R_L+N − R_L · {t.pqIecRef} ≤ 160 mΩ</div>
              </div>
            </div>

            <div className="panel-meta" style={{ marginBottom: '0.6rem', fontVariantNumeric: 'tabular-nums' }}>
              L1: {fmtNum(imp.phases.l1.r_ln_mohm, 0, 'mΩ')} (n={imp.phases.l1.steps_1p}) ·{' '}
              L2: {fmtNum(imp.phases.l2.r_ln_mohm, 0, 'mΩ')} (n={imp.phases.l2.steps_1p}) ·{' '}
              L3: {fmtNum(imp.phases.l3.r_ln_mohm, 0, 'mΩ')} (n={imp.phases.l3.steps_1p})
            </div>

            {imp.recent_steps.length === 0 ? (
              <div style={{ fontSize: '0.8rem', color: 'var(--text-muted)', padding: '0.5rem 0' }}>
                {t.pqImpNoSteps}
              </div>
            ) : (
              <div className="table-scroll">
                <table className="data-table">
                  <thead>
                    <tr>
                      <th>{t.pqImpStepTime}</th>
                      <th>{t.pqImpStepType}</th>
                      <th>ΔI</th>
                      <th>ΔU</th>
                      <th>R</th>
                    </tr>
                  </thead>
                  <tbody>
                    {imp.recent_steps.slice(0, 5).map((s, idx) => (
                      <tr key={`${s.ts_ms}-${idx}`}>
                        <td style={{ fontVariantNumeric: 'tabular-nums' }}>{fmtTimestampFull(s.ts_ms, lang)}</td>
                        <td><span className="badge">{s.kind} · {s.channel}</span></td>
                        <td style={{ fontVariantNumeric: 'tabular-nums' }}>{s.delta_i_a >= 0 ? '+' : ''}{s.delta_i_a.toFixed(1)} A</td>
                        <td style={{ fontVariantNumeric: 'tabular-nums' }}>{s.delta_v_v >= 0 ? '+' : ''}{s.delta_v_v.toFixed(2)} V</td>
                        <td style={{ fontVariantNumeric: 'tabular-nums' }}><strong>{s.r_mohm.toFixed(0)} mΩ</strong></td>
                      </tr>
                    ))}
                  </tbody>
                </table>
              </div>
            )}
          </div>

          <div className="panel col-6">
            <div className="panel-header">
              <div>
                <h2 className="panel-title">{t.pqAsymTitle}</h2>
                <div className="panel-meta" style={{ marginTop: '0.15rem' }}>{t.pqAsymSub} · {t.pqVdeLimit}</div>
              </div>
              <div style={{ display: 'flex', alignItems: 'center', gap: '0.5rem', flexWrap: 'wrap' }}>
                <span className="panel-meta" style={{ fontVariantNumeric: 'tabular-nums' }}>
                  {t.pqAsymMaxSpread}: {asym.max_spread_w.toFixed(0)} W ({asym.max_spread_a.toFixed(1)} A)
                </span>
                <span className={`badge ${asymTol.cls}`}>{asymTol.label}</span>
              </div>
            </div>

            <div className="share-bar" aria-label={t.pqAsymTitle}>
              <div className="share-seg" style={{ width: `${asym.l1_share_pct}%`, background: '#f59e0b' }} />
              <div className="share-seg" style={{ width: `${asym.l2_share_pct}%`, background: '#38bdf8' }} />
              <div className="share-seg" style={{ width: `${asym.l3_share_pct}%`, background: '#a78bfa' }} />
            </div>

            <div className="pq-phase-legend">
              <span className="pq-phase-item">
                <span className="pq-phase-dot" style={{ background: '#f59e0b' }} />
                <strong>L1: {asym.l1_share_pct.toFixed(1)}%</strong> ({t.pqAsymAvgPeak}: {asym.l1_avg_w.toFixed(0)} / {asym.l1_max_w.toFixed(0)} W)
              </span>
              <span className="pq-phase-item">
                <span className="pq-phase-dot" style={{ background: '#38bdf8' }} />
                <strong>L2: {asym.l2_share_pct.toFixed(1)}%</strong> ({t.pqAsymAvgPeak}: {asym.l2_avg_w.toFixed(0)} / {asym.l2_max_w.toFixed(0)} W)
              </span>
              <span className="pq-phase-item">
                <span className="pq-phase-dot" style={{ background: '#a78bfa' }} />
                <strong>L3: {asym.l3_share_pct.toFixed(1)}%</strong> ({t.pqAsymAvgPeak}: {asym.l3_avg_w.toFixed(0)} / {asym.l3_max_w.toFixed(0)} W)
              </span>
            </div>

            <div className="chart-box compact">
              <ResponsiveContainer width="100%" height="100%">
                <AreaChart data={tl}>
                  <CartesianGrid stroke="rgba(148,163,184,0.12)" strokeDasharray="3 3" />
                  <XAxis
                    dataKey="ts_ms"
                    type="number"
                    domain={['dataMin', 'dataMax']}
                    tickFormatter={(v) => fmtTimeAxis(Number(v), windowMs, lang)}
                    stroke="#94a3b8"
                    fontSize={11}
                  />
                  <YAxis stroke="#94a3b8" fontSize={11} domain={[0, 100]} tickFormatter={(v) => `${v}%`} />
                  <Tooltip
                    contentStyle={{ background: '#0f172a', border: '1px solid rgba(148,163,184,0.25)', borderRadius: 10, fontSize: 12 }}
                    labelFormatter={(v) => fmtTimestampFull(Number(v), lang)}
                    formatter={(v: unknown, n: string) => [typeof v === 'number' ? `${v.toFixed(1)} %` : String(v), n]}
                  />
                  <Legend wrapperStyle={{ fontSize: 12 }} />
                  <Area type="monotone" dataKey="l1_share_pct" name="L1" stackId="1" stroke="#f59e0b" fill="rgba(245,158,11,0.45)" isAnimationActive={false} />
                  <Area type="monotone" dataKey="l2_share_pct" name="L2" stackId="1" stroke="#38bdf8" fill="rgba(56,189,248,0.45)" isAnimationActive={false} />
                  <Area type="monotone" dataKey="l3_share_pct" name="L3" stackId="1" stroke="#a78bfa" fill="rgba(167,139,250,0.45)" isAnimationActive={false} />
                </AreaChart>
              </ResponsiveContainer>
            </div>
          </div>

          <div className="panel col-6">
            <div className="panel-header">
              <div>
                <h2 className="panel-title">{t.pqRmsChartTitle}</h2>
                <div className="panel-meta" style={{ marginTop: '0.15rem' }}>{t.pqRmsChartSub}</div>
              </div>
              <div style={{ display: 'flex', alignItems: 'center', gap: '0.5rem', flexWrap: 'wrap' }}>
                <span className="panel-meta">{tl.length} {t.points}</span>
                <span className={`badge ${!hasData ? '' : rmsChartOk ? 'ok' : 'err'}`}>
                  {!hasData ? t.pqNoData : rmsChartOk ? t.pqInSpec : t.pqOutOfSpec}
                </span>
              </div>
            </div>

            <div className="chart-box compact">
              <ResponsiveContainer width="100%" height="100%">
                <LineChart data={tl}>
                  <CartesianGrid stroke="rgba(148,163,184,0.12)" strokeDasharray="3 3" />
                  <XAxis
                    dataKey="ts_ms"
                    type="number"
                    domain={['dataMin', 'dataMax']}
                    tickFormatter={(v) => fmtTimeAxis(Number(v), windowMs, lang)}
                    stroke="#94a3b8"
                    fontSize={11}
                  />
                  <YAxis yAxisId="v" stroke="#94a3b8" fontSize={11} domain={['auto', 'auto']} tickFormatter={(v) => `${v} V`} />
                  <YAxis yAxisId="u" orientation="right" stroke="#fb7185" fontSize={11} domain={[0, (max: number) => Math.max(2.5, Math.ceil(max * 1.2 * 2) / 2)]} tickFormatter={(v) => `${v}%`} />
                  <ReferenceLine yAxisId="v" y={230} stroke="rgba(148,163,184,0.35)" strokeDasharray="4 4" />
                  <ReferenceLine yAxisId="u" y={2.0} stroke="rgba(244,63,94,0.45)" strokeDasharray="4 4" />
                  <Tooltip
                    contentStyle={{ background: '#0f172a', border: '1px solid rgba(148,163,184,0.25)', borderRadius: 10, fontSize: 12 }}
                    labelFormatter={(v) => fmtTimestampFull(Number(v), lang)}
                    formatter={(v: unknown, n: string) => [
                      typeof v === 'number' ? (n === t.pqUnbalance ? `${v.toFixed(2)} %` : `${v.toFixed(2)} V`) : String(v),
                      n,
                    ]}
                  />
                  <Legend wrapperStyle={{ fontSize: 12 }} />
                  <Line yAxisId="v" type="monotone" dataKey="l1_v" name="L1-N" stroke="#f59e0b" strokeWidth={2} dot={false} isAnimationActive={false} />
                  <Line yAxisId="v" type="monotone" dataKey="l2_v" name="L2-N" stroke="#38bdf8" strokeWidth={2} dot={false} isAnimationActive={false} />
                  <Line yAxisId="v" type="monotone" dataKey="l3_v" name="L3-N" stroke="#a78bfa" strokeWidth={2} dot={false} isAnimationActive={false} />
                  <Line yAxisId="u" type="monotone" dataKey="unbalance_pct" name={t.pqUnbalance} stroke="#fb7185" strokeWidth={1.8} strokeDasharray="4 3" dot={false} isAnimationActive={false} />
                </LineChart>
              </ResponsiveContainer>
            </div>
          </div>
        </div>
      ) : null}
    </div>
  );
}
