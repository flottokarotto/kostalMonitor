import { createContext, useContext, useEffect, useState, type ReactNode } from 'react';

export type Lang = 'de' | 'en';

export interface Translations {
  docTitle: string;
  navAria: string;
  tabOverview: string;
  tabPhasor: string;
  tabInverter: string;
  tabKsem: string;
  tabBattery: string;
  tabEvents: string;
  tabSystem: string;
  simulation: string;
  invShort: string;
  ksemShort: string;
  offline: string;
  connected: string;
  autarky: string;
  selfConsumption: string;
  pause: string;
  rangeTitle: string;
  refreshTitle: string;
  wsStreamTitle: string;
  wsLive: string;
  wsPaused: string;
  wsConnecting: string;
  wsReconnecting: string;
  refreshNow: string;
  connIssue: string;
  connectingBackend: string;
  httpErrorPrefix: string;
  connError: string;
  historyError: string;

  // Overview
  pvPower: string;
  homeConsumption: string;
  gridImport: string;
  gridExport: string;
  grid: string;
  batteryStorage: string;
  charging: string;
  discharging: string;
  standby: string;
  noBatteryDetected: string;
  dailyYield: string;
  total: string;
  liveEnergyFlow: string;
  asOf: string;
  powerTimelineTitle: string;
  minMaxEnvelope: string;
  points: string;
  bucket: string;
  loadingData: string;
  pvDc: string;
  home: string;
  gridLegend: string;
  batteryChargeLegend: string;
  pvMax: string;
  pvMin: string;
  dailyBalanceTitle: string;
  monthlyBalanceTitle: string;
  yearlyBalanceTitle: string;
  granDay: string;
  granMonth: string;
  granYear: string;
  daysRecorded: string;
  monthsRecorded: string;
  yearsRecorded: string;
  periodYield: string;
  periodImportExport: string;
  periodAutarky: string;
  periodPeaks: string;
  periodGridRange: string;
  peakPv: string;
  peakLoad: string;
  pvYield: string;
  exportLabel: string;
  importLabel: string;

  // Energy Flow SVG
  flowAria: string;
  flowPvGenerator: string;
  flowInverter: string;
  flowHome: string;
  flowBattery: string;
  flowBatteryNa: string;
  flowImportDir: string;
  flowExportDir: string;
  flowLoadDir: string;
  flowChargeDir: string;
  flowDischargeDir: string;

  // Phasor
  phasorTitle: string;
  phasorSub: string;
  phasorNetTitle: string;
  phasorInvTitle: string;
  phasorKsemEmbeddedTitle: string;
  phasorKsemEmbeddedSub: string;
  phasorInvEmbeddedTitle: string;
  phasorInvEmbeddedSub: string;
  phasorAria: string;
  uScale: string;
  iScale: string;
  apparentPower: string;
  realPower: string;
  reactivePower: string;
  powerFactor: string;
  frequency: string;
  voltage: string;
  current: string;
  angle: string;
  inductive: string;
  capacitive: string;
  exportShort: string;

  // Inverter
  dcInputPower: string;
  acOutputPower: string;
  efficiencyAndState: string;
  temperature: string;
  heatsink: string;
  active: string;
  inactive: string;
  dcBatteryChargingOnly: string;
  mpptPowerPerString: string;
  mpptVoltagePerString: string;
  acMeasurementsTitle: string;
  voltageCurrent: string;
  totalEnergyAc: string;

  // KSEM
  phase: string;
  phasePowerTitle: string;
  phaseVoltageTitle: string;
  gridFreqTitle: string;
  currentLabel: string;
  countersAndQuality: string;
  totalImport: string;
  totalExport: string;
  totalRealPower: string;
  powerFactorCosPhi: string;

  // Battery
  noBatteryTitle: string;
  noBatteryDesc: string;
  batteryAlarmBanner: string;
  socTitle: string;
  batteryMetricsTitle: string;
  batteryPowerLabel: string;
  sohLabel: string;
  cyclesLabel: string;
  cellVMin: string;
  cellVAvg: string;
  cellVMax: string;
  socTimelineTitle: string;
  batPowerTimelineTitle: string;

  // System
  kostalInverter: string;
  ksemFullName: string;
  mfrModel: string;
  serial: string;
  firmware: string;
  endpoint: string;
  sunspecModels: string;
  pollRateRtt: string;
  pollsErrors: string;
  pollDbInterval: string;
  pt1Filter: string;
  filterOff: string;
  sqliteDbTitle: string;
  uptime: string;
  dbFile: string;
  sizeWal: string;
  invRows: string;
  ksemRows: string;
  mpptRows: string;
  maxSamplesOverflow: string;
  unlimited: string;
  oldestEntry: string;
  newestEntry: string;
  droppedQueue: string;
  csvExportTitle: string;
  csvInverter: string;
  csvKsem: string;
  csvMppt: string;
  csvEvents: string;
  csvHourly: string;
  csvDaily: string;
  eventRows: string;
  rollupRows: string;

