import type { LiveSnapshot } from '../api';
import { fmtPower } from '../format';
import { useI18n } from '../i18n';

interface EnergyFlowProps {
  live: LiveSnapshot;
}

export function EnergyFlow({ live }: EnergyFlowProps) {
  const { t } = useI18n();
  const pvW = live.derived.pv_power_w;
  const acW = live.inverter.ac_power_w;
  const batW = live.derived.battery_power_w;
  const gridW = live.derived.grid_power_w;
  const homeW = live.derived.home_consumption_w;
  const soc = live.inverter.battery.soc_pct;
  const hasBat = live.inverter.has_storage;

  const pvActive = pvW > 15;
  const batCharging = batW > 15;
  const batDischarging = batW < -15;
  const gridImport = gridW > 15;
  const gridExport = gridW < -15;
  const homeActive = homeW > 15;

  const strokeWidthFor = (w: number) => Math.min(5, Math.max(2, Math.abs(w) / 1400));

  return (
    <div className="flow-wrap">
      <svg className="flow-svg" viewBox="0 0 760 320" role="img" aria-label={t.flowAria}>
        <line x1="380" y1="82" x2="380" y2="128" stroke="rgba(148,163,184,0.22)" strokeWidth="3" />
        {pvActive && (
          <line
            x1="380" y1="82" x2="380" y2="128"
            stroke="#f59e0b"
            strokeWidth={strokeWidthFor(pvW)}
            className="flow-line-active"
          />
        )}

        <line x1="380" y1="198" x2="380" y2="244" stroke="rgba(148,163,184,0.22)" strokeWidth="3" />
        {hasBat && (batCharging || batDischarging) && (
          <line
            x1="380" y1="198" x2="380" y2="244"
            stroke="#06b6d4"
            strokeWidth={strokeWidthFor(batW)}
            className={batCharging ? 'flow-line-active' : 'flow-line-reverse'}
          />
        )}

        <line x1="448" y1="163" x2="555" y2="163" stroke="rgba(148,163,184,0.22)" strokeWidth="3" />
        {homeActive && (
          <line
            x1="448" y1="163" x2="555" y2="163"
            stroke="#818cf8"
            strokeWidth={strokeWidthFor(homeW)}
            className="flow-line-active"
          />
        )}

        <line x1="205" y1="163" x2="312" y2="163" stroke="rgba(148,163,184,0.22)" strokeWidth="3" />
        {(gridImport || gridExport) && (
          <line
            x1="205" y1="163" x2="312" y2="163"
            stroke={gridImport ? '#ef4444' : '#10b981'}
            strokeWidth={strokeWidthFor(gridW)}
            className={gridImport ? 'flow-line-active' : 'flow-line-reverse'}
          />
        )}

        <g transform="translate(290, 12)">
          <rect width="180" height="70" rx="14" fill="#17233a" stroke={pvActive ? '#f59e0b' : 'rgba(148,163,184,0.25)'} strokeWidth="2" />
          <text x="90" y="25" textAnchor="middle" fill="#94a3b8" fontSize="11" fontWeight="600">{t.flowPvGenerator}</text>
          <text x="90" y="50" textAnchor="middle" fill="#f59e0b" fontSize="20" fontWeight="700">{fmtPower(pvW)}</text>
        </g>

        <g transform="translate(312, 128)">
          <rect width="136" height="70" rx="14" fill="#1e293b" stroke="#38bdf8" strokeWidth="2" />
          <text x="68" y="26" textAnchor="middle" fill="#94a3b8" fontSize="11" fontWeight="600">{t.flowInverter}</text>
          <text x="68" y="48" textAnchor="middle" fill="#f1f5f9" fontSize="16" fontWeight="700">{fmtPower(acW)}</text>
          <text x="68" y="62" textAnchor="middle" fill="#64748b" fontSize="10">
            η {live.derived.efficiency_pct.toFixed(1)}% · {live.inverter.cabinet_temp_c.toFixed(1)} °C
          </text>
        </g>

        <g transform="translate(25, 128)">
          <rect
            width="180" height="70" rx="14" fill="#17233a"
            stroke={gridImport ? '#ef4444' : gridExport ? '#10b981' : 'rgba(148,163,184,0.25)'}
            strokeWidth="2"
          />
          <text x="90" y="25" textAnchor="middle" fill="#94a3b8" fontSize="11" fontWeight="600">
            {(gridImport ? t.gridImport : gridExport ? t.gridExport : t.grid).toUpperCase()}
          </text>
          <text
            x="90" y="50" textAnchor="middle"
            fill={gridImport ? '#f87171' : gridExport ? '#34d399' : '#f1f5f9'}
            fontSize="20" fontWeight="700"
          >
            {fmtPower(Math.abs(gridW))}
          </text>
        </g>

        <g transform="translate(555, 128)">
          <rect width="180" height="70" rx="14" fill="#17233a" stroke="#818cf8" strokeWidth="2" />
          <text x="90" y="25" textAnchor="middle" fill="#94a3b8" fontSize="11" fontWeight="600">{t.flowHome}</text>
          <text x="90" y="50" textAnchor="middle" fill="#a5b4fc" fontSize="20" fontWeight="700">{fmtPower(homeW)}</text>
        </g>

        <g transform="translate(290, 244)">
          <rect
            width="180" height="68" rx="14" fill="#17233a"
            stroke={hasBat ? '#06b6d4' : 'rgba(148,163,184,0.2)'}
            strokeWidth="2"
            opacity={hasBat ? 1 : 0.45}
          />
          <text x="90" y="24" textAnchor="middle" fill="#94a3b8" fontSize="11" fontWeight="600">
            {hasBat ? `${t.flowBattery} · ${soc.toFixed(1)}%` : t.flowBatteryNa}
          </text>
          <text x="90" y="49" textAnchor="middle" fill="#22d3ee" fontSize="18" fontWeight="700">
            {hasBat
              ? `${batCharging ? '+' : batDischarging ? '-' : ''}${fmtPower(Math.abs(batW))}`
              : '—'}
          </text>
        </g>

        <text x="258" y="152" textAnchor="middle" fill="#64748b" fontSize="10">
          {gridImport ? t.flowImportDir : gridExport ? t.flowExportDir : ''}
        </text>
        <text x="502" y="152" textAnchor="middle" fill="#64748b" fontSize="10">
          {homeActive ? t.flowLoadDir : ''}
        </text>
        <text x="415" y="226" textAnchor="start" fill="#64748b" fontSize="10">
          {hasBat && batCharging ? t.flowChargeDir : hasBat && batDischarging ? t.flowDischargeDir : ''}
        </text>
      </svg>
    </div>
  );
}
