import { useEffect, useRef, useState } from 'react';
import {
  Activity,
  AlertOctagon,
  AlertTriangle,
  Download,
  ListChecks,
  Radio,
  ShieldAlert,
} from 'lucide-react';
import {
  CartesianGrid,
  Line,
  LineChart,
  ReferenceLine,
  ResponsiveContainer,
  Tooltip,
  XAxis,
  YAxis,
} from 'recharts';
import {
  api,
  type EventItem,
  type EventsResponse,
  type EventTraceResponse,
  type SystemStatusResponse,
} from '../api';
import { fmtTimeAxis, fmtTimestampFull } from '../format';
import { useI18n, type Translations } from '../i18n';

// Disabled in production for safety; flip to true if demo waveform testing is needed again.
const SHOW_DEMO_BUTTON = false;

interface EventsTabProps {
  events: EventsResponse | null;
  status: SystemStatusResponse | null;
  rangeWindow: { from: number; to: number };
  onRefresh: () => void;
}

function eventTypeLabel(type: string, t: Translations): string {
  switch (type) {
    case 'over_voltage': return t.evTypeOverVoltage;
    case 'under_voltage': return t.evTypeUnderVoltage;
    case 'voltage_unbalance': return t.evTypeVoltageUnbalance;
    case 'over_frequency': return t.evTypeOverFrequency;
    case 'under_frequency': return t.evTypeUnderFrequency;
    case 'over_temp': return t.evTypeOverTemp;
    case 'inverter_fault': return t.evTypeInverterFault;
    case 'battery_alarm': return t.evTypeBatteryAlarm;
    case 'device_offline': return t.evTypeDeviceOffline;
    case 'demo_capture': return t.evTypeDemoCapture;
    case 'sunspec_inverter_event': return t.evTypeSunSpecInverter;
    case 'sunspec_mppt_event': return t.evTypeSunSpecMppt;
    case 'sunspec_meter_event': return t.evTypeSunSpecMeter;
    default: return type;
  }
}

function fmtDuration(ms: number): string {
  if (ms < 1000) return `${ms} ms`;
  if (ms < 60_000) return `${(ms / 1000).toFixed(1)} s`;
  const m = Math.floor(ms / 60_000);
  const s = Math.floor((ms % 60_000) / 1000);
  return `${m}m ${s}s`;
}

function fmtVal(val: number | null, unit: string): string {
  if (val === null || val === undefined) return '—';
  const dec = unit === 'Hz' ? 3 : unit === 'V' || unit === '%' || unit === '°C' ? 2 : 0;
  return unit ? `${val.toFixed(dec)} ${unit}` : val.toFixed(0);
}