  // Events tab
  eventsActive: string;
  eventsTotal: string;
  eventsWarning: string;
  eventsCritical: string;
  eventsLogTitle: string;
  eventsEmpty: string;
  eventsAll: string;
  eventsThresholdsTitle: string;
  eventsTraceTitle: string;
  eventsTraceSelectHint: string;
  eventsTraceEmpty: string;
  eventsTraceLoading: string;
  eventsColTime: string;
  eventsColType: string;
  eventsColSource: string;
  eventsColSeverity: string;
  eventsColTrigger: string;
  eventsColPeak: string;
  eventsColThreshold: string;
  eventsColDuration: string;
  eventsColState: string;
  eventsStateActive: string;
  eventsStateCleared: string;
  eventsStateInterrupted: string;
  eventsActiveShort: string;
  eventsClearedShort: string;
  eventsRawNote: string;
  evTypeOverVoltage: string;
  evTypeUnderVoltage: string;
  evTypeVoltageUnbalance: string;
  evTypeOverFrequency: string;
  evTypeUnderFrequency: string;
  evTypeOverTemp: string;
  evTypeInverterFault: string;
  evTypeBatteryAlarm: string;
  evTypeDeviceOffline: string;
  evTypeDemoCapture: string;
  evTypeSunSpecInverter: string;
  evTypeSunSpecMppt: string;
  evTypeSunSpecMeter: string;
  eventsDemoBtn: string;
  eventsDemoRecording: string;

  // Grid Quality / EN 50160
  pqTitle: string;
  pqSub: string;
  pqCompliant: string;
  pqNonCompliant: string;
  pqNoData: string;
  pqSamples: string;
  pqBuckets10m: string;
  pqTableTitle: string;
  pqMetric: string;
  pqLimit: string;
  pqMinMax: string;
  pqInBand: string;
  pqStatus: string;
  pqUnbalance: string;
  pqTightBand: string;
  pqImpTitle: string;
  pqImpSub: string;
  pqImpRL: string;
  pqImpRLN: string;
  pqImpRN: string;
  pqImpSteps: string;
  pqImpRecentSteps: string;
  pqImpNoSteps: string;
  pqImpStepTime: string;
  pqImpStepType: string;
  pqAsymTitle: string;
  pqAsymSub: string;
  pqAsymMaxSpread: string;
  pqAsymAvgPeak: string;
  pqRmsChartTitle: string;
  pqRmsChartSub: string;
  pqLoading: string;
  pqInSpec: string;
  pqOutOfSpec: string;
  pqElevated: string;
  pqHigh: string;
  pqNearLimit: string;
  pqVdeLimit: string;
  pqIecRef: string;
  loginTitle: string;
  loginSubtitle: string;
  passwordLabel: string;
  passwordPlaceholder: string;
  loginButton: string;
  loggingIn: string;
  invalidPassword: string;
  tooManyAttempts: string;
  logout: string;
}

