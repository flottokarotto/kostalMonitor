export interface MpptStringLive {
  id: number;
  voltage_v: number;
  current_a: number;
  power_w: number;
  state: number;
}

export interface PhaseReading {
  power_w: number;
  voltage_v: number;
  current_a: number;
  va?: number;
  var?: number;
  pf: number;
}

export interface DeviceMeta {
  role: string;
  host: string;
  port: number;
  unit_id: number;
  manufacturer: string;
  model: string;
  serial: string;
  firmware: string;
  models: string;
  discovered: boolean;
  updated_ms: number;
}

export interface PollerStats {
  enabled: boolean;
  connected: boolean;
  total_polls: number;
  error_count: number;
  last_poll_ms: number;
  last_rtt_ms: number;
  effective_hz: number;
  last_error: string;
}

export interface LiveSnapshot {
  now_ms: number;
  start_time_ms: number;
  simulate: boolean;
  active_events: number;
  derived: {
    pv_power_w: number;
    battery_power_w: number;
    grid_power_w: number;
    home_consumption_w: number;
    balance_valid?: boolean;
    autarky_pct: number | null;
    self_consumption_pct: number | null;
    efficiency_pct: number;
  };
  inverter: {
    valid: boolean;
    ts_ms: number;
    ac_power_w: number;
    ac_voltage_l1_v: number | null;
    ac_voltage_l2_v: number | null;
    ac_voltage_l3_v: number | null;
    ac_current_a: number;
    ac_current_l1_a: number;
    ac_current_l2_a: number;
    ac_current_l3_a: number;
    ac_freq_hz: number | null;
    ac_va: number;
    ac_var: number;
    ac_pf: number;
    ac_energy_wh: number;
    dc_power_w: number;
    dc_voltage_v: number;
    dc_current_a: number;
    cabinet_temp_c: number;
    heatsink_temp_c: number;
    op_state: number;
    rtt_ms: number;
    has_storage: boolean;
    battery: {
      soc_pct: number;
      power_w: number;
      voltage_v: number;
      current_a: number;
      soh_pct: number;
      cycles: number;
      cell_v_min: number;
      cell_v_max: number;
      cell_v_avg: number;
      status: number;
      alarm: boolean;
    };
    mppt: MpptStringLive[];
  };
  ksem: {
    valid: boolean;
    ts_ms: number;
    total_power_w: number;
    voltage_ln_v: number;
    voltage_ll_v: number;
    total_current_a: number;
    freq_hz: number;
    total_va: number;
    total_var: number;
    total_pf: number;
    total_exp_wh: number;
    total_imp_wh: number;
    rtt_ms: number;
    l1: PhaseReading;
    l2: PhaseReading;
    l3: PhaseReading;
  };
  meta: {
    inverter: DeviceMeta;
    ksem: DeviceMeta;
  };
  stats: {
    inverter: PollerStats;
    ksem: PollerStats;
    dropped_inverter: number;
    dropped_ksem: number;
  };
}

export interface HistoryPoint {
  ts_ms: number;
  pv_w: number | null;
  ac_w: number | null;
  pv_min_w: number | null;
  pv_max_w: number | null;
  bat_w: number | null;
  bat_soc: number | null;
  temp_c: number | null;
  grid_w: number | null;
  grid_min_w: number | null;
  grid_max_w: number | null;
  home_w: number | null;
  freq_hz: number | null;
}

export interface HistoryResponse {
  from_ms: number;
  to_ms: number;
  bucket_ms: number;
  points: HistoryPoint[];
}

export interface MpptHistoryPoint {
  ts_ms: number;
  voltage_v: number | null;
  current_a: number | null;
  power_w: number | null;
}

export interface MpptHistoryResponse {
  from_ms: number;
  to_ms: number;
  bucket_ms: number;
  strings: Record<string, MpptHistoryPoint[]>;
}

export interface KsemPhasePoint {
  ts_ms: number;
  total_w: number | null;
  l1_w: number | null;
  l2_w: number | null;
  l3_w: number | null;
  l1_v: number | null;
  l2_v: number | null;
  l3_v: number | null;
  l1_a: number | null;
  l2_a: number | null;
  l3_a: number | null;
  freq_hz: number | null;
  va: number | null;
  var: number | null;
  pf: number | null;
}

export interface KsemPhasesResponse {
  from_ms: number;
  to_ms: number;
  bucket_ms: number;
  points: KsemPhasePoint[];
}

export type EnergyGranularity = 'hour' | 'day' | 'month' | 'year';

export interface EnergyDay {
  date: string;
  yield_kwh: number;
  import_kwh: number;
  export_kwh: number;
  consumption_kwh?: number;
  autarky_pct?: number | null;
  self_consumption_pct?: number | null;
  peak_pv_w?: number | null;
  peak_load_w?: number | null;
  voltage_min_v?: number | null;
  voltage_max_v?: number | null;
  freq_min_hz?: number | null;
  freq_max_hz?: number | null;
}