export function EventsTab({ events, status, rangeWindow, onRefresh }: EventsTabProps) {
  const { lang, t } = useI18n();
  const [severityFilter, setSeverityFilter] = useState<'all' | 'warning' | 'critical'>('all');
  const [sourceFilter, setSourceFilter] = useState<'all' | 'ksem' | 'inverter'>('all');
  const [selectedId, setSelectedId] = useState<number | null>(null);
  const [trace, setTrace] = useState<EventTraceResponse | null>(null);
  const [traceLoading, setTraceLoading] = useState(false);
  const [demoBusy, setDemoBusy] = useState(false);
  const awaitingDemoRef = useRef<number | null>(null);
  const demoTimersRef = useRef<number[]>([]);

  const items: EventItem[] = (events?.events ?? []).filter((ev) => {
    if (severityFilter !== 'all' && ev.severity !== severityFilter) return false;
    if (sourceFilter !== 'all' && ev.source !== sourceFilter) return false;
    return true;
  });

  const selectedEvent = (events?.events ?? []).find((ev) => ev.id === selectedId) ?? null;
  const selectedHasTrace = selectedEvent?.has_trace ?? false;

  useEffect(() => {
    return () => {
      for (const id of demoTimersRef.current) window.clearTimeout(id);
      demoTimersRef.current = [];
    };
  }, []);

  useEffect(() => {
    const startedAt = awaitingDemoRef.current;
    if (startedAt === null || !events) return;
    const match = events.events.find(
      (ev) => ev.event_type === 'demo_capture' && ev.start_ts_ms >= startedAt - 5000
    );
    if (match) {
      setSelectedId(match.id);
      if (match.has_trace) {
        awaitingDemoRef.current = null;
      }
    }
  }, [events]);

  useEffect(() => {
    if (selectedId === null) {
      setTrace(null);
      return;
    }
    let cancelled = false;
    setTraceLoading(true);
    api
      .eventTrace(selectedId)
      .then((res) => {
        if (!cancelled) {
          setTrace(res);
          setTraceLoading(false);
        }
      })
      .catch(() => {
        if (!cancelled) {
          setTrace(null);
          setTraceLoading(false);
        }
      });
    return () => {
      cancelled = true;
    };
  }, [selectedId, selectedHasTrace]);

  const handleTriggerDemo = async () => {
    if (demoBusy) return;
    setDemoBusy(true);
    for (const id of demoTimersRef.current) window.clearTimeout(id);
    demoTimersRef.current = [];
    awaitingDemoRef.current = Date.now();
    try {
      const res = await api.triggerDemoEvent();
      const delays = res.mode === 'live' ? [1200, 3500, 6200] : [600, 1400];
      for (const ms of delays) {
        demoTimersRef.current.push(window.setTimeout(() => onRefresh(), ms));
      }
      demoTimersRef.current.push(
        window.setTimeout(() => setDemoBusy(false), res.mode === 'live' ? 5600 : 1200)
      );
    } catch {
      awaitingDemoRef.current = null;
      setDemoBusy(false);
    }
  };

  const thr = status?.config.event_thresholds;
  const exportFrom = Math.min(rangeWindow.from, events?.from_ms ?? rangeWindow.from);
  const exportTo = Math.max(rangeWindow.to, events?.to_ms ?? rangeWindow.to);

  const allEvents = events?.events ?? [];
  const totalWarnings = events?.summary.warning ?? 0;
  const totalCritical = events?.summary.critical ?? 0;
  const activeWarnings = allEvents.filter((ev) => ev.active && ev.severity !== 'critical').length;
  const activeCritical = allEvents.filter((ev) => ev.active && ev.severity === 'critical').length;
  const clearedWarnings = Math.max(0, totalWarnings - activeWarnings);
  const clearedCritical = Math.max(0, totalCritical - activeCritical);

  return (
    <>
      <div className="kpi-grid">
        <div className="kpi-card" style={{ ['--accent' as string]: (events?.summary.active ?? 0) > 0 ? '#f43f5e' : '#22c55e' }}>
          <div className="kpi-head">
            <span>{t.eventsActive}</span>
            <Activity size={15} color={(events?.summary.active ?? 0) > 0 ? '#f43f5e' : '#22c55e'} />
          </div>
          <div className="kpi-value">{events?.summary.active ?? 0}</div>
          <div className="kpi-sub">{t.eventsRawNote}</div>
        </div>

        <div className="kpi-card" style={{ ['--accent' as string]: '#38bdf8' }}>
          <div className="kpi-head">
            <span>{t.eventsTotal}</span>
            <ListChecks size={15} color="#38bdf8" />
          </div>
          <div className="kpi-value">{events?.summary.total ?? 0}</div>
          <div className="kpi-sub">
            {events ? `${fmtTimestampFull(events.from_ms, lang)} → ${fmtTimeAxis(events.to_ms, 60_000, lang)}` : '—'}
          </div>
        </div>

        <div className="kpi-card" style={{ ['--accent' as string]: activeWarnings > 0 ? '#f59e0b' : '#64748b' }}>
          <div className="kpi-head">
            <span>{t.eventsWarning}</span>
            <AlertTriangle size={15} color={activeWarnings > 0 ? '#f59e0b' : '#64748b'} />
          </div>
          <div className="kpi-value">{totalWarnings}</div>
          <div className="kpi-sub">
            {totalWarnings > 0
              ? `${activeWarnings} ${t.eventsActiveShort} · ${clearedWarnings} ${t.eventsClearedShort}`
              : 'EN 50160 / VDE-AR-N 4105'}
          </div>
        </div>

        <div className="kpi-card" style={{ ['--accent' as string]: activeCritical > 0 ? '#f43f5e' : '#64748b' }}>
          <div className="kpi-head">
            <span>{t.eventsCritical}</span>
            <AlertOctagon size={15} color={activeCritical > 0 ? '#f43f5e' : '#64748b'} />
          </div>
          <div className="kpi-value">{totalCritical}</div>
          <div className="kpi-sub">
            {totalCritical > 0
              ? `${activeCritical} ${t.eventsActiveShort} · ${clearedCritical} ${t.eventsClearedShort}`
              : 'Fault / Offline / Limit++'}
          </div>
        </div>
      </div>

      <div className="panel-grid">
        <div className="panel col-12">
          <div className="panel-header">
            <h2 className="panel-title">
              <ShieldAlert size={16} color="#f59e0b" />
              {t.eventsThresholdsTitle}
            </h2>
            <div style={{ display: 'flex', flexWrap: 'wrap', gap: '0.5rem', alignItems: 'center' }}>
              {SHOW_DEMO_BUTTON && (
                <button
                  type="button"
                  className="btn"
                  onClick={handleTriggerDemo}
                  disabled={demoBusy}
                >
                  <Radio size={14} /> {demoBusy ? t.eventsDemoRecording : t.eventsDemoBtn}
                </button>
              )}
              <a
                className="btn"
                href={api.exportCsvUrl('events', exportFrom, exportTo)}
                download
              >
                <Download size={14} /> {t.csvEvents}
              </a>
            </div>
          </div>
          <div className="kv-list">
            <div className="kv-item">
              <div className="kv-label">{t.evTypeUnderVoltage} / {t.evTypeOverVoltage}</div>
              <div className="kv-val">{thr ? `${thr.voltage_low_v.toFixed(1)} – ${thr.voltage_high_v.toFixed(1)} V` : '207.0 – 253.0 V'}</div>
            </div>
            <div className="kv-item">
              <div className="kv-label">{t.evTypeVoltageUnbalance}</div>
              <div className="kv-val">{thr ? `> ${thr.voltage_unbalance_pct.toFixed(1)} %` : '> 2.0 %'}</div>
            </div>
            <div className="kv-item">
              <div className="kv-label">{t.evTypeUnderFrequency} / {t.evTypeOverFrequency}</div>
              <div className="kv-val">{thr ? `${thr.freq_low_hz.toFixed(2)} – ${thr.freq_high_hz.toFixed(2)} Hz` : '49.80 – 50.20 Hz'}</div>
            </div>
            <div className="kv-item">
              <div className="kv-label">{t.evTypeOverTemp}</div>
              <div className="kv-val">{thr ? `> ${thr.temp_high_c.toFixed(1)} °C` : '> 70.0 °C'}</div>
            </div>
          </div>
        </div>

        <div className="panel col-12">
          <div className="panel-header">
            <h2 className="panel-title">
              <Activity size={16} color="#38bdf8" />
              {t.eventsTraceTitle}
            </h2>
            {trace && (
              <span className="panel-meta">
                {eventTypeLabel(trace.event_type, t)} · {trace.source.toUpperCase()} / {trace.channel} · {t.eventsColPeak}: {fmtVal(trace.peak_value, trace.unit)}
              </span>
            )}
          </div>
          {selectedId === null ? (
            <div className="events-empty">{t.eventsTraceSelectHint}</div>
          ) : traceLoading ? (
            <div className="events-empty">{t.eventsTraceLoading}</div>
          ) : !trace || trace.trace.length === 0 ? (
            <div className="events-empty">{t.eventsTraceEmpty}</div>
          ) : (
            <div style={{ width: '100%', height: 240 }}>
              <ResponsiveContainer>
                <LineChart data={trace.trace} margin={{ top: 10, right: 20, left: 10, bottom: 5 }}>
                  <CartesianGrid strokeDasharray="3 3" stroke="rgba(148,163,184,0.12)" />
                  <XAxis
                    dataKey="ts_ms"
                    tickFormatter={(v) => fmtTimeAxis(Number(v), 60_000, lang)}
                    stroke="#64748b"
                    fontSize={11}
                  />
                  <YAxis
                    domain={['auto', 'auto']}
                    stroke="#64748b"
                    fontSize={11}
                    tickFormatter={(v) => `${Number(v).toFixed(trace.unit === 'Hz' ? 2 : 1)}`}
                  />
                  <Tooltip
                    labelFormatter={(v) => fmtTimestampFull(Number(v), lang)}
                    formatter={(value: number) => [fmtVal(value, trace.unit), eventTypeLabel(trace.event_type, t)]}
                    contentStyle={{
                      background: '#0f172a',
                      border: '1px solid rgba(148,163,184,0.2)',
                      borderRadius: 8,
                      fontSize: 12,
                    }}
                  />
                  {trace.threshold !== null && (
                    <ReferenceLine
                      y={trace.threshold}
                      stroke="#f43f5e"
                      strokeDasharray="5 4"
                      label={{
                        value: `${t.eventsColThreshold}: ${fmtVal(trace.threshold, trace.unit)}`,
                        fill: '#fda4af',
                        fontSize: 11,
                        position: 'insideTopRight',
                      }}
                    />
                  )}
                  <Line
                    type="monotone"
                    dataKey="value"
                    stroke={trace.severity === 'critical' ? '#f43f5e' : '#f59e0b'}
                    strokeWidth={2}
                    dot={{ r: 2 }}
                    isAnimationActive={false}
                  />
                </LineChart>
              </ResponsiveContainer>
            </div>
          )}
        </div>

        <div className="panel col-12">
          <div className="panel-header" style={{ flexWrap: 'wrap', gap: '0.6rem' }}>
            <h2 className="panel-title">
              <AlertTriangle size={16} color="#f59e0b" />
              {t.eventsLogTitle}
            </h2>
            <div style={{ display: 'flex', flexWrap: 'wrap', gap: '0.5rem' }}>
              <div className="seg">
                {(['all', 'warning', 'critical'] as const).map((sev) => (
                  <button
                    key={sev}
                    type="button"
                    className={`seg-btn ${severityFilter === sev ? 'active' : ''}`}
                    onClick={() => setSeverityFilter(sev)}
                  >
                    {sev === 'all' ? t.eventsAll : sev === 'warning' ? t.eventsWarning : t.eventsCritical}
                  </button>
                ))}
              </div>
              <div className="seg">
                {(['all', 'ksem', 'inverter'] as const).map((src) => (
                  <button
                    key={src}
                    type="button"
                    className={`seg-btn ${sourceFilter === src ? 'active' : ''}`}
                    onClick={() => setSourceFilter(src)}
                  >
                    {src === 'all' ? t.eventsAll : src === 'ksem' ? 'KSEM' : t.invShort}
                  </button>
                ))}
              </div>
            </div>
          </div>

          {items.length === 0 ? (
            <div className="events-empty">{t.eventsEmpty}</div>
          ) : (
            <div className="table-scroll">
              <table className="data-table">
                <thead>
                  <tr>
                    <th>{t.eventsColTime}</th>
                    <th>{t.eventsColType}</th>
                    <th>{t.eventsColSource}</th>
                    <th>{t.eventsColSeverity}</th>
                    <th>{t.eventsColTrigger}</th>
                    <th>{t.eventsColPeak}</th>
                    <th>{t.eventsColThreshold}</th>
                    <th>{t.eventsColDuration}</th>
                    <th>{t.eventsColState}</th>
                  </tr>
                </thead>
                <tbody>
                  {items.map((ev) => (
                    <tr
                      key={ev.id}
                      className={selectedId === ev.id ? 'selected' : ''}
                      onClick={() => setSelectedId(ev.id)}
                    >
                      <td className="mono">{fmtTimestampFull(ev.start_ts_ms, lang)}</td>
                      <td>{eventTypeLabel(ev.event_type, t)}</td>
                      <td className="mono">{ev.source.toUpperCase()} / {ev.channel}</td>
                      <td>
                        <span
                          className={`badge ${
                            ev.severity === 'critical'
                              ? ev.active ? 'err' : 'err-muted'
                              : ev.active ? 'warn' : 'warn-muted'
                          }`}
                        >
                          {ev.severity === 'critical' ? t.eventsCritical : t.eventsWarning}
                        </span>
                      </td>
                      <td className="mono">{fmtVal(ev.trigger_value, ev.unit)}</td>
                      <td className="mono">{fmtVal(ev.peak_value, ev.unit)}</td>
                      <td className="mono">{ev.unit ? fmtVal(ev.threshold, ev.unit) : '—'}</td>
                      <td className="mono">
                        {ev.active ? '…' : ev.end_ts_ms === null ? '—' : fmtDuration(ev.duration_ms)}
                      </td>
                      <td>
                        <span
                          className={`badge ${ev.active ? 'err' : ev.end_ts_ms === null ? 'warn' : 'ok'}`}
                        >
                          {ev.active
                            ? t.eventsStateActive
                            : ev.end_ts_ms === null
                              ? t.eventsStateInterrupted
                              : t.eventsStateCleared}
                        </span>
                      </td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          )}
        </div>
      </div>
    </>
  );
}