const DE: Translations = {
  docTitle: 'KostalMonitor — Echtzeit PV & KSEM Dashboard',
  navAria: 'Navigation',
  tabOverview: 'Übersicht',
  tabPhasor: 'Phasor',
  tabInverter: 'Wechselrichter',
  tabKsem: 'KSEM / Netz',
  tabBattery: 'Batterie',
  tabEvents: 'Ereignisse',
  tabSystem: 'System & Export',
  simulation: 'SIMULATION',
  invShort: 'WR',
  ksemShort: 'KSEM',
  offline: 'Offline',
  connected: 'Verbunden',
  autarky: 'Autarkie',
  selfConsumption: 'Eigenverbrauch',
  pause: 'Pause',
  rangeTitle: 'Zeitfenster für Diagramme',
  refreshTitle: 'Live-Aktualisierungsrate',
  wsStreamTitle: 'WebSocket-Livestream (/ws)',
  wsLive: 'WS Live',
  wsPaused: 'WS Pause',
  wsConnecting: 'WS Verbinde...',
  wsReconnecting: 'WS Reconnect...',
  refreshNow: 'Jetzt aktualisieren',
  connIssue: 'Verbindungsproblem',
  connectingBackend: 'Verbinde mit KostalMonitor Backend',
  httpErrorPrefix: 'HTTP',
  connError: 'Verbindungsfehler',
  historyError: 'Fehler beim Laden der Verlaufsdaten',

  pvPower: 'PV-Leistung',
  homeConsumption: 'Hausverbrauch',
  gridImport: 'Netzbezug',
  gridExport: 'Netzeinspeisung',
  grid: 'Stromnetz',
  batteryStorage: 'Batteriespeicher',
  charging: 'Lädt',
  discharging: 'Entlädt',
  standby: 'Standby',
  noBatteryDetected: 'Kein Speicher erkannt',
  dailyYield: 'Tagesertrag',
  total: 'Gesamt',
  liveEnergyFlow: 'Live-Energiefluss',
  asOf: 'Stand',
  powerTimelineTitle: 'Leistungsverlauf (hochauflösend)',
  minMaxEnvelope: 'Min/Max Hüllkurve',
  points: 'Punkte',
  bucket: 'Bucket',
  loadingData: 'Lade Daten...',
  pvDc: 'PV (DC)',
  home: 'Haus',
  gridLegend: 'Netz (+Bezug / -Einsp.)',
  batteryChargeLegend: 'Batterie (+Lädt)',
  pvMax: 'PV Max',
  pvMin: 'PV Min',
  dailyBalanceTitle: 'Tages-Energiebilanz (letzte 30 Tage)',
  monthlyBalanceTitle: 'Monats-Energiebilanz (letzte 12 Monate)',
  yearlyBalanceTitle: 'Jahres-Energiebilanz (Langzeit-Rollup)',
  granDay: 'Tage',
  granMonth: 'Monate',
  granYear: 'Jahre',
  daysRecorded: 'Tage erfasst',
  monthsRecorded: 'Monate erfasst',
  yearsRecorded: 'Jahre erfasst',
  periodYield: 'PV-Ertrag (Zeitraum)',
  periodImportExport: 'Bezug / Einspeisung',
  periodAutarky: 'Autarkie / Verbrauch',
  periodPeaks: 'Spitzenlast PV / Haus',
  periodGridRange: 'Netzbereich U / f',
  peakPv: 'PV-Spitze',
  peakLoad: 'Last-Spitze',
  pvYield: 'PV-Ertrag',
  exportLabel: 'Einspeisung',
  importLabel: 'Netzbezug',

  flowAria: 'Energieflussdiagramm',
  flowPvGenerator: 'PV-GENERATOR',
  flowInverter: 'WECHSELRICHTER',
  flowHome: 'HAUSVERBRAUCH',
  flowBattery: 'BATTERIE',
  flowBatteryNa: 'BATTERIE (N/A)',
  flowImportDir: 'Bezug →',
  flowExportDir: '← Einspeisung',
  flowLoadDir: 'Last →',
  flowChargeDir: 'Laden ↓',
  flowDischargeDir: 'Entladen ↑',

  phasorTitle: 'Dreiphasen-Zeigerdiagramme',
  phasorSub: 'Rechtsdrehfeld (IEC): V1 = 0°, V2 = -120°, V3 = +120° · Stromzeiger I mit Phasenwinkel φ',
  phasorNetTitle: 'Netz (KSEM)',
  phasorInvTitle: 'Wechselrichter (AC)',
  phasorKsemEmbeddedTitle: 'Zeigerdiagramm Netz (KSEM)',
  phasorKsemEmbeddedSub: '4-Quadranten-Phasenwinkel aus P & Q je Außenleiter',
  phasorInvEmbeddedTitle: 'Zeigerdiagramm Wechselrichter (AC)',
  phasorInvEmbeddedSub: 'Spannungs- & Stromzeiger aus SunSpec Model 103',
  phasorAria: 'Zeigerdiagramm',
  uScale: 'U-Skala',
  iScale: 'I-Skala',
  apparentPower: 'Scheinleistung',
  realPower: 'Wirkleistung',
  reactivePower: 'Blindleistung',
  powerFactor: 'Leistungsfaktor',
  frequency: 'Frequenz',
  voltage: 'Spannung',
  current: 'Strom',
  angle: 'Winkel',
  inductive: 'ind.',
  capacitive: 'kap.',
  exportShort: 'Einsp.',

  dcInputPower: 'DC-Eingangsleistung',
  acOutputPower: 'AC-Ausgangsleistung',
  efficiencyAndState: 'Wirkungsgrad & Status',
  temperature: 'Temperatur',
  heatsink: 'Kühlkörper',
  active: 'Aktiv',
  inactive: 'Inaktiv',
  dcBatteryChargingOnly: 'Nur DC-Batterieladung',
  mpptPowerPerString: 'MPPT-Leistung pro String',
  mpptVoltagePerString: 'MPPT-Spannung pro String',
  acMeasurementsTitle: 'AC-Messwerte & Energiezähler',
  voltageCurrent: 'Spannung / Strom',
  totalEnergyAc: 'Gesamtenergie (AC)',

  phase: 'Phase',
  phasePowerTitle: 'Phasenleistung (L1 / L2 / L3)',
  phaseVoltageTitle: 'Phasenspannungen (L-N)',
  gridFreqTitle: 'Netzfrequenz (hochauflösend)',
  currentLabel: 'Aktuell',
  countersAndQuality: 'Zählerstände & Leistungsqualität',
  totalImport: 'Netzbezug gesamt',
  totalExport: 'Netzeinspeisung gesamt',
  totalRealPower: 'Wirkleistung gesamt',
  powerFactorCosPhi: 'Leistungsfaktor (cos φ)',

  noBatteryTitle: 'Kein Batteriespeicher erkannt',
  noBatteryDesc: 'Der verbundene Wechselrichter meldet kein SunSpec-Speichermodell (Model 124 / 802).',
  batteryAlarmBanner: 'Aktiver Batterie-Alarm im Wechselrichter (Model 802)!',
  socTitle: 'Ladezustand (SOC)',
  batteryMetricsTitle: 'Batterie-Kennwerte (Model 124 / 802)',
  batteryPowerLabel: 'Leistung (+Lädt / -Entlädt)',
  sohLabel: 'SOH (Gesundheit)',
  cyclesLabel: 'Ladezyklen',
  cellVMin: 'Zellspannung Min',
  cellVAvg: 'Zellspannung Ø',
  cellVMax: 'Zellspannung Max',
  socTimelineTitle: 'SOC-Verlauf (%)',
  batPowerTimelineTitle: 'Lade-/Entladeleistung (W)',

  kostalInverter: 'Kostal Wechselrichter',
  ksemFullName: 'Kostal Smart Energy Meter (KSEM)',
  mfrModel: 'Hersteller / Modell',
  serial: 'Seriennummer',
  firmware: 'Firmware',
  endpoint: 'Endpunkt',
  sunspecModels: 'SunSpec Modelle',
  pollRateRtt: 'Abrufrate / RTT',
  pollsErrors: 'Polls / Fehler',
  pollDbInterval: 'Poll → DB-Intervall',
  pt1Filter: 'PT1 Anti-Aliasing-Filter',
  filterOff: 'Aus',
  sqliteDbTitle: 'SQLite Datenbank (WAL-Modus)',
  uptime: 'Laufzeit',
  dbFile: 'Datenbankdatei',
  sizeWal: 'Dateigröße / WAL',
  invRows: 'Wechselrichter-Zeilen',
  ksemRows: 'KSEM-Zeilen',
  mpptRows: 'MPPT-String-Zeilen',
  maxSamplesOverflow: 'Max. Samples (Überlauf)',
  unlimited: 'Unbegrenzt',
  oldestEntry: 'Ältester Eintrag',
  newestEntry: 'Neuester Eintrag',
  droppedQueue: 'Verworfene Queue-Einträge',
  csvExportTitle: 'CSV-Export (aktives Zeitfenster)',
  csvInverter: 'Wechselrichter CSV',
  csvKsem: 'KSEM / Netz CSV',
  csvMppt: 'MPPT Strings CSV',
  csvEvents: 'Ereignisse CSV',
  csvHourly: 'Stunden-Rollups CSV',
  csvDaily: 'Tages-Rollups CSV',
  eventRows: 'Ereignis-Zeilen',
  rollupRows: 'Rollups (1h / 1d)',

  eventsActive: 'Aktive Ereignisse',
  eventsTotal: 'Erfasste Ereignisse',
  eventsWarning: 'Warnungen',
  eventsCritical: 'Kritisch',
  eventsLogTitle: 'Ereignisprotokoll (Netzqualität & System)',
  eventsEmpty: 'Keine Ereignisse im gewählten Zeitfenster (letzte 24 h / aktives Fenster).',
  eventsAll: 'Alle',
  eventsThresholdsTitle: 'Aktive Schwellwerte (Rohwerte vor PT1-Filter)',
  eventsTraceTitle: 'Hochauflösender Rohwert-Verlauf (Pre-/Post-Trigger)',
  eventsTraceSelectHint: 'Ereignis in der Tabelle anklicken, um den Rohwert-Verlauf anzuzeigen.',
  eventsTraceEmpty: 'Für dieses Ereignis ist kein Verlauf gespeichert.',
  eventsTraceLoading: 'Lade Verlauf...',
  eventsColTime: 'Startzeit',
  eventsColType: 'Ereignis',
  eventsColSource: 'Quelle / Kanal',
  eventsColSeverity: 'Stufe',
  eventsColTrigger: 'Auslöser',
  eventsColPeak: 'Spitze',
  eventsColThreshold: 'Grenze',
  eventsColDuration: 'Dauer',
  eventsColState: 'Status',
  eventsStateActive: 'Aktiv',
  eventsStateCleared: 'Beendet',
  eventsStateInterrupted: 'Unterbrochen',
  eventsActiveShort: 'aktiv',
  eventsClearedShort: 'beendet',
  eventsRawNote: 'Ungefilterte Rohwerte vor PT1 & Dezimierung',
  evTypeOverVoltage: 'Überspannung',
  evTypeUnderVoltage: 'Unterspannung',
  evTypeVoltageUnbalance: 'Spannungsunsymmetrie',
  evTypeOverFrequency: 'Überfrequenz',
  evTypeUnderFrequency: 'Unterfrequenz',
  evTypeOverTemp: 'Übertemperatur',
  evTypeInverterFault: 'WR-Störung',
  evTypeBatteryAlarm: 'Batterie-Alarm',
  evTypeDeviceOffline: 'Gerät offline',
  evTypeDemoCapture: 'Demo-Aufnahme',
  evTypeSunSpecInverter: 'WR-SunSpec-Ereignis',
  evTypeSunSpecMppt: 'MPPT-SunSpec-Ereignis',
  evTypeSunSpecMeter: 'KSEM-SunSpec-Ereignis',
  eventsDemoBtn: 'Demo-Waveform',
  eventsDemoRecording: 'Nehme auf (~5 s)...',

  pqTitle: 'Netzqualität & Netzdiagnose (EN 50160)',
  pqSub: '10-Minuten-RMS-Mittelwerte, 10-Sekunden-Frequenz, Lastsprung-Impedanz & Phasen-Schieflast',
  pqCompliant: 'EN 50160 OK',
  pqNonCompliant: 'Abweichung',
  pqNoData: 'Keine Daten',
  pqSamples: 'Samples',
  pqBuckets10m: '10-min-Fenster',
  pqTableTitle: 'EN-50160-Bewertung',
  pqMetric: 'Messgröße',
  pqLimit: 'Grenzwert',
  pqMinMax: 'Min / Max',
  pqInBand: 'Im Band',
  pqStatus: 'Status',
  pqUnbalance: 'Unsymmetrie',
  pqTightBand: '±0,1 Hz',
  pqImpTitle: 'Netzimpedanz-Schätzung (Lastsprünge)',
  pqImpSub: 'Median aus stationären Stromsprüngen ≥ 4 A (3-phasig → R_L, 1-phasig → R_L+N)',
  pqImpRL: 'R_L (Außenleiter, 3P)',
  pqImpRLN: 'R_L+N (Schleife, 1P)',
  pqImpRN: 'R_N (abgeleitet)',
  pqImpSteps: 'Sprünge',
  pqImpRecentSteps: 'Letzte erkannte Lastsprünge',
  pqImpNoSteps: 'Noch keine sauberen Lastsprünge ≥ 4 A im gewählten Zeitraum erkannt.',
  pqImpStepTime: 'Zeit',
  pqImpStepType: 'Typ / Phase',
  pqAsymTitle: 'Phasen-Schieflast (L1 / L2 / L3)',
  pqAsymSub: 'Anteil an der Gesamt-Last über den gewählten Zeitraum',
  pqAsymMaxSpread: 'Max. Spreizung',
  pqAsymAvgPeak: 'Ø / Spitze',
  pqRmsChartTitle: '10-Minuten-RMS-Spannung & Unsymmetrie',
  pqRmsChartSub: 'EN-50160-Verlauf (Grenze Unsymmetrie: 2,0 %)',
  pqLoading: 'Berechne Netzdiagnose...',
  pqInSpec: 'In Toleranz',
  pqOutOfSpec: 'Außerhalb',
  pqElevated: 'Erhöht',
  pqHigh: 'Hoch',
  pqNearLimit: 'Nahe Grenze',
  pqVdeLimit: 'Grenze VDE: 4,6 kW / 20 A',
  pqIecRef: 'IEC-Ref.',
  loginTitle: 'KostalMonitor',
  loginSubtitle: 'Bitte Passwort eingeben, um fortzufahren.',
  passwordLabel: 'Passwort',
  passwordPlaceholder: 'Passwort eingeben',
  loginButton: 'Anmelden',
  loggingIn: 'Prüfe...',
  invalidPassword: 'Falsches Passwort.',
  tooManyAttempts: 'Zu viele Fehlversuche – bitte kurz warten.',
  logout: 'Abmelden',
};