export interface EnergyPeriodTotals {
  yield_kwh: number;
  import_kwh: number;
  export_kwh: number;
  consumption_kwh: number;
  autarky_pct: number | null;
  self_consumption_pct: number | null;
  peak_pv_w: number | null;
  peak_load_w: number | null;
  voltage_min_v: number | null;
  voltage_max_v: number | null;
  freq_min_hz: number | null;
  freq_max_hz: number | null;
}

export interface EnergySummaryResponse {
  granularity?: EnergyGranularity;
  today?: string;
  totals: {
    yield_kwh: number;
    import_kwh: number;
    export_kwh: number;
  };
  period_totals?: EnergyPeriodTotals;
  days: EnergyDay[];
}

export interface EventThresholds {
  voltage_high_v: number;
  voltage_low_v: number;
  voltage_unbalance_pct: number;
  freq_high_hz: number;
  freq_low_hz: number;
  temp_high_c: number;
}

export interface EventItem {
  id: number;
  event_uid: string;
  start_ts_ms: number;
  end_ts_ms: number | null;
  duration_ms: number;
  source: string;
  event_type: string;
  channel: string;
  severity: 'warning' | 'critical' | string;
  threshold: number | null;
  trigger_value: number | null;
  peak_value: number | null;
  peak_ts_ms: number | null;
  unit: string;
  active: boolean;
  has_trace: boolean;
}

export interface EventsResponse {
  from_ms: number;
  to_ms: number;
  summary: {
    total: number;
    active: number;
    warning: number;
    critical: number;
  };
  events: EventItem[];
}

export interface EventTracePoint {
  ts_ms: number;
  value: number;
}

export interface EventTraceResponse extends Omit<EventItem, 'has_trace'> {
  trace: EventTracePoint[];
}

export interface En50160PhaseVoltage {
  min_v: number;
  p05_v: number;
  avg_v: number;
  p95_v: number;
  max_v: number;
  in_band_pct: number;
  compliant: boolean;
}

export interface ImpedancePhaseStats {
  r_l_mohm: number | null;
  r_ln_mohm: number | null;
  steps_3p: number;
  steps_1p: number;
}

export interface ImpedanceStep {
  ts_ms: number;
  kind: '3P' | '1P' | string;
  channel: string;
  delta_i_a: number;
  delta_v_v: number;
  r_mohm: number;
}

export interface GridQualityTimelinePoint {
  ts_ms: number;
  l1_v: number;
  l2_v: number;
  l3_v: number;
  unbalance_pct: number;
  l1_w: number;
  l2_w: number;
  l3_w: number;
  l1_share_pct: number;
  l2_share_pct: number;
  l3_share_pct: number;
}

export interface GridQualityResponse {
  from_ms: number;
  to_ms: number;
  sample_count: number;
  en50160: {
    compliant: boolean;
    buckets_10m_count: number;
    buckets_10s_count: number;
    voltages: {
      l1: En50160PhaseVoltage;
      l2: En50160PhaseVoltage;
      l3: En50160PhaseVoltage;
    };
    unbalance: {
      avg_pct: number;
      p95_pct: number;
      max_pct: number;
      in_band_pct: number;
      compliant: boolean;
    };
    frequency: {
      min_hz: number;
      p005_hz: number;
      avg_hz: number;
      p995_hz: number;
      max_hz: number;
      in_band_pct: number;
      in_tight_pct: number;
      compliant: boolean;
    };
  };
  impedance: {
    r_l_mohm: number | null;
    r_ln_mohm: number | null;
    r_n_mohm: number | null;
    steps_3p: number;
    steps_1p: number;
    phases: {
      l1: ImpedancePhaseStats;
      l2: ImpedancePhaseStats;
      l3: ImpedancePhaseStats;
    };
    recent_steps: ImpedanceStep[];
  };
  phase_asymmetry: {
    l1_avg_w: number;
    l2_avg_w: number;
    l3_avg_w: number;
    l1_max_w: number;
    l2_max_w: number;
    l3_max_w: number;
    l1_avg_a: number;
    l2_avg_a: number;
    l3_avg_a: number;
    l1_max_a: number;
    l2_max_a: number;
    l3_max_a: number;
    l1_share_pct: number;
    l2_share_pct: number;
    l3_share_pct: number;
    max_spread_w: number;
    max_spread_a: number;
  };
  timeline: GridQualityTimelinePoint[];
}

export interface SystemStatusResponse {
  now_ms: number;
  start_time_ms: number;
  simulate: boolean;
  config: {
    inverter_interval_ms: number;
    inverter_db_interval_ms: number;
    inverter_filter_tau_ms: number;
    ksem_interval_ms: number;
    ksem_db_interval_ms: number;
    ksem_filter_tau_ms: number;
    db_path: string;
    retention_days: number;
    max_samples: number;
    max_events: number;
    event_thresholds: EventThresholds;
  };
  devices: {
    inverter: DeviceMeta;
    ksem: DeviceMeta;
  };
  pollers: {
    inverter: PollerStats;
    ksem: PollerStats;
    dropped_inverter: number;
    dropped_ksem: number;
  };
  database: {
    inverter_rows: number;
    ksem_rows: number;
    mppt_rows: number;
    event_rows: number;
    hourly_rows?: number;
    daily_rows?: number;
    earliest_ms: number;
    latest_ms: number;
    file_bytes: number;
    wal_bytes: number;
  };
}

