// API types are generated from api/openapi.yaml via `npm run gen:api`.
// Do NOT duplicate backend payload interfaces here.
import type { components } from './api.generated';

export type MpptStringLive = components['schemas']['MpptStringLive'];
export type PhaseReading = components['schemas']['PhaseReading'];
export type DeviceMeta = components['schemas']['DeviceMeta'];
export type PollerStats = components['schemas']['PollerStats'];
export type LiveSnapshot = components['schemas']['LiveSnapshot'];

export type HistoryPoint = components['schemas']['HistoryPoint'];
export type HistoryResponse = components['schemas']['HistoryResponse'];

export type MpptHistoryPoint = components['schemas']['MpptHistoryPoint'];
export type MpptHistoryResponse = components['schemas']['MpptHistoryResponse'];

export type KsemPhasePoint = components['schemas']['KsemPhasePoint'];
export type KsemPhasesResponse = components['schemas']['KsemPhasesResponse'];

export type EnergyGranularity = components['schemas']['EnergyGranularity'];
export type EnergyDay = components['schemas']['EnergyDay'];
export type EnergyPeriodTotals = components['schemas']['EnergyPeriodTotals'];
export type EnergySummaryResponse = components['schemas']['EnergySummaryResponse'];

export type EventThresholds = components['schemas']['EventThresholds'];
export type EventItem = components['schemas']['EventItem'];
export type EventsResponse = components['schemas']['EventsResponse'];
export type EventTracePoint = components['schemas']['EventTracePoint'];
export type EventTraceResponse = components['schemas']['EventTraceResponse'];
export type DemoEventResponse = components['schemas']['DemoEventResponse'];

export type En50160PhaseVoltage = components['schemas']['En50160PhaseVoltage'];
export type ImpedancePhaseStats = components['schemas']['ImpedancePhaseStats'];
export type ImpedanceStep = components['schemas']['ImpedanceStep'];
export type GridQualityTimelinePoint = components['schemas']['GridQualityTimelinePoint'];
export type GridQualityResponse = components['schemas']['GridQualityResponse'];

export type SystemStatusResponse = components['schemas']['SystemStatusResponse'];
export type HealthResponse = components['schemas']['HealthResponse'];
export type AuthStatusResponse = components['schemas']['AuthStatusResponse'];

export type WsMpptPush = components['schemas']['WsMpptPush'];
export type WsMessage = components['schemas']['WsMessage'];

// Frontend-only UI helper types
export type WsConnectionState = 'connecting' | 'live' | 'reconnecting' | 'paused';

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
