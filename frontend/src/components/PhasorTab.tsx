import { useState } from 'react';
import { Monitor, Moon } from 'lucide-react';
import type { LiveSnapshot } from '../api';
import { PhasorDiagram } from './PhasorDiagram';

interface PhasorTabProps {
  live: LiveSnapshot;
}

export function PhasorTab({ live }: PhasorTabProps) {
  const [lightHmi, setLightHmi] = useState(true);
  const k = live.ksem;
  const inv = live.inverter;

  return (
    <>
      <div className="panel" style={{ marginBottom: '1rem', display: 'flex', alignItems: 'center', justifyContent: 'space-between', flexWrap: 'wrap', gap: '0.6rem' }}>
        <div>
          <h2 className="panel-title">Dreiphasen-Zeigerdiagramme (Piller UB-V HMI Stil)</h2>
          <div className="panel-meta">
            Rechtsdrehfeld (IEC): V1 = 0°, V2 = -120°, V3 = +120° · Stromvektor I zeigt Phasenwinkel φ (induktiv nacheilend im Uhrzeigersinn)
          </div>
        </div>
        <button
          type="button"
          className={`toggle-chip ${lightHmi ? 'active' : ''}`}
          onClick={() => setLightHmi((v) => !v)}
        >
          {lightHmi ? <Monitor size={14} /> : <Moon size={14} />}
          {lightHmi ? 'Piller Hell-HMI' : 'Dark-HMI'}
        </button>
      </div>

      <div className="panel-grid">
        <div className="col-6">
          <PhasorDiagram
            title="Status: Netz (KSEM)"
            subtitle={`${live.meta.ksem.model || 'KSEM'} · ${live.stats.ksem.effective_hz.toFixed(1)} Hz Pollrate`}
            statusLabel={live.stats.ksem.connected ? 'Operational' : 'Offline'}
            apparentVA={k.total_va}
            realW={k.total_power_w}
            reactiveVAR={k.total_var}
            powerFactor={k.total_pf}
            frequencyHz={k.freq_hz}
            lightHmi={lightHmi}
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
            title="Status: Wechselrichter (AC)"
            subtitle={`${live.meta.inverter.model || 'PLENTICORE'} · ${live.stats.inverter.effective_hz.toFixed(1)} Hz Pollrate`}
            statusLabel={live.stats.inverter.connected ? 'Operational' : 'Offline'}
            apparentVA={inv.ac_va}
            realW={inv.ac_power_w}
            reactiveVAR={inv.ac_var}
            powerFactor={inv.ac_pf}
            frequencyHz={inv.ac_freq_hz}
            lightHmi={lightHmi}
            phases={[
              { label: '1', voltageV: inv.ac_voltage_l1_v, currentA: inv.ac_current_l1_a },
              { label: '2', voltageV: inv.ac_voltage_l2_v, currentA: inv.ac_current_l2_a },
              { label: '3', voltageV: inv.ac_voltage_l3_v, currentA: inv.ac_current_l3_a },
            ]}
          />
        </div>
      </div>
    </>
  );
}