export type WsConnectionState = 'connecting' | 'live' | 'reconnecting' | 'paused';

export interface WsMpptPush {
  ts_ms: number;
  strings: Array<{
    id: number;
    voltage_v: number | null;
    current_a: number | null;
    power_w: number | null;
  }>;
}

export type WsMessage =
  | { type: 'live'; data: LiveSnapshot }
  | {
      type: 'sample';
      ts_ms: number;
      history_point: HistoryPoint;
      ksem_phase: KsemPhasePoint | null;
      mppt: WsMpptPush | null;
    }
  | { type: 'event'; data: Omit<EventItem, 'id' | 'peak_ts_ms'> };

export interface AuthStatusResponse {
  auth_required: boolean;
  authenticated: boolean;
}

export interface LoginResponse {
  ok: boolean;
  status: number;
}

let onUnauthorizedCb: (() => void) | null = null;

export function setOnUnauthorized(cb: (() => void) | null): void {
  onUnauthorizedCb = cb;
}

async function fetchJSON<T>(url: string): Promise<T> {
  const res = await fetch(url, { cache: 'no-store' });
  if (res.status === 401 && onUnauthorizedCb) {
    onUnauthorizedCb();
  }
  if (!res.ok) {
    throw new Error(`HTTP ${res.status} (${url})`);
  }
  return (await res.json()) as T;
}

export interface DemoEventResponse {
  status: string;
  mode: 'live' | 'synthetic' | string;
  duration_ms: number;
}

async function postJSON<T>(url: string): Promise<T> {
  const res = await fetch(url, { method: 'POST', cache: 'no-store' });
  if (res.status === 401 && onUnauthorizedCb) {
    onUnauthorizedCb();
  }
  if (!res.ok) {
    throw new Error(`HTTP ${res.status} (${url})`);
  }
  return (await res.json()) as T;
}

export const api = {
  authStatus: async (): Promise<AuthStatusResponse> => {
    const res = await fetch('/api/auth/status', { cache: 'no-store' });
    if (!res.ok) {
      throw new Error(`HTTP ${res.status} (/api/auth/status)`);
    }
    return (await res.json()) as AuthStatusResponse;
  },
  login: async (password: string): Promise<LoginResponse> => {
    const res = await fetch('/api/auth/login', {
      method: 'POST',
      cache: 'no-store',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ password }),
    });
    return { ok: res.ok, status: res.status };
  },
  logout: async (): Promise<void> => {
    await fetch('/api/auth/logout', { method: 'POST', cache: 'no-store' });
  },
  live: () => fetchJSON<LiveSnapshot>('/api/live'),
  history: (fromMs: number, toMs: number, buckets = 400) =>
    fetchJSON<HistoryResponse>(`/api/history?from=${Math.floor(fromMs)}&to=${Math.floor(toMs)}&buckets=${buckets}`),
  mpptHistory: (fromMs: number, toMs: number, buckets = 300) =>
    fetchJSON<MpptHistoryResponse>(`/api/mppt/history?from=${Math.floor(fromMs)}&to=${Math.floor(toMs)}&buckets=${buckets}`),
  ksemPhases: (fromMs: number, toMs: number, buckets = 300) =>
    fetchJSON<KsemPhasesResponse>(`/api/ksem/phases?from=${Math.floor(fromMs)}&to=${Math.floor(toMs)}&buckets=${buckets}`),
  gridQuality: (fromMs: number, toMs: number) =>
    fetchJSON<GridQualityResponse>(`/api/grid/quality?from=${Math.floor(fromMs)}&to=${Math.floor(toMs)}`),
  energySummary: (days = 30, granularity: EnergyGranularity = 'day') =>
    fetchJSON<EnergySummaryResponse>(
      `/api/energy/summary?days=${days}&granularity=${granularity}`
    ),
  events: (fromMs: number, toMs: number, limit = 200, severity = '', source = '') => {
    const q = new URLSearchParams({
      from: String(Math.floor(fromMs)),
      to: String(Math.floor(toMs)),
      limit: String(limit),
    });
    if (severity) q.set('severity', severity);
    if (source) q.set('source', source);
    return fetchJSON<EventsResponse>(`/api/events?${q.toString()}`);
  },
  eventTrace: (id: number) => fetchJSON<EventTraceResponse>(`/api/events/trace?id=${id}`),
  triggerDemoEvent: () => postJSON<DemoEventResponse>('/api/events/demo'),
  status: () => fetchJSON<SystemStatusResponse>('/api/status'),
  exportCsvUrl: (
    table: 'inverter' | 'ksem' | 'mppt' | 'events' | 'hourly' | 'daily',
    fromMs: number,
    toMs: number
  ) =>
    `/api/export.csv?table=${table}&from=${Math.floor(fromMs)}&to=${Math.floor(toMs)}`,
};
