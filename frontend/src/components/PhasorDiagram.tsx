import { useId } from 'react';
import { fmtPowerFactor } from '../format';
import { useI18n } from '../i18n';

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
  connected: boolean;
  apparentVA: number;
  realW: number;
  reactiveVAR: number;
  powerFactor: number;
  frequencyHz: number;
  showGridMetrics?: boolean;
  inactive?: boolean;
  referenceMode?: 'load' | 'generator';
  phases: [PhasorPhaseInput, PhasorPhaseInput, PhasorPhaseInput];
}

const V_FULL_SCALE = 260;
const I_SCALE_STEPS = [2, 5, 10, 16, 25, 40, 63, 100];
const REF_ANGLES_DEG: [number, number, number] = [0, -120, 120];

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
  connected,
  apparentVA,
  realW,
  reactiveVAR,
  powerFactor,
  frequencyHz,
  showGridMetrics = true,
  inactive = false,
  referenceMode = 'load',
  phases,
}: PhasorDiagramProps) {
  const { t } = useI18n();
  const uid = useId().replace(/:/g, '');
  const vMarkerId = `ph-v-${uid}`;
  const iMarkerId = `ph-i-${uid}`;
  const qSign = referenceMode === 'generator' ? -1 : 1;

  const cx = 160;
  const cy = 160;
  const outerR = 112;

  const vColor = '#38bdf8';
  const iColor = '#f87171';
  const gridColor = 'rgba(148, 163, 184, 0.2)';
  const ringStrong = 'rgba(148, 163, 184, 0.35)';
  const axisLabelColor = '#64748b';

  const fmtAngleTag = (phiDeg: number, powerW: number | undefined, currentA: number): string => {
    if (Math.abs(currentA) < 0.02) return '—';
    const dir = powerW !== undefined && powerW < -5 ? ` ${t.exportShort}` : '';
    if (Math.abs(phiDeg) < 2 || Math.abs(Math.abs(phiDeg) - 180) < 2) {
      return `${phiDeg.toFixed(1)}°${dir}`;
    }
    const kind = Math.sin((phiDeg * Math.PI) / 180) > 0 ? t.inductive : t.capacitive;
    return `${phiDeg.toFixed(1)}° ${kind}${dir}`;
  };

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
      phiDeg = (Math.atan2(qSign * p.reactiveVAR!, p.powerW!) * 180) / Math.PI;
    } else if (Math.abs(realW) > 0.1 || Math.abs(reactiveVAR) > 0.1) {
      phiDeg = (Math.atan2(qSign * reactiveVAR, realW) * 180) / Math.PI;
    }

    phiDeg = normalizeDeg(phiDeg);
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

  const l1 = computed[0];
  const arcR = 38;
  const showL1Arc = l1.iLen > 12 && Math.abs(l1.phiDeg) > 1.5 && Math.abs(l1.phiDeg) < 178.5;
  const arcEndX = cx + arcR * Math.cos((l1.alphaI * Math.PI) / 180);
  const arcEndY = cy - arcR * Math.sin((l1.alphaI * Math.PI) / 180);
  const sweepFlag = l1.phiDeg > 0 ? 1 : 0;

  return (
    <div className="panel phasor-card">
      <div className="panel-header">
        <div>
          <h2 className="panel-title">{title}</h2>
          {subtitle && <div className="phasor-sub">{subtitle}</div>}
        </div>
        <span className={`badge ${connected ? 'ok' : 'err'}`}>
          {connected ? t.connected : t.offline}
        </span>
      </div>

      <div className="phasor-body">
        <div className="phasor-dial-wrap">
          <svg
            className="phasor-svg"
            viewBox="0 0 320 320"
            role="img"
            aria-label={`${t.phasorAria} ${title}`}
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

            <circle cx={cx} cy={cy} r={outerR} fill="none" stroke={ringStrong} strokeWidth="1.2" />
            <circle cx={cx} cy={cy} r={outerR * 0.667} fill="none" stroke={gridColor} strokeWidth="1" strokeDasharray="3 3" />
            <circle cx={cx} cy={cy} r={outerR * 0.333} fill="none" stroke={gridColor} strokeWidth="1" strokeDasharray="3 3" />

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

            <text x={cx + outerR + 6} y={cy - 5} fontSize="9" fill={axisLabelColor}>0°</text>
            <text x={cx} y={cy - outerR - 6} fontSize="9" textAnchor="middle" fill={axisLabelColor}>90°</text>
            <text x={cx - outerR - 6} y={cy - 5} fontSize="9" textAnchor="end" fill={axisLabelColor}>180°</text>
            <text x={cx} y={cy + outerR + 12} fontSize="9" textAnchor="middle" fill={axisLabelColor}>-90°</text>

            {showL1Arc && !inactive && (
              <path
                d={`M ${cx + arcR} ${cy} A ${arcR} ${arcR} 0 0 ${sweepFlag} ${arcEndX} ${arcEndY}`}
                fill="none"
                stroke={iColor}
                strokeWidth="1.2"
                strokeOpacity="0.65"
                strokeDasharray="2 2"
              />
            )}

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

            {!inactive && computed.map((p) => (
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

            <circle cx={cx} cy={cy} r="3.2" fill="#f1f5f9" />
          </svg>
          <div className="phasor-legend">
            <span><i style={{ background: vColor }} /> {t.uScale}: {V_FULL_SCALE} V</span>
            <span><i style={{ background: iColor }} /> {t.iScale}: {iScale} A</span>
          </div>
        </div>

        <div className="phasor-table">
          <div className="phasor-row"><span>{t.apparentPower}:</span><strong>{inactive ? '—' : fmtKVA(apparentVA)}</strong></div>
          <div className="phasor-row"><span>{t.realPower}:</span><strong>{inactive ? '—' : fmtKW(realW)}</strong></div>
          <div className="phasor-row"><span>{t.reactivePower}:</span><strong>{inactive ? '—' : fmtKVAR(reactiveVAR)}</strong></div>
          <div className={`phasor-row${showGridMetrics ? '' : ' phasor-sep'}`}><span>{t.powerFactor}:</span><strong>{inactive ? '—' : fmtPowerFactor(powerFactor, realW, apparentVA, reactiveVAR, maxI, t.inductive, t.capacitive, referenceMode === 'generator')}</strong></div>
          {showGridMetrics && (
            <>
              <div className="phasor-row phasor-sep"><span>{t.frequency}:</span><strong>{frequencyHz.toFixed(2)} Hz</strong></div>

              <div className="phasor-row"><span>{t.voltage} L1–L2:</span><strong>{v12.toFixed(0)} V</strong></div>
              <div className="phasor-row"><span>{t.voltage} L2–L3:</span><strong>{v23.toFixed(0)} V</strong></div>
              <div className="phasor-row phasor-sep"><span>{t.voltage} L3–L1:</span><strong>{v31.toFixed(0)} V</strong></div>

              <div className="phasor-row"><span>{t.voltage} L1–N:</span><strong>{phases[0].voltageV.toFixed(1)} V</strong></div>
              <div className="phasor-row"><span>{t.voltage} L2–N:</span><strong>{phases[1].voltageV.toFixed(1)} V</strong></div>
              <div className="phasor-row phasor-sep"><span>{t.voltage} L3–N:</span><strong>{phases[2].voltageV.toFixed(1)} V</strong></div>
            </>
          )}

          <div className="phasor-row"><span>{t.current} L1:</span><strong>{inactive ? '—' : `${phases[0].currentA.toFixed(2)} A`}</strong></div>
          <div className="phasor-row"><span>{t.current} L2:</span><strong>{inactive ? '—' : `${phases[1].currentA.toFixed(2)} A`}</strong></div>
          <div className="phasor-row phasor-sep"><span>{t.current} L3:</span><strong>{inactive ? '—' : `${phases[2].currentA.toFixed(2)} A`}</strong></div>

          <div className="phasor-row"><span>{t.angle} φ (L1):</span><strong>{inactive ? '—' : fmtAngleTag(computed[0].phiDeg, phases[0].powerW, phases[0].currentA)}</strong></div>
          <div className="phasor-row"><span>{t.angle} φ (L2):</span><strong>{inactive ? '—' : fmtAngleTag(computed[1].phiDeg, phases[1].powerW, phases[1].currentA)}</strong></div>
          <div className="phasor-row"><span>{t.angle} φ (L3):</span><strong>{inactive ? '—' : fmtAngleTag(computed[2].phiDeg, phases[2].powerW, phases[2].currentA)}</strong></div>
        </div>
      </div>
    </div>
  );
}
