import { useCallback, useEffect, useRef, useState } from 'react';
import {
  api,
  type EnergySummaryResponse,
  type EventsResponse,
  type HistoryResponse,
  type KsemPhasesResponse,
  type LiveSnapshot,
  type MpptHistoryResponse,
  type SystemStatusResponse,
  type WsConnectionState,
  type WsMessage,
} from '../api';

export interface MonitorDataState {
  live: LiveSnapshot | null;
  history: HistoryResponse | null;
  mpptHistory: MpptHistoryResponse | null;
  ksemPhases: KsemPhasesResponse | null;
  energy: EnergySummaryResponse | null;
  events: EventsResponse | null;
  status: SystemStatusResponse | null;
  error: string | null;
  wsState: WsConnectionState;
  rangeWindow: { from: number; to: number };
  refreshNow: () => void;
}

const MAX_LIVE_POINTS = 1500;
const INCREMENTAL_MAX_RANGE_MS = 6 * 60 * 60 * 1000;
const ENERGY_REFRESH_MS = 300_000;
const STATUS_REFRESH_MS = 10_000;
const LONG_RANGE_REFRESH_MS = 60_000;

function wsUrl(): string {
  const proto = window.location.protocol === 'https:' ? 'wss:' : 'ws:';
  return `${proto}//${window.location.host}/ws`;
}

