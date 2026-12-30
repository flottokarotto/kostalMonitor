import { useId } from 'react';

export interface PhasorPhaseInput {
  label: '1' | '2' | '3';
  voltageV: number;
  currentA: number;
  powerW?: number;
  reactiveVAR?: number;
  pf?: number;
}

interface PhasorDiagramProps {
  title: string;
  subtitle?: string;
  statusLabel: string;
  apparentVA: number;
  realW: number;
  reactiveVAR: number;
  powerFactor: number;
  frequencyHz: number;
  phases: [PhasorPhaseInput, PhasorPhaseInput, PhasorPhaseInput];
  lightHmi?: boolean;
}

const V_FULL_SCALE = 260; // V L-N (230 V ≈ 88% of outer ring)
const I_SCALE_STEPS = [2, 5, 10, 16, 25, 40, 63, 100];
const REF_ANGLES_DEG: [number, number, number] = [0, -120, 120]; // IEC positive sequence, CCW

function pickCurrentScale(maxI: number): number {
  const target = Math.max(0.5, maxI * 1.12);
  for (const s of I_SCALE_STEPS) {
    if (s >= target) return s;
  }
  return Math.ceil(target / 20) * 20;
}

function lineToLine(va: number, vb: number): number {
  if (!Number.isFinite(va) || !Number.isFinite(vb) || va <= 0 || vb <= 0) return 0;
  return Math.sqrt(va * va + vb * vb + va * vb);
}

function normalizeDeg(deg: number): number {
  let d = deg;
  while (d > 180) d -= 360;
  while (d <= -180) d += 360;
  return d;
}

function fmtAngleTag(phiDeg: number, powerW: number | undefined, currentA: number): string {
  if (Math.abs(currentA) < 0.02) return '—';
  const dir = powerW !== undefined && powerW < -5 ? ' Einsp.' : '';
  if (Math.abs(phiDeg) < 2 || Math.abs(Math.abs(phiDeg) - 180) < 2) {
    return `${phiDeg.toFixed(1)}°${dir}`;
  }
  const kind = Math.sin((phiDeg * Math.PI) / 180) > 0 ? 'ind.' : 'kap.';
  return `${phiDeg.toFixed(1)}° ${kind}${dir}`;
}

function fmtKW(w: number): string {
  return `${(w / 1000).toFixed(3)} kW`;
}

function fmtKVA(va: number): string {
  return `${(va / 1000).toFixed(3)} kVA`;
}

function fmtKVAR(v: number): string {
  return `${(v / 1000).toFixed(3)} kvar`;
}

