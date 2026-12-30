import { useEffect, useState } from 'react';
import {
  api,
  type EnergySummaryResponse,
  type EventsResponse,
  type HistoryResponse,
  type KsemPhasesResponse,
  type LiveSnapshot,
  type MpptHistoryResponse,
  type SystemStatusResponse,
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
  rangeWindow: { from: number; to: number };
}

export function useMonitorData(
  refreshMs: number,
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
  const [rangeWindow, setRangeWindow] = useState<{ from: number; to: number }>(() => {
    const now = Date.now();
    return { from: now - rangeMs, to: now };
  });

  // High-frequency live polling
  useEffect(() => {
    let cancelled = false;
    const poll = async () => {
      try {
        const snap = await api.live();
        if (!cancelled) {
          setLive(snap);
          setError(null);
        }
      } catch (e) {
        if (!cancelled) {
          setError(e instanceof Error ? e.message : 'Connection error');
        }
      }
    };
    void poll();
    if (refreshMs <= 0) return () => { cancelled = true; };
    const timer = window.setInterval(() => void poll(), refreshMs);
    return () => {
      cancelled = true;
      window.clearInterval(timer);
    };
  }, [refreshMs]);

  // Historical / tab-specific polling
  useEffect(() => {
    let cancelled = false;
    const fetchHistory = async () => {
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
          jobs.push(
            api.energySummary(30).then((r) => {
              if (!cancelled) setEnergy(r);
            })
          );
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
          const evFrom = Math.min(from, to - 86_400_000);
          jobs.push(
            api.events(evFrom, to, 200).then((r) => {
              if (!cancelled) setEvents(r);
            })
          );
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

    void fetchHistory();
    const interval = refreshMs <= 0 ? 0 : Math.max(1500, refreshMs * 2);
    if (interval <= 0) return () => { cancelled = true; };
    const timer = window.setInterval(() => void fetchHistory(), interval);
    return () => {
      cancelled = true;
      window.clearInterval(timer);
    };
  }, [refreshMs, rangeMs, activeTab]);

  return { live, history, mpptHistory, ksemPhases, energy, events, status, error, rangeWindow };
}
