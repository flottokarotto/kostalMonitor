import type { Lang } from './i18n';

export function fmtPower(watts: number | null | undefined, digits = 0): string {
  if (watts === null || watts === undefined || !Number.isFinite(watts)) return '—';
  const abs = Math.abs(watts);
  if (abs >= 1000) {
    return `${(watts / 1000).toFixed(2)} kW`;
  }
  return `${watts.toFixed(digits)} W`;
}

export function fmtWatts(watts: number | null | undefined): string {
  if (watts === null || watts === undefined || !Number.isFinite(watts)) return '—';
  return `${watts.toFixed(0)} W`;
}

export function fmtNum(val: number | null | undefined, digits = 1, unit = ''): string {
  if (val === null || val === undefined || !Number.isFinite(val)) return '—';
  return unit ? `${val.toFixed(digits)} ${unit}` : val.toFixed(digits);
}

export function effectivePowerFactor(
  reportedPf: number,
  realW: number,
  apparentVA: number,
  reactiveVAR: number,
  maxCurrentA: number
): number | null {
  if (Math.abs(apparentVA) < 1 && Math.abs(realW) < 1 && maxCurrentA < 0.02) {
    return null;
  }
  const derivedS = Math.hypot(realW, reactiveVAR);
  const baseS = Math.abs(apparentVA) > 1 ? Math.abs(apparentVA) : derivedS;
  const derivedPf = baseS > 1 ? Math.min(1, Math.abs(realW) / baseS) : null;

  if (Number.isFinite(reportedPf) && Math.abs(reportedPf) > 0) {
    if (
      derivedPf !== null &&
      Math.abs(reportedPf) > 0.995 &&
      Math.abs(reactiveVAR) > 20 &&
      Math.abs(Math.abs(reportedPf) - derivedPf) > 0.02
    ) {
      return derivedPf;
    }
    return Math.min(1, Math.abs(reportedPf));
  }
  return derivedPf;
}

export function fmtPowerFactor(
  reportedPf: number,
  realW: number,
  apparentVA: number,
  reactiveVAR: number,
  maxCurrentA: number,
  indLabel: string,
  capLabel: string,
  generatorRef = false
): string {
  const pf = effectivePowerFactor(reportedPf, realW, apparentVA, reactiveVAR, maxCurrentA);
  if (pf === null) return '—';
  const num = pf.toFixed(3);
  if (Math.abs(reactiveVAR) > 10 && pf < 0.998) {
    const effQ = generatorRef ? -reactiveVAR : reactiveVAR;
    return `${num} ${effQ > 0 ? indLabel : capLabel}`;
  }
  return num;
}

export function avgLineToLineVoltage(
  reportedLL: number,
  v1: number,
  v2: number,
  v3: number
): number {
  if (Number.isFinite(reportedLL) && reportedLL > 10) return reportedLL;
  const pair = (a: number, b: number): number =>
    Number.isFinite(a) && Number.isFinite(b) && a > 0 && b > 0
      ? Math.sqrt(a * a + b * b + a * b)
      : 0;
  const values = [pair(v1, v2), pair(v2, v3), pair(v3, v1)].filter((v) => v > 0);
  if (values.length === 0) return 0;
  return values.reduce((acc, v) => acc + v, 0) / values.length;
}

export function fmtKWh(wh: number | null | undefined, digits = 2): string {
  if (wh === null || wh === undefined || !Number.isFinite(wh)) return '—';
  return `${(wh / 1000).toFixed(digits)} kWh`;
}

export function fmtBytes(bytes: number): string {
  if (!Number.isFinite(bytes) || bytes <= 0) return '0 B';
  if (bytes < 1024) return `${bytes} B`;
  if (bytes < 1024 * 1024) return `${(bytes / 1024).toFixed(1)} KB`;
  if (bytes < 1024 * 1024 * 1024) return `${(bytes / (1024 * 1024)).toFixed(2)} MB`;
  return `${(bytes / (1024 * 1024 * 1024)).toFixed(2)} GB`;
}

