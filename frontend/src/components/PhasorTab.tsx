import type { LiveSnapshot } from '../api';
import { inverterStateLabel } from '../format';
import { useI18n } from '../i18n';
import { PhasorDiagram } from './PhasorDiagram';

interface PhasorTabProps {
  live: LiveSnapshot;
}

export function PhasorTab({ live }: PhasorTabProps) {
  const { lang, t } = useI18n();
  const k = live.ksem;
  const inv = live.inverter;
  const ksemActive = live.stats.ksem.enabled && live.ksem.valid;
  const invOff = inv.op_state === 1;
  const acIdle = invOff || Math.abs(inv.ac_power_w) < 10;
  const dcBatOnly = !invOff && acIdle && inv.has_storage && inv.battery.power_w > 15;

  return (
    <>
      <div className="panel" style={{ marginBottom: '1rem' }}>
        <h2 className="panel-title">{t.phasorTitle}</h2>
        <div className="panel-meta" style={{ marginTop: '0.25rem' }}>
          {t.phasorSub}
        </div>
      </div>

      <div className="panel-grid">
        <div className="col-6">
          <PhasorDiagram
            title={t.phasorNetTitle}
            subtitle={`${live.meta.ksem.model || 'KSEM'} · ${live.stats.ksem.effective_hz.toFixed(1)} Hz`}
            connected={live.stats.ksem.connected}
            apparentVA={k.total_va}
            realW={k.total_power_w}
            reactiveVAR={k.total_var}
            powerFactor={k.total_pf}
            frequencyHz={k.freq_hz}
            phases={[
              {
                label: '1',
                voltageV: k.l1.voltage_v,
                currentA: k.l1.current_a,
                powerW: k.l1.power_w,
                reactiveVAR: k.l1.var,
                pf: k.l1.pf,
              },
              {
                label: '2',
                voltageV: k.l2.voltage_v,
                currentA: k.l2.current_a,
                powerW: k.l2.power_w,
                reactiveVAR: k.l2.var,
                pf: k.l2.pf,
              },
              {
                label: '3',
                voltageV: k.l3.voltage_v,
                currentA: k.l3.current_a,
                powerW: k.l3.power_w,
                reactiveVAR: k.l3.var,
                pf: k.l3.pf,
              },
            ]}
          />
        </div>

        <div className="col-6">
          <PhasorDiagram
            title={t.phasorInvTitle}
            subtitle={`${live.meta.inverter.model || 'PLENTICORE'} · ${inverterStateLabel(inv.op_state, lang)}${dcBatOnly ? ` · ${t.dcBatteryChargingOnly}` : ''} · ${live.stats.inverter.effective_hz.toFixed(1)} Hz`}
            connected={live.stats.inverter.connected}
            apparentVA={inv.ac_va}
            realW={inv.ac_power_w}
            reactiveVAR={inv.ac_var}
            powerFactor={inv.ac_pf}
            frequencyHz={ksemActive ? k.freq_hz : (inv.ac_freq_hz ?? 0)}
            showGridMetrics={!ksemActive}
            inactive={acIdle}
            referenceMode="generator"
            phases={[
              { label: '1', voltageV: ksemActive ? k.l1.voltage_v : (inv.ac_voltage_l1_v ?? 0), currentA: inv.ac_current_l1_a },
              { label: '2', voltageV: ksemActive ? k.l2.voltage_v : (inv.ac_voltage_l2_v ?? 0), currentA: inv.ac_current_l2_a },
              { label: '3', voltageV: ksemActive ? k.l3.voltage_v : (inv.ac_voltage_l3_v ?? 0), currentA: inv.ac_current_l3_a },
            ]}
          />
        </div>
      </div>
    </>
  );
}
