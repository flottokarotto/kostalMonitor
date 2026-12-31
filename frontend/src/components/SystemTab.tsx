import { Database, Download, Server } from 'lucide-react';
import { api, type LiveSnapshot, type SystemStatusResponse } from '../api';
import { fmtBytes, fmtTimestampFull, fmtUptime } from '../format';
import { useI18n } from '../i18n';

interface SystemTabProps {
  live: LiveSnapshot;
  status: SystemStatusResponse | null;
  rangeWindow: { from: number; to: number };
}

export function SystemTab({ live, status, rangeWindow }: SystemTabProps) {
  const { lang, locale, t } = useI18n();
  const invMeta = status?.devices.inverter ?? live.meta.inverter;
  const ksemMeta = status?.devices.ksem ?? live.meta.ksem;
  const invStats = status?.pollers.inverter ?? live.stats.inverter;
  const ksemStats = status?.pollers.ksem ?? live.stats.ksem;
  const db = status?.database;
  const fmtPt1 = (tauMs: number | undefined) => {
    if (tauMs === undefined) return '—';
    if (tauMs === 0) return t.filterOff;
    const tauS = tauMs / 1000;
    const fcHz = 1 / (2 * Math.PI * tauS);
    return `τ = ${tauS.toFixed(1)} s · fc = ${fcHz.toFixed(3)} Hz`;
  };

  return (
    <div className="panel-grid">
      <div className="panel col-6">
        <div className="panel-header">
          <h2 className="panel-title">
            <Server size={16} color="#f59e0b" />
            {t.kostalInverter}
          </h2>
          <span className={`badge ${invStats.connected ? 'ok' : 'err'}`}>
            {invStats.connected ? t.connected : t.offline}
          </span>
        </div>
        <div className="kv-list">
          <div className="kv-item"><div className="kv-label">{t.mfrModel}</div><div className="kv-val">{invMeta.manufacturer || '—'} {invMeta.model}</div></div>
          <div className="kv-item"><div className="kv-label">{t.serial}</div><div className="kv-val">{invMeta.serial || '—'}</div></div>
          <div className="kv-item"><div className="kv-label">{t.firmware}</div><div className="kv-val">{invMeta.firmware || '—'}</div></div>
          <div className="kv-item"><div className="kv-label">{t.endpoint}</div><div className="kv-val">{invMeta.host || '—'}:{invMeta.port} (ID {invMeta.unit_id})</div></div>
          <div className="kv-item"><div className="kv-label">{t.sunspecModels}</div><div className="kv-val">{invMeta.models || '—'}</div></div>
          <div className="kv-item"><div className="kv-label">{t.pollRateRtt}</div><div className="kv-val">{invStats.effective_hz.toFixed(2)} Hz · {invStats.last_rtt_ms.toFixed(1)} ms</div></div>
          <div className="kv-item"><div className="kv-label">{t.pollsErrors}</div><div className="kv-val">{invStats.total_polls} / {invStats.error_count}</div></div>
          <div className="kv-item"><div className="kv-label">{t.pollDbInterval}</div><div className="kv-val">{status ? `${status.config.inverter_interval_ms} ms → ${status.config.inverter_db_interval_ms} ms` : '—'}</div></div>
          <div className="kv-item"><div className="kv-label">{t.pt1Filter}</div><div className="kv-val">{fmtPt1(status?.config.inverter_filter_tau_ms)}</div></div>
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
            {t.ksemFullName}
          </h2>
          <span className={`badge ${ksemStats.connected ? 'ok' : 'err'}`}>
            {ksemStats.connected ? t.connected : t.offline}
          </span>
        </div>
        <div className="kv-list">
          <div className="kv-item"><div className="kv-label">{t.mfrModel}</div><div className="kv-val">{ksemMeta.manufacturer || '—'} {ksemMeta.model}</div></div>
          <div className="kv-item"><div className="kv-label">{t.serial}</div><div className="kv-val">{ksemMeta.serial || '—'}</div></div>
          <div className="kv-item"><div className="kv-label">{t.firmware}</div><div className="kv-val">{ksemMeta.firmware || '—'}</div></div>
          <div className="kv-item"><div className="kv-label">{t.endpoint}</div><div className="kv-val">{ksemMeta.host || '—'}:{ksemMeta.port} (ID {ksemMeta.unit_id})</div></div>
          <div className="kv-item"><div className="kv-label">{t.sunspecModels}</div><div className="kv-val">{ksemMeta.models || '—'}</div></div>
          <div className="kv-item"><div className="kv-label">{t.pollRateRtt}</div><div className="kv-val">{ksemStats.effective_hz.toFixed(2)} Hz · {ksemStats.last_rtt_ms.toFixed(1)} ms</div></div>
          <div className="kv-item"><div className="kv-label">{t.pollsErrors}</div><div className="kv-val">{ksemStats.total_polls} / {ksemStats.error_count}</div></div>
          <div className="kv-item"><div className="kv-label">{t.pollDbInterval}</div><div className="kv-val">{status ? `${status.config.ksem_interval_ms} ms → ${status.config.ksem_db_interval_ms} ms` : '—'}</div></div>
          <div className="kv-item"><div className="kv-label">{t.pt1Filter}</div><div className="kv-val">{fmtPt1(status?.config.ksem_filter_tau_ms)}</div></div>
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
            {t.sqliteDbTitle}
          </h2>
          <span className="panel-meta">{t.uptime}: {fmtUptime(live.start_time_ms, live.now_ms)}</span>
        </div>
        <div className="kv-list">
          <div className="kv-item"><div className="kv-label">{t.dbFile}</div><div className="kv-val">{status?.config.db_path || '—'}</div></div>
          <div className="kv-item"><div className="kv-label">{t.sizeWal}</div><div className="kv-val">{db ? `${fmtBytes(db.file_bytes)} / ${fmtBytes(db.wal_bytes)}` : '—'}</div></div>
          <div className="kv-item"><div className="kv-label">{t.invRows}</div><div className="kv-val">{db ? db.inverter_rows.toLocaleString(locale) : '—'}</div></div>
          <div className="kv-item"><div className="kv-label">{t.ksemRows}</div><div className="kv-val">{db ? db.ksem_rows.toLocaleString(locale) : '—'}</div></div>
          <div className="kv-item"><div className="kv-label">{t.mpptRows}</div><div className="kv-val">{db ? db.mppt_rows.toLocaleString(locale) : '—'}</div></div>
          <div className="kv-item"><div className="kv-label">{t.eventRows}</div><div className="kv-val">{db ? db.event_rows.toLocaleString(locale) : '—'}</div></div>
          <div className="kv-item">
            <div className="kv-label">{t.rollupRows}</div>
            <div className="kv-val">
              {db
                ? `${(db.hourly_rows ?? 0).toLocaleString(locale)} / ${(db.daily_rows ?? 0).toLocaleString(locale)}`
                : '—'}
            </div>
          </div>
          <div className="kv-item">
            <div className="kv-label">{t.maxSamplesOverflow}</div>
            <div className="kv-val">
              {status
                ? status.config.max_samples > 0
                  ? `${status.config.max_samples.toLocaleString(locale)} (${db ? Math.min(100, (Math.max(db.inverter_rows, db.ksem_rows) / status.config.max_samples) * 100).toFixed(1) : '0.0'}%)`
                  : t.unlimited
                : '—'}
            </div>
          </div>
          <div className="kv-item"><div className="kv-label">{t.oldestEntry}</div><div className="kv-val">{db ? fmtTimestampFull(db.earliest_ms, lang) : '—'}</div></div>
          <div className="kv-item"><div className="kv-label">{t.newestEntry}</div><div className="kv-val">{db ? fmtTimestampFull(db.latest_ms, lang) : '—'}</div></div>
          <div className="kv-item"><div className="kv-label">{t.droppedQueue}</div><div className="kv-val">{live.stats.dropped_inverter} / {live.stats.dropped_ksem}</div></div>
        </div>
      </div>

      <div className="panel col-12">
        <div className="panel-header">
          <h2 className="panel-title">
            <Download size={16} color="#38bdf8" />
            {t.csvExportTitle}
          </h2>
          <span className="panel-meta">
            {fmtTimestampFull(rangeWindow.from, lang)} → {fmtTimestampFull(rangeWindow.to, lang)}
          </span>
        </div>
        <div style={{ display: 'flex', flexWrap: 'wrap', gap: '0.7rem' }}>
          <a className="btn" href={api.exportCsvUrl('inverter', rangeWindow.from, rangeWindow.to)} download>
            <Download size={15} /> {t.csvInverter}
          </a>
          <a className="btn" href={api.exportCsvUrl('ksem', rangeWindow.from, rangeWindow.to)} download>
            <Download size={15} /> {t.csvKsem}
          </a>
          <a className="btn" href={api.exportCsvUrl('mppt', rangeWindow.from, rangeWindow.to)} download>
            <Download size={15} /> {t.csvMppt}
          </a>
          <a className="btn" href={api.exportCsvUrl('events', rangeWindow.from, rangeWindow.to)} download>
            <Download size={15} /> {t.csvEvents}
          </a>
          <a className="btn" href={api.exportCsvUrl('hourly', rangeWindow.from, rangeWindow.to)} download>
            <Download size={15} /> {t.csvHourly}
          </a>
          <a className="btn" href={api.exportCsvUrl('daily', rangeWindow.from, rangeWindow.to)} download>
            <Download size={15} /> {t.csvDaily}
          </a>
        </div>
      </div>
    </div>
  );
}