export function PhasorDiagram({
  title,
  subtitle,
  statusLabel,
  apparentVA,
  realW,
  reactiveVAR,
  powerFactor,
  frequencyHz,
  phases,
  lightHmi = false,
}: PhasorDiagramProps) {
  const uid = useId().replace(/:/g, '');
  const vMarkerId = `ph-v-${uid}`;
  const iMarkerId = `ph-i-${uid}`;

  const cx = 160;
  const cy = 160;
  const outerR = 112;

  const vColor = lightHmi ? '#0b66c3' : '#38bdf8';
  const iColor = lightHmi ? '#c81e1e' : '#f87171';
  const gridColor = lightHmi ? 'rgba(30, 41, 59, 0.22)' : 'rgba(148, 163, 184, 0.2)';
  const ringStrong = lightHmi ? 'rgba(30, 41, 59, 0.36)' : 'rgba(148, 163, 184, 0.35)';
  const axisLabelColor = lightHmi ? '#475569' : '#64748b';

  const maxI = Math.max(...phases.map((p) => Math.abs(p.currentA)), 0);
  const iScale = pickCurrentScale(maxI);

  const computed = phases.map((p, idx) => {
    const thetaV = REF_ANGLES_DEG[idx];
    const hasPQ =
      p.powerW !== undefined &&
      p.reactiveVAR !== undefined &&
      (Math.abs(p.powerW) > 0.1 || Math.abs(p.reactiveVAR) > 0.1);

    let phiDeg = 0;
    if (hasPQ) {
      phiDeg = (Math.atan2(p.reactiveVAR!, p.powerW!) * 180) / Math.PI;
    } else if (Math.abs(realW) > 0.1 || Math.abs(reactiveVAR) > 0.1) {
      phiDeg = (Math.atan2(reactiveVAR, realW) * 180) / Math.PI;
    }

    phiDeg = normalizeDeg(phiDeg);
    // Positive Q (inductive lagging) -> current lags clockwise behind V (alpha_I = theta_V - phi)
    const alphaI = thetaV - phiDeg;

    const vLen = Math.min(1.06, Math.max(0, p.voltageV / V_FULL_SCALE)) * outerR;
    const iLen = Math.min(1.02, Math.max(0, Math.abs(p.currentA) / iScale)) * (outerR * 0.96);

    const vRad = (thetaV * Math.PI) / 180;
    const iRad = (alphaI * Math.PI) / 180;

    const vx = cx + vLen * Math.cos(vRad);
    const vy = cy - vLen * Math.sin(vRad);
    const ix = cx + iLen * Math.cos(iRad);
    const iy = cy - iLen * Math.sin(iRad);

    const vLabelR = Math.max(vLen, outerR * 0.55) + 15;
    const iLabelR = Math.max(iLen, outerR * 0.36) + 16;

    // Slight nudge if V and I arrows nearly overlap
    const deltaAngle = Math.abs(normalizeDeg(thetaV - alphaI));
    const nudgeRad = deltaAngle < 14 ? (14 * Math.PI) / 180 : 0;

    return {
      ...p,
      thetaV,
      phiDeg,
      alphaI,
      vx,
      vy,
      ix,
      iy,
      iLen,
      vLen,
      vLabelX: cx + vLabelR * Math.cos(vRad),
      vLabelY: cy - vLabelR * Math.sin(vRad),
      iLabelX: cx + iLabelR * Math.cos(iRad - nudgeRad),
      iLabelY: cy - iLabelR * Math.sin(iRad - nudgeRad),
    };
  });

  const v12 = lineToLine(phases[0].voltageV, phases[1].voltageV);
  const v23 = lineToLine(phases[1].voltageV, phases[2].voltageV);
  const v31 = lineToLine(phases[2].voltageV, phases[0].voltageV);

  // Small phase-angle arc for L1 between V1 (0°) and I1
  const l1 = computed[0];
  const arcR = 38;
  const showL1Arc = l1.iLen > 12 && Math.abs(l1.phiDeg) > 1.5 && Math.abs(l1.phiDeg) < 178.5;
  const arcEndX = cx + arcR * Math.cos((l1.alphaI * Math.PI) / 180);
  const arcEndY = cy - arcR * Math.sin((l1.alphaI * Math.PI) / 180);
  // In SVG screen coords (y down): clockwise sweep (1) corresponds to decreasing CCW angle (positive phi)
  const sweepFlag = l1.phiDeg > 0 ? 1 : 0;

  return (
    <div className={`phasor-card ${lightHmi ? 'piller-light' : ''}`}>
      <div className="phasor-header">
        <div>
          <div className="phasor-title">{title}</div>
          {subtitle && <div className="phasor-sub">{subtitle}</div>}
        </div>
        <span className="phasor-status-badge">{statusLabel}</span>
      </div>

      <div className="phasor-body">
        <div className="phasor-dial-wrap">
          <svg
            className="phasor-svg"
            viewBox="0 0 320 320"
            role="img"
            aria-label={`Zeigerdiagramm ${title}`}
          >
            <defs>
              <marker
                id={vMarkerId}
                viewBox="0 0 10 10"
                refX="8.5"
                refY="5"
                markerWidth="6"
                markerHeight="6"
                orient="auto-start-reverse"
              >
                <path d="M 0 1 L 10 5 L 0 9 z" fill={vColor} />
              </marker>
              <marker
                id={iMarkerId}
                viewBox="0 0 10 10"
                refX="8.5"
                refY="5"
                markerWidth="6"
                markerHeight="6"
                orient="auto-start-reverse"
              >
                <path d="M 0 1 L 10 5 L 0 9 z" fill={iColor} />
              </marker>
            </defs>

            {/* Concentric reference rings */}
            <circle cx={cx} cy={cy} r={outerR} fill="none" stroke={ringStrong} strokeWidth="1.2" />
            <circle cx={cx} cy={cy} r={outerR * 0.667} fill="none" stroke={gridColor} strokeWidth="1" strokeDasharray="3 3" />
            <circle cx={cx} cy={cy} r={outerR * 0.333} fill="none" stroke={gridColor} strokeWidth="1" strokeDasharray="3 3" />

            {/* 30° radial guide lines */}
            {[0, 30, 60, 90, 120, 150].map((deg) => {
              const rad = (deg * Math.PI) / 180;
              const dx = outerR * Math.cos(rad);
              const dy = outerR * Math.sin(rad);
              const isAxis = deg === 0 || deg === 90;
              return (
                <line
                  key={deg}
                  x1={cx - dx}
                  y1={cy + dy}
                  x2={cx + dx}
                  y2={cy - dy}
                  stroke={isAxis ? ringStrong : gridColor}
                  strokeWidth={isAxis ? 1 : 0.75}
                />
              );
            })}

            {/* Cardinal angle ticks */}
            <text x={cx + outerR + 6} y={cy - 5} fontSize="9" fill={axisLabelColor}>0°</text>
            <text x={cx} y={cy - outerR - 6} fontSize="9" textAnchor="middle" fill={axisLabelColor}>90°</text>
            <text x={cx - outerR - 6} y={cy - 5} fontSize="9" textAnchor="end" fill={axisLabelColor}>180°</text>
            <text x={cx} y={cy + outerR + 12} fontSize="9" textAnchor="middle" fill={axisLabelColor}>-90°</text>

            {/* L1 phase-shift arc */}
            {showL1Arc && (
              <path
                d={`M ${cx + arcR} ${cy} A ${arcR} ${arcR} 0 0 ${sweepFlag} ${arcEndX} ${arcEndY}`}
                fill="none"
                stroke={iColor}
                strokeWidth="1.2"
                strokeOpacity="0.65"
                strokeDasharray="2 2"
              />
            )}

            {/* Voltage vectors (V1, V2, V3) */}
            {computed.map((p) => (
              p.vLen > 2 && (
                <g key={`v-${p.label}`}>
                  <line
                    x1={cx}
                    y1={cy}
                    x2={p.vx}
                    y2={p.vy}
                    stroke={vColor}
                    strokeWidth="2.2"
                    markerEnd={`url(#${vMarkerId})`}
                  />
                  <text
                    x={p.vLabelX}
                    y={p.vLabelY}
                    textAnchor="middle"
                    dominantBaseline="central"
                    fontSize="12"
                    fontWeight="700"
                    fill={vColor}
                  >
                    V{p.label}
                  </text>
                </g>
              )
            ))}

            {/* Current vectors (I1, I2, I3) */}
            {computed.map((p) => (
              p.iLen > 2 && (
                <g key={`i-${p.label}`}>
                  <line
                    x1={cx}
                    y1={cy}
                    x2={p.ix}
                    y2={p.iy}
                    stroke={iColor}
                    strokeWidth="2.2"
                    markerEnd={`url(#${iMarkerId})`}
                  />
                  <text
                    x={p.iLabelX}
                    y={p.iLabelY}
                    textAnchor="middle"
                    dominantBaseline="central"
                    fontSize="12"
                    fontWeight="700"
                    fill={iColor}
                  >
                    I{p.label}
                  </text>
                </g>
              )
            ))}

            <circle cx={cx} cy={cy} r="3.2" fill={lightHmi ? '#0f172a' : '#f1f5f9'} />
          </svg>
          <div className="phasor-legend">
            <span><i style={{ background: vColor }} /> U-Skala: {V_FULL_SCALE} V</span>
            <span><i style={{ background: iColor }} /> I-Skala: {iScale} A</span>
          </div>
        </div>

        {/* Piller UB-V style tabular readout */}
        <div className="phasor-table">
          <div className="phasor-row"><span>Scheinleistung:</span><strong>{fmtKVA(apparentVA)}</strong></div>
          <div className="phasor-row"><span>Wirkleistung:</span><strong>{fmtKW(realW)}</strong></div>
          <div className="phasor-row"><span>Blindleistung:</span><strong>{fmtKVAR(reactiveVAR)}</strong></div>
          <div className="phasor-row"><span>Leistungsfaktor:</span><strong>{powerFactor.toFixed(3)}</strong></div>
          <div className="phasor-row phasor-sep"><span>Frequenz:</span><strong>{frequencyHz.toFixed(2)} Hz</strong></div>

          <div className="phasor-row"><span>Spannung L1–L2:</span><strong>{v12.toFixed(0)} V</strong></div>
          <div className="phasor-row"><span>Spannung L2–L3:</span><strong>{v23.toFixed(0)} V</strong></div>
          <div className="phasor-row phasor-sep"><span>Spannung L3–L1:</span><strong>{v31.toFixed(0)} V</strong></div>

          <div className="phasor-row"><span>Spannung L1–N:</span><strong>{phases[0].voltageV.toFixed(1)} V</strong></div>
          <div className="phasor-row"><span>Spannung L2–N:</span><strong>{phases[1].voltageV.toFixed(1)} V</strong></div>
          <div className="phasor-row phasor-sep"><span>Spannung L3–N:</span><strong>{phases[2].voltageV.toFixed(1)} V</strong></div>

          <div className="phasor-row"><span>Strom L1:</span><strong>{phases[0].currentA.toFixed(2)} A</strong></div>
          <div className="phasor-row"><span>Strom L2:</span><strong>{phases[1].currentA.toFixed(2)} A</strong></div>
          <div className="phasor-row phasor-sep"><span>Strom L3:</span><strong>{phases[2].currentA.toFixed(2)} A</strong></div>

          <div className="phasor-row"><span>Winkel φ (L1):</span><strong>{fmtAngleTag(computed[0].phiDeg, phases[0].powerW, phases[0].currentA)}</strong></div>
          <div className="phasor-row"><span>Winkel φ (L2):</span><strong>{fmtAngleTag(computed[1].phiDeg, phases[1].powerW, phases[1].currentA)}</strong></div>
          <div className="phasor-row"><span>Winkel φ (L3):</span><strong>{fmtAngleTag(computed[2].phiDeg, phases[2].powerW, phases[2].currentA)}</strong></div>
        </div>
      </div>
    </div>
  );
}