const EN: Translations = {
  docTitle: 'KostalMonitor — Real-Time PV & KSEM Dashboard',
  navAria: 'Navigation',
  tabOverview: 'Overview',
  tabPhasor: 'Phasor',
  tabInverter: 'Inverter',
  tabKsem: 'KSEM / Grid',
  tabBattery: 'Battery',
  tabEvents: 'Events',
  tabSystem: 'System & Export',
  simulation: 'SIMULATION',
  invShort: 'INV',
  ksemShort: 'KSEM',
  offline: 'Offline',
  connected: 'Connected',
  autarky: 'Autarky',
  selfConsumption: 'Self-cons.',
  pause: 'Pause',
  rangeTitle: 'Chart time window',
  refreshTitle: 'Live refresh rate',
  wsStreamTitle: 'WebSocket live stream (/ws)',
  wsLive: 'WS Live',
  wsPaused: 'WS Paused',
  wsConnecting: 'WS Connecting...',
  wsReconnecting: 'WS Reconnecting...',
  refreshNow: 'Refresh now',
  connIssue: 'Connection issue',
  connectingBackend: 'Connecting to KostalMonitor backend',
  httpErrorPrefix: 'HTTP',
  connError: 'Connection error',
  historyError: 'Failed to load history data',

  pvPower: 'PV Power',
  homeConsumption: 'Home Consumption',
  gridImport: 'Grid Import',
  gridExport: 'Grid Export',
  grid: 'Grid',
  batteryStorage: 'Battery Storage',
  charging: 'Charging',
  discharging: 'Discharging',
  standby: 'Standby',
  noBatteryDetected: 'No battery detected',
  dailyYield: 'Daily Yield',
  total: 'Total',
  liveEnergyFlow: 'Live Energy Flow',
  asOf: 'Updated',
  powerTimelineTitle: 'Power Timeline (High Resolution)',
  minMaxEnvelope: 'Min/Max envelope',
  points: 'points',
  bucket: 'Bucket',
  loadingData: 'Loading data...',
  pvDc: 'PV (DC)',
  home: 'Home',
  gridLegend: 'Grid (+Import / -Export)',
  batteryChargeLegend: 'Battery (+Charge)',
  pvMax: 'PV Max',
  pvMin: 'PV Min',
  dailyBalanceTitle: 'Daily Energy Balance (Last 30 Days)',
  monthlyBalanceTitle: 'Monthly Energy Balance (Last 12 Months)',
  yearlyBalanceTitle: 'Yearly Energy Balance (Long-Term Rollup)',
  granDay: 'Days',
  granMonth: 'Months',
  granYear: 'Years',
  daysRecorded: 'days recorded',
  monthsRecorded: 'months recorded',
  yearsRecorded: 'years recorded',
  periodYield: 'PV Yield (Period)',
  periodImportExport: 'Import / Export',
  periodAutarky: 'Autarky / Load',
  periodPeaks: 'Peak PV / Load',
  periodGridRange: 'Grid Range U / f',
  peakPv: 'Peak PV',
  peakLoad: 'Peak Load',
  pvYield: 'PV Yield',
  exportLabel: 'Export',
  importLabel: 'Import',

  flowAria: 'Energy flow diagram',
  flowPvGenerator: 'PV GENERATOR',
  flowInverter: 'INVERTER',
  flowHome: 'HOME LOAD',
  flowBattery: 'BATTERY',
  flowBatteryNa: 'BATTERY (N/A)',
  flowImportDir: 'Import →',
  flowExportDir: '← Export',
  flowLoadDir: 'Load →',
  flowChargeDir: 'Charge ↓',
  flowDischargeDir: 'Discharge ↑',

  phasorTitle: 'Three-Phase Phasor Diagrams',
  phasorSub: 'Positive sequence (IEC): V1 = 0°, V2 = -120°, V3 = +120° · Current vector I with phase angle φ',
  phasorNetTitle: 'Grid (KSEM)',
  phasorInvTitle: 'Inverter (AC)',
  phasorKsemEmbeddedTitle: 'Phasor Diagram — Grid (KSEM)',
  phasorKsemEmbeddedSub: '4-quadrant phase angles from per-phase P & Q',
  phasorInvEmbeddedTitle: 'Phasor Diagram — Inverter (AC)',
  phasorInvEmbeddedSub: 'Voltage & current vectors from SunSpec Model 103',
  phasorAria: 'Phasor diagram',
  uScale: 'V scale',
  iScale: 'I scale',
  apparentPower: 'Apparent power',
  realPower: 'Real power',
  reactivePower: 'Reactive power',
  powerFactor: 'Power factor',
  frequency: 'Frequency',
  voltage: 'Voltage',
  current: 'Current',
  angle: 'Angle',
  inductive: 'ind.',
  capacitive: 'cap.',
  exportShort: 'exp.',

  dcInputPower: 'DC Input Power',
  acOutputPower: 'AC Output Power',
  efficiencyAndState: 'Efficiency & State',
  temperature: 'Temperature',
  heatsink: 'Heatsink',
  active: 'Active',
  inactive: 'Inactive',
  dcBatteryChargingOnly: 'DC battery charging only',
  mpptPowerPerString: 'MPPT Power per String',
  mpptVoltagePerString: 'MPPT Voltage per String',
  acMeasurementsTitle: 'AC Measurements & Energy Counter',
  voltageCurrent: 'Voltage / Current',
  totalEnergyAc: 'Total Energy (AC)',

  phase: 'Phase',
  phasePowerTitle: 'Phase Power (L1 / L2 / L3)',
  phaseVoltageTitle: 'Phase Voltages (L-N)',
  gridFreqTitle: 'Grid Frequency (High Resolution)',
  currentLabel: 'Current',
  countersAndQuality: 'Energy Counters & Power Quality',
  totalImport: 'Total Grid Import',
  totalExport: 'Total Grid Export',
  totalRealPower: 'Total Real Power',
  powerFactorCosPhi: 'Power Factor (cos φ)',

  noBatteryTitle: 'No Battery Storage Detected',
  noBatteryDesc: 'The connected inverter does not expose a SunSpec storage model (Model 124 / 802).',
  batteryAlarmBanner: 'Active battery alarm reported by inverter (Model 802)!',
  socTitle: 'State of Charge (SOC)',
  batteryMetricsTitle: 'Battery Metrics (Model 124 / 802)',
  batteryPowerLabel: 'Power (+Charge / -Discharge)',
  sohLabel: 'SOH (Health)',
  cyclesLabel: 'Charge Cycles',
  cellVMin: 'Cell Voltage Min',
  cellVAvg: 'Cell Voltage Avg',
  cellVMax: 'Cell Voltage Max',
  socTimelineTitle: 'SOC History (%)',
  batPowerTimelineTitle: 'Charge/Discharge Power (W)',

  kostalInverter: 'Kostal Inverter',
  ksemFullName: 'Kostal Smart Energy Meter (KSEM)',
  mfrModel: 'Manufacturer / Model',
  serial: 'Serial Number',
  firmware: 'Firmware',
  endpoint: 'Endpoint',
  sunspecModels: 'SunSpec Models',
  pollRateRtt: 'Poll Rate / RTT',
  pollsErrors: 'Polls / Errors',
  pollDbInterval: 'Poll → DB Interval',
  pt1Filter: 'PT1 Anti-Aliasing Filter',
  filterOff: 'Off',
  sqliteDbTitle: 'SQLite Database (WAL mode)',
  uptime: 'Uptime',
  dbFile: 'Database File',
  sizeWal: 'File Size / WAL',
  invRows: 'Inverter Rows',
  ksemRows: 'KSEM Rows',
  mpptRows: 'MPPT String Rows',
  maxSamplesOverflow: 'Max Samples (Overflow)',
  unlimited: 'Unlimited',
  oldestEntry: 'Oldest Entry',
  newestEntry: 'Newest Entry',
  droppedQueue: 'Dropped Queue Entries',
  csvExportTitle: 'CSV Export (Active Window)',
  csvInverter: 'Inverter CSV',
  csvKsem: 'KSEM / Grid CSV',
  csvMppt: 'MPPT Strings CSV',
  csvEvents: 'Events CSV',
  csvHourly: 'Hourly Rollups CSV',
  csvDaily: 'Daily Rollups CSV',
  eventRows: 'Event Rows',
  rollupRows: 'Rollups (1h / 1d)',

  eventsActive: 'Active Events',
  eventsTotal: 'Recorded Events',
  eventsWarning: 'Warnings',
  eventsCritical: 'Critical',
  eventsLogTitle: 'Event Log (Power Quality & System)',
  eventsEmpty: 'No events recorded in the selected window.',
  eventsAll: 'All',
  eventsThresholdsTitle: 'Active Thresholds (Raw Pre-PT1 Samples)',
  eventsTraceTitle: 'High-Resolution Raw Waveform (Pre-/Post-Trigger)',
  eventsTraceSelectHint: 'Click an event row to inspect its captured raw waveform.',
  eventsTraceEmpty: 'No waveform trace stored for this event.',
  eventsTraceLoading: 'Loading trace...',
  eventsColTime: 'Start Time',
  eventsColType: 'Event',
  eventsColSource: 'Source / Channel',
  eventsColSeverity: 'Severity',
  eventsColTrigger: 'Trigger',
  eventsColPeak: 'Peak',
  eventsColThreshold: 'Limit',
  eventsColDuration: 'Duration',
  eventsColState: 'State',
  eventsStateActive: 'Active',
  eventsStateCleared: 'Cleared',
  eventsStateInterrupted: 'Interrupted',
  eventsActiveShort: 'active',
  eventsClearedShort: 'cleared',
  eventsRawNote: 'Unfiltered raw samples before PT1 & decimation',
  evTypeOverVoltage: 'Over-voltage',
  evTypeUnderVoltage: 'Under-voltage',
  evTypeVoltageUnbalance: 'Voltage unbalance',
  evTypeOverFrequency: 'Over-frequency',
  evTypeUnderFrequency: 'Under-frequency',
  evTypeOverTemp: 'Over-temperature',
  evTypeInverterFault: 'Inverter fault',
  evTypeBatteryAlarm: 'Battery alarm',
  evTypeDeviceOffline: 'Device offline',
  evTypeDemoCapture: 'Demo capture',
  evTypeSunSpecInverter: 'Inverter SunSpec event',
  evTypeSunSpecMppt: 'MPPT SunSpec event',
  evTypeSunSpecMeter: 'Meter SunSpec event',
  eventsDemoBtn: 'Demo Waveform',
  eventsDemoRecording: 'Recording (~5 s)...',

  pqTitle: 'Power Quality & Grid Diagnostics (EN 50160)',
  pqSub: '10-minute RMS averages, 10-second frequency, load-step impedance & phase asymmetry',
  pqCompliant: 'EN 50160 OK',
  pqNonCompliant: 'Out of band',
  pqNoData: 'No data',
  pqSamples: 'samples',
  pqBuckets10m: '10-min windows',
  pqTableTitle: 'EN 50160 Compliance',
  pqMetric: 'Metric',
  pqLimit: 'Limit',
  pqMinMax: 'Min / Max',
  pqInBand: 'In band',
  pqStatus: 'Status',
  pqUnbalance: 'Unbalance',
  pqTightBand: '±0.1 Hz',
  pqImpTitle: 'Grid Impedance Estimation (Load Steps)',
  pqImpSub: 'Median from steady-state current steps ≥ 4 A (3-phase → R_L, 1-phase → R_L+N)',
  pqImpRL: 'R_L (Line, 3P)',
  pqImpRLN: 'R_L+N (Loop, 1P)',
  pqImpRN: 'R_N (Derived)',
  pqImpSteps: 'steps',
  pqImpRecentSteps: 'Most recent detected load steps',
  pqImpNoSteps: 'No clean load steps ≥ 4 A detected in the selected window yet.',
  pqImpStepTime: 'Time',
  pqImpStepType: 'Type / Phase',
  pqAsymTitle: 'Per-Phase Load Asymmetry (L1 / L2 / L3)',
  pqAsymSub: 'Share of total power across the selected window',
  pqAsymMaxSpread: 'Max spread',
  pqAsymAvgPeak: 'Avg / Peak',
  pqRmsChartTitle: '10-Minute RMS Voltage & Unbalance',
  pqRmsChartSub: 'EN 50160 trend (unbalance limit: 2.0 %)',
  pqLoading: 'Computing grid diagnostics...',
  pqInSpec: 'In spec',
  pqOutOfSpec: 'Out of spec',
  pqElevated: 'Elevated',
  pqHigh: 'High',
  pqNearLimit: 'Near limit',
  pqVdeLimit: 'VDE limit: 4.6 kW / 20 A',
  pqIecRef: 'IEC ref.',
  loginTitle: 'KostalMonitor',
  loginSubtitle: 'Enter the password to continue.',
  passwordLabel: 'Password',
  passwordPlaceholder: 'Enter password',
  loginButton: 'Sign in',
  loggingIn: 'Signing in...',
  invalidPassword: 'Invalid password.',
  tooManyAttempts: 'Too many failed attempts — please wait a moment.',
  logout: 'Sign out',
};

