import { Database, Download, Server } from 'lucide-react';
import { api, type LiveSnapshot, type SystemStatusResponse } from '../api';
import { fmtBytes, fmtTimestampFull, fmtUptime } from '../format';

interface SystemTabProps {
  live: LiveSnapshot;
  status: SystemStatusResponse | null;
  rangeWindow: { from: number; to: number };
}

export function SystemTab({ live, status, rangeWindow }: SystemTabProps) {
  const invMeta = status?.devices.inverter ?? live.meta.inverter;
  const ksemMeta = status?.devices.ksem ?? live.meta.ksem;
  const invStats = status?.pollers.inverter ?? live.stats.inverter;
  const ksemStats = status?.pollers.ksem ?? live.stats.ksem;
  const db = status?.database;

  return (
    <div className="panel-grid">
      <div className="panel col-6">
        <div className="panel-header">
          <h2 className="panel-title">
            <Server size={16} color="#f59e0b" />
            Kostal Wechselrichter
          </h2>
          <span className={`badge ${invStats.connected ? 'ok' : 'err'}`}>
            {invStats.connected ? 'Verbunden' : 'Offline'}
          </span>
        </div>
        <div className="kv-list">
          <div className="kv-item"><div className="kv-label">Hersteller / Modell</div><div className="kv-val">{invMeta.manufacturer || '—'} {invMeta.model}</div></div>
          <div className="kv-item"><div className="kv-label">Seriennummer</div><div className="kv-val">{invMeta.serial || '—'}</div></div>
          <div className="kv-item"><div className="kv-label">Firmware</div><div className="kv-val">{invMeta.firmware || '—'}</div></div>
          <div className="kv-item"><div className="kv-label">Endpunkt</div><div className="kv-val">{invMeta.host || '—'}:{invMeta.port} (ID {invMeta.unit_id})</div></div>
          <div className="kv-item"><div className="kv-label">SunSpec Modelle</div><div className="kv-val">{invMeta.models || '—'}</div></div>
          <div className="kv-item"><div className="kv-label">Abrufrate / RTT</div><div className="kv-val">{invStats.effective_hz.toFixed(2)} Hz · {invStats.last_rtt_ms.toFixed(1)} ms</div></div>
          <div className="kv-item"><div className="kv-label">Polls / Fehler</div><div className="kv-val">{invStats.total_polls} / {invStats.error_count}</div></div>
          <div className="kv-item"><div className="kv-label">Soll-Intervall</div><div className="kv-val">{status ? `${status.config.inverter_interval_ms} ms` : '—'}</div></div>
        </div>
        {invStats.last_error && (
          <div className="error-banner" style={{ marginTop: '0.75rem', marginBottom: 0 }}>
            {invStats.last_error}
          </div>
        )}
      </div>

      <div className="panel col-6">
        <div className="panel-header">
          <h2 className="panel-title">
            <Server size={16} color="#38bdf8" />
            Kostal Smart Energy Meter (KSEM)
          </h2>
          <span className={`badge ${ksemStats.connected ? 'ok' : 'err'}`}>
            {ksemStats.connected ? 'Verbunden' : 'Offline'}
          </span>
        </div>
        <div className="kv-list">
          <div className="kv-item"><div className="kv-label">Hersteller / Modell</div><div className="kv-val">{ksemMeta.manufacturer || '—'} {ksemMeta.model}</div></div>
          <div className="kv-item"><div className="kv-label">Seriennummer</div><div className="kv-val">{ksemMeta.serial || '—'}</div></div>
          <div className="kv-item"><div className="kv-label">Firmware</div><div className="kv-val">{ksemMeta.firmware || '—'}</div></div>
          <div className="kv-item"><div className="kv-label">Endpunkt</div><div className="kv-val">{ksemMeta.host || '—'}:{ksemMeta.port} (ID {ksemMeta.unit_id})</div></div>
          <div className="kv-item"><div className="kv-label">SunSpec Modelle</div><div className="kv-val">{ksemMeta.models || '—'}</div></div>
          <div className="kv-item"><div className="kv-label">Abrufrate / RTT</div><div className="kv-val">{ksemStats.effective_hz.toFixed(2)} Hz · {ksemStats.last_rtt_ms.toFixed(1)} ms</div></div>
          <div className="kv-item"><div className="kv-label">Polls / Fehler</div><div className="kv-val">{ksemStats.total_polls} / {ksemStats.error_count}</div></div>
          <div className="kv-item"><div className="kv-label">Soll-Intervall</div><div className="kv-val">{status ? `${status.config.ksem_interval_ms} ms` : '—'}</div></div>
        </div>
        {ksemStats.last_error && (
          <div className="error-banner" style={{ marginTop: '0.75rem', marginBottom: 0 }}>
            {ksemStats.last_error}
          </div>
        )}
      </div>

      <div className="panel col-12">
        <div className="panel-header">
          <h2 className="panel-title">
            <Database size={16} color="#10b981" />
            SQLite Datenbank (WAL-Modus via ada-sqlite-thin)
          </h2>
          <span className="panel-meta">Laufzeit: {fmtUptime(live.start_time_ms, live.now_ms)}</span>
        </div>
        <div className="kv-list">
          <div className="kv-item"><div className="kv-label">Datenbankdatei</div><div className="kv-val">{status?.config.db_path || '—'}</div></div>
          <div className="kv-item"><div className="kv-label">Dateigröße / WAL</div><div className="kv-val">{db ? `${fmtBytes(db.file_bytes)} / ${fmtBytes(db.wal_bytes)}` : '—'}</div></div>
          <div className="kv-item"><div className="kv-label">Wechselrichter-Zeilen</div><div className="kv-val">{db ? db.inverter_rows.toLocaleString('de-DE') : '—'}</div></div>
          <div className="kv-item"><div className="kv-label">KSEM-Zeilen</div><div className="kv-val">{db ? db.ksem_rows.toLocaleString('de-DE') : '—'}</div></div>
          <div className="kv-item"><div className="kv-label">MPPT-String-Zeilen</div><div className="kv-val">{db ? db.mppt_rows.toLocaleString('de-DE') : '—'}</div></div>
          <div className="kv-item">
            <div className="kv-label">Max. Samples (Überlauf)</div>
            <div className="kv-val">
              {status
                ? status.config.max_samples > 0
                  ? `${status.config.max_samples.toLocaleString('de-DE')} (${db ? Math.min(100, (Math.max(db.inverter_rows, db.ksem_rows) / status.config.max_samples) * 100).toFixed(1) : '0.0'}%)`
                  : 'Unbegrenzt'
                : '—'}
            </div>
          </div>
          <div className="kv-item"><div className="kv-label">Ältester Eintrag</div><div className="kv-val">{db ? fmtTimestampFull(db.earliest_ms) : '—'}</div></div>
          <div className="kv-item"><div className="kv-label">Neuester Eintrag</div><div className="kv-val">{db ? fmtTimestampFull(db.latest_ms) : '—'}</div></div>
          <div className="kv-item"><div className="kv-label">Verworfene Queue-Einträge</div><div className="kv-val">{live.stats.dropped_inverter} / {live.stats.dropped_ksem}</div></div>
        </div>
      </div>

      <div className="panel col-12">
        <div className="panel-header">
          <h2 className="panel-title">
            <Download size={16} color="#38bdf8" />
            CSV-Export (aktives Zeitfenster)
          </h2>
          <span className="panel-meta">
            {fmtTimestampFull(rangeWindow.from)} → {fmtTimestampFull(rangeWindow.to)}
          </span>
        </div>
        <div style={{ display: 'flex', flexWrap: 'wrap', gap: '0.7rem' }}>
          <a className="btn" href={api.exportCsvUrl('inverter', rangeWindow.from, rangeWindow.to)} download>
            <Download size={15} /> Wechselrichter CSV
          </a>
          <a className="btn" href={api.exportCsvUrl('ksem', rangeWindow.from, rangeWindow.to)} download>
            <Download size={15} /> KSEM / Netz CSV
          </a>
          <a className="btn" href={api.exportCsvUrl('mppt', rangeWindow.from, rangeWindow.to)} download>
            <Download size={15} /> MPPT Strings CSV
          </a>
        </div>
      </div>
    </div>
  );
}