export function fmtTimeAxis(tsMs: number, rangeMs: number, lang: Lang = 'de'): string {
  const loc = lang === 'de' ? 'de-DE' : 'en-GB';
  const d = new Date(tsMs);
  if (rangeMs <= 5 * 60 * 1000) {
    const ms = Math.floor((tsMs % 1000) / 100);
    return `${d.toLocaleTimeString(loc, { hour12: false })}.${ms}`;
  }
  if (rangeMs <= 24 * 60 * 60 * 1000) {
    return d.toLocaleTimeString(loc, { hour: '2-digit', minute: '2-digit', hour12: false });
  }
  return d.toLocaleDateString(loc, { day: '2-digit', month: '2-digit' });
}

export function fmtTimestampFull(tsMs: number, lang: Lang = 'de'): string {
  if (!tsMs || tsMs <= 0) return '—';
  const loc = lang === 'de' ? 'de-DE' : 'en-GB';
  const d = new Date(tsMs);
  const ms = String(tsMs % 1000).padStart(3, '0');
  return `${d.toLocaleString(loc, { hour12: false })}.${ms}`;
}

export function fmtUptime(startMs: number, nowMs: number): string {
  if (!startMs || nowMs <= startMs) return '0 s';
  const s = Math.floor((nowMs - startMs) / 1000);
  const d = Math.floor(s / 86400);
  const h = Math.floor((s % 86400) / 3600);
  const m = Math.floor((s % 3600) / 60);
  const sec = s % 60;
  if (d > 0) return `${d}d ${h}h ${m}m`;
  if (h > 0) return `${h}h ${m}m ${sec}s`;
  if (m > 0) return `${m}m ${sec}s`;
  return `${sec}s`;
}

export function inverterStateLabel(code: number, lang: Lang = 'de'): string {
  if (lang === 'en') {
    switch (code) {
      case 1: return 'Off';
      case 2: return 'Sleeping';
      case 3: return 'Starting';
      case 4: return 'Running (MPPT)';
      case 5: return 'Throttled';
      case 6: return 'Shutting down';
      case 7: return 'Fault';
      case 8: return 'Standby';
      default: return `Unknown (${code})`;
    }
  }
  switch (code) {
    case 1: return 'Aus';
    case 2: return 'Ruhemodus';
    case 3: return 'Startet';
    case 4: return 'Betrieb (MPPT)';
    case 5: return 'Abgeregelt';
    case 6: return 'Fährt herunter';
    case 7: return 'Störung';
    case 8: return 'Standby';
    default: return `Unbekannt (${code})`;
  }
}

export function batteryStateLabel(code: number, lang: Lang = 'de'): string {
  if (lang === 'en') {
    switch (code) {
      case 0: return 'Off';
      case 1: return 'Empty';
      case 2: return 'Discharging';
      case 3: return 'Charging';
      case 4: return 'Full';
      case 5: return 'Holding';
      case 6: return 'Testing';
      default: return `State ${code}`;
    }
  }
  switch (code) {
    case 0: return 'Aus';
    case 1: return 'Leer';
    case 2: return 'Entlädt';
    case 3: return 'Lädt';
    case 4: return 'Voll';
    case 5: return 'Hält Ladung';
    case 6: return 'Test';
    default: return `Status ${code}`;
  }
}

export const TIME_RANGES: Array<{ id: string; label: string; ms: number }> = [
  { id: '1m', label: '1m', ms: 60_000 },
  { id: '5m', label: '5m', ms: 5 * 60_000 },
  { id: '15m', label: '15m', ms: 15 * 60_000 },
  { id: '1h', label: '1h', ms: 60 * 60_000 },
  { id: '6h', label: '6h', ms: 6 * 60 * 60_000 },
  { id: '24h', label: '24h', ms: 24 * 60 * 60_000 },
  { id: '7d', label: '7d', ms: 7 * 24 * 60 * 60_000 },
  { id: '30d', label: '30d', ms: 30 * 24 * 60 * 60_000 },
];