export function useMonitorData(
  paused: boolean,
  rangeMs: number,
  activeTab: string
): MonitorDataState {
  const [live, setLive] = useState<LiveSnapshot | null>(null);
  const [history, setHistory] = useState<HistoryResponse | null>(null);
  const [mpptHistory, setMpptHistory] = useState<MpptHistoryResponse | null>(null);
  const [ksemPhases, setKsemPhases] = useState<KsemPhasesResponse | null>(null);
  const [energy, setEnergy] = useState<EnergySummaryResponse | null>(null);
  const [events, setEvents] = useState<EventsResponse | null>(null);
  const [status, setStatus] = useState<SystemStatusResponse | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [wsRawState, setWsRawState] = useState<WsConnectionState>('connecting');
  const [refreshTick, setRefreshTick] = useState(0);
  const [rangeWindow, setRangeWindow] = useState<{ from: number; to: number }>(() => {
    const now = Date.now();
    return { from: now - rangeMs, to: now };
  });

  const pausedRef = useRef(paused);
  const rangeMsRef = useRef(rangeMs);
  const activeTabRef = useRef(activeTab);
  const energyLoadedAtRef = useRef(0);
  const eventsInFlightRef = useRef(false);
  const lastMsgAtRef = useRef(Date.now());
  const everConnectedRef = useRef(false);

  pausedRef.current = paused;
  rangeMsRef.current = rangeMs;
  activeTabRef.current = activeTab;

  const refreshNow = useCallback(() => {
    energyLoadedAtRef.current = 0;
    setRefreshTick((n) => n + 1);
  }, []);

  const fetchEventsList = useCallback(async () => {
    if (eventsInFlightRef.current) return;
    eventsInFlightRef.current = true;
    try {
      const to = Date.now();
      const from = Math.min(to - rangeMsRef.current, to - 86_400_000);
      const res = await api.events(from, to, 200);
      setEvents(res);
    } catch (e) {
      setError(e instanceof Error ? e.message : 'Events request failed');
    } finally {
      eventsInFlightRef.current = false;
    }
  }, []);

  // Initial REST snapshot so UI renders immediately even before first WS frame
  useEffect(() => {
    let cancelled = false;
    api
      .live()
      .then((snap) => {
        if (!cancelled) {
          setLive(snap);
          setError(null);
        }
      })
      .catch((e) => {
        if (!cancelled) {
          setError(e instanceof Error ? e.message : 'Connection error');
        }
      });
    return () => {
      cancelled = true;
    };
  }, [refreshTick]);

  // Persistent RFC-6455 WebSocket push stream (/ws)
  useEffect(() => {
    let closed = false;
    let ws: WebSocket | null = null;
    let retryTimer: number | null = null;
    let retryDelay = 1000;

    const connect = () => {
      if (closed) return;
      setWsRawState((prev) => (prev === 'live' ? 'reconnecting' : prev));
      try {
        ws = new WebSocket(wsUrl());
      } catch {
        setWsRawState('reconnecting');
        retryTimer = window.setTimeout(connect, retryDelay);
        retryDelay = Math.min(retryDelay * 2, 5000);
        return;
      }

      ws.onopen = () => {
        if (closed) return;
        const isReconnect = everConnectedRef.current;
        everConnectedRef.current = true;
        lastMsgAtRef.current = Date.now();
        retryDelay = 1000;
        setWsRawState('live');
        setError(null);
        if (isReconnect) {
          setRefreshTick((n) => n + 1);
        }
      };

      ws.onmessage = (ev) => {
        lastMsgAtRef.current = Date.now();
        if (closed || pausedRef.current) return;
        let msg: WsMessage;
        try {
          msg = JSON.parse(String(ev.data)) as WsMessage;
        } catch {
          return;
        }

        if (msg.type === 'live') {
          setLive(msg.data);
          setError(null);
        } else if (msg.type === 'sample') {
          const span = rangeMsRef.current;
          const cutoff = msg.ts_ms - span;
          setRangeWindow({ from: cutoff, to: msg.ts_ms });

          if (span <= INCREMENTAL_MAX_RANGE_MS) {
            setHistory((prev) => {
              if (!prev) return prev;
              const next = [...prev.points, msg.history_point].filter((p) => p.ts_ms >= cutoff);
              if (next.length > MAX_LIVE_POINTS) next.splice(0, next.length - MAX_LIVE_POINTS);
              return { ...prev, to_ms: msg.ts_ms, from_ms: cutoff, points: next };
            });

            if (msg.ksem_phase) {
              const kp = msg.ksem_phase;
              setKsemPhases((prev) => {
                if (!prev) return prev;
                const next = [...prev.points, kp].filter((p) => p.ts_ms >= cutoff);
                if (next.length > MAX_LIVE_POINTS) next.splice(0, next.length - MAX_LIVE_POINTS);
                return { ...prev, to_ms: msg.ts_ms, from_ms: cutoff, points: next };
              });
            }

            if (msg.mppt && msg.mppt.strings.length > 0) {
              const mp = msg.mppt;
              setMpptHistory((prev) => {
                if (!prev) return prev;
                const nextStrings: MpptHistoryResponse['strings'] = { ...prev.strings };
                for (const s of mp.strings) {
                  const key = String(s.id);
                  const arr = [
                    ...(nextStrings[key] ?? []),
                    {
                      ts_ms: mp.ts_ms,
                      voltage_v: s.voltage_v,
                      current_a: s.current_a,
                      power_w: s.power_w,
                    },
                  ].filter((p) => p.ts_ms >= cutoff);
                  if (arr.length > MAX_LIVE_POINTS) arr.splice(0, arr.length - MAX_LIVE_POINTS);
                  nextStrings[key] = arr;
                }
                return { ...prev, to_ms: msg.ts_ms, from_ms: cutoff, strings: nextStrings };
              });
            }
          }
        } else if (msg.type === 'event') {
          if (activeTabRef.current === 'events') {
            void fetchEventsList();
            window.setTimeout(() => {
              if (!closed && activeTabRef.current === 'events') {
                void fetchEventsList();
              }
            }, 700);
          }
        }
      };

      ws.onerror = () => {
        if (!closed) setWsRawState('reconnecting');
      };

      ws.onclose = () => {
        if (closed) return;
        setWsRawState('reconnecting');
        retryTimer = window.setTimeout(connect, retryDelay);
        retryDelay = Math.min(retryDelay * 2, 5000);
      };
    };

    connect();

    // Watchdog: force reconnect if an open WebSocket stops delivering frames
    const watchdogTimer = window.setInterval(() => {
      if (closed || pausedRef.current) return;
      if (ws && ws.readyState === WebSocket.OPEN && Date.now() - lastMsgAtRef.current > 8_000) {
        setWsRawState('reconnecting');
        ws.close();
      }
    }, 3_000);

    // Wake-up handler: reconnect & backfill when returning to a backgrounded tab
    const onVisibilityChange = () => {
      if (closed || pausedRef.current) return;
      if (document.visibilityState === 'visible' && Date.now() - lastMsgAtRef.current > 5_000) {
        if (ws && ws.readyState === WebSocket.OPEN) {
          setWsRawState('reconnecting');
          ws.close();
        }
        setRefreshTick((n) => n + 1);
      }
    };
    document.addEventListener('visibilitychange', onVisibilityChange);

    return () => {
      closed = true;
      window.clearInterval(watchdogTimer);
      document.removeEventListener('visibilitychange', onVisibilityChange);
      if (retryTimer !== null) window.clearTimeout(retryTimer);
      if (ws) ws.close();
    };
  }, [fetchEventsList]);

  // One-shot REST loads on tab switch, range change, or manual refresh
  useEffect(() => {
    let cancelled = false;

    const loadTabData = async () => {
      const to = Date.now();
      const from = to - rangeMs;
      setRangeWindow({ from, to });
      try {
        const jobs: Promise<void>[] = [];
        if (activeTab === 'overview' || activeTab === 'battery') {
          jobs.push(
            api.history(from, to, 400).then((r) => {
              if (!cancelled) setHistory(r);
            })
          );
        }
        if (activeTab === 'overview') {
          const now = Date.now();
          if (now - energyLoadedAtRef.current >= ENERGY_REFRESH_MS || energyLoadedAtRef.current === 0) {
            energyLoadedAtRef.current = now;
            jobs.push(
              api.energySummary(30).then((r) => {
                if (!cancelled) setEnergy(r);
              })
            );
          }
        }
        if (activeTab === 'inverter') {
          jobs.push(
            api.mpptHistory(from, to, 300).then((r) => {
              if (!cancelled) setMpptHistory(r);
            })
          );
        }
        if (activeTab === 'ksem') {
          jobs.push(
            api.ksemPhases(from, to, 300).then((r) => {
              if (!cancelled) setKsemPhases(r);
            })
          );
        }
        if (activeTab === 'events') {
          jobs.push(fetchEventsList());
          jobs.push(
            api.status().then((r) => {
              if (!cancelled) setStatus(r);
            })
          );
        }
        if (activeTab === 'system') {
          jobs.push(
            api.status().then((r) => {
              if (!cancelled) setStatus(r);
            })
          );
        }
        await Promise.all(jobs);
      } catch (e) {
        if (!cancelled) {
          setError(e instanceof Error ? e.message : 'History request failed');
        }
      }
    };

    void loadTabData();

    // Gentle periodic refresh ONLY for slow aggregates that don't stream incrementally
    const timers: number[] = [];
    if (!paused) {
      if (activeTab === 'overview') {
        timers.push(
          window.setInterval(() => {
            energyLoadedAtRef.current = Date.now();
            api
              .energySummary(30)
              .then((r) => {
                if (!cancelled) setEnergy(r);
              })
              .catch(() => {});
          }, ENERGY_REFRESH_MS)
        );
      }
      if (activeTab === 'system') {
        timers.push(
          window.setInterval(() => {
            api
              .status()
              .then((r) => {
                if (!cancelled) setStatus(r);
              })
              .catch(() => {});
          }, STATUS_REFRESH_MS)
        );
      }
      if (rangeMs > INCREMENTAL_MAX_RANGE_MS) {
        timers.push(
          window.setInterval(() => {
            void loadTabData();
          }, LONG_RANGE_REFRESH_MS)
        );
      }
    }

    return () => {
      cancelled = true;
      for (const id of timers) window.clearInterval(id);
    };
  }, [activeTab, rangeMs, paused, refreshTick, fetchEventsList]);

  const wsState: WsConnectionState = paused ? 'paused' : wsRawState;

  return {
    live,
    history,
    mpptHistory,
    ksemPhases,
    energy,
    events,
    status,
    error,
    wsState,
    rangeWindow,
    refreshNow,
  };
}