const STORAGE_KEY = 'kostal_monitor_lang';

function detectInitialLang(): Lang {
  try {
    const saved = window.localStorage.getItem(STORAGE_KEY);
    if (saved === 'de' || saved === 'en') return saved;
  } catch {
    // ignore storage errors
  }
  const nav = typeof navigator !== 'undefined' ? navigator.language.toLowerCase() : 'de';
  return nav.startsWith('de') ? 'de' : 'en';
}

interface I18nContextValue {
  lang: Lang;
  setLang: (lang: Lang) => void;
  t: Translations;
  locale: string;
}

const I18nContext = createContext<I18nContextValue | null>(null);

export function I18nProvider({ children }: { children: ReactNode }) {
  const [lang, setLangState] = useState<Lang>(detectInitialLang);

  const setLang = (next: Lang) => {
    setLangState(next);
    try {
      window.localStorage.setItem(STORAGE_KEY, next);
    } catch {
      // ignore storage errors
    }
  };

  const t = lang === 'de' ? DE : EN;
  const locale = lang === 'de' ? 'de-DE' : 'en-GB';

  useEffect(() => {
    document.documentElement.lang = lang;
    document.title = t.docTitle;
  }, [lang, t.docTitle]);

  return (
    <I18nContext.Provider value={{ lang, setLang, t, locale }}>
      {children}
    </I18nContext.Provider>
  );
}

export function useI18n(): I18nContextValue {
  const ctx = useContext(I18nContext);
  if (!ctx) throw new Error('useI18n must be used within I18nProvider');
  return ctx;
}
