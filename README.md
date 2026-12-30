# KostalMonitor

Hochauflösende Echtzeit-Überwachung für **Kostal-Wechselrichter** (PLENTICORE plus, PIKO IQ/CI) und **Kostal Smart Energy Meter (KSEM G1/G2)** via SunSpec Modbus TCP, geschrieben in **Ada 2022**.

## Architektur

- **Modbus/SunSpec Polling**: [`AdaModbus`](https://github.com/flottokarotto/AdaModbus) — persistente TCP-Verbindungen mit blockweise optimierten FC03-Abfragen (`delay until`-Takt ohne Drift) bis hinunter zu **100 ms** Intervall.
- **Datenbank**: [`ada-sqlite-thin`](https://github.com/flottokarotto/ada-sqlite-thin) — SQLite im **WAL-Modus** (`synchronous=NORMAL`), vorbereitete Statements, gebündelte Batch-Transaktionen über einen eigenen Writer-Task, sperrfreie Read-Only-Abfragen und konfigurierbarer **Ringpuffer-Überlauf** (`--max-samples`, Standard `2300000` Zeilen pro Tabelle ≈ `1 GB`, `0` = unbegrenzt).
- **JSON**: [`ada-json`](https://github.com/flottokarotto/ada-json) — vollständige DOM-Erzeugung, RFC-8259-Serialisierung und Validierung mit nativer `Int_64`-Unterstützung.
- **Webserver / REST API**: **Ada Web Server (AWS)** — liefert sowohl die JSON/CSV-REST-API als auch das gebaute React-Frontend.
- **Frontend**: **React 19 + TypeScript + Vite + Recharts** — dunkles Echtzeit-Dashboard mit animiertem Energieflussdiagramm, 3-Phasen-Zeigerdiagrammen (Phasor), MPPT-String-Ansicht, 3-Phasen-KSEM-Analyse, Batterie-Status, Tages-Energiebilanz und CSV-Export.

## Voraussetzungen

- **Alire (`alr`)** >= 2.0 (wählt automatisch `gnat_native ^14.0` für kompatible Builds mit `aws 25.2.0`)
- **`make`**, **`libssl-dev`**
- **Node.js 20+** und **`npm`** (zum Bauen des React-Dashboards)

## Build

```bash
# 1. React-Dashboard bauen -> web/dist
cd frontend
npm install
npm run build
cd ..

# 2. Ada-Backend bauen -> bin/kostal_monitor
alr build
```

## Nutzung

### Echtbetrieb (Wechselrichter + KSEM)

```bash
./bin/kostal_monitor \
  --inverter-host 192.168.1.50 --inverter-port 1502 --inverter-unit 71 --inverter-interval-ms 500 \
  --ksem-host 192.168.1.100 --ksem-port 502 --ksem-unit 1 --ksem-interval-ms 250 \
  --db kostal_monitor.db \
  --http-port 8080
```

Oder über eine Konfigurationsdatei:

```bash
cp kostal_monitor.conf.example kostal_monitor.conf
./bin/kostal_monitor --config kostal_monitor.conf
```

### Demo / Simulationsmodus (ohne echte Hardware)

```bash
./bin/kostal_monitor --simulate --http-port 8080 --inverter-interval-ms 250 --ksem-interval-ms 200
```

Startet zwei echte SunSpec-Modbus-TCP-Server auf `127.0.0.1:11502` (PLENTICORE plus 10 mit Models `1, 103, 124, 160, 802`) und `127.0.0.1:10502` (KSEM G2 mit Models `1, 203`).

Danach im Browser öffnen: `http://localhost:8080`

## REST-API

| Endpunkt | Beschreibung |
|---|---|
| `GET /api/live` | Aktuellste Messwerte (Wechselrichter, MPPT, Batterie, KSEM, abgeleitete Bilanz, Poller-Stats) |
| `GET /api/history?from=<ms>&to=<ms>&buckets=<n>` | Zeitreihen (bei kurzen Fenstern roh in ms-Auflösung, sonst automatisch aggregiert inkl. Min/Max) |
| `GET /api/mppt/history?from=<ms>&to=<ms>&buckets=<n>` | Zeitreihen pro MPPT-String (V, A, W) |
| `GET /api/ksem/phases?from=<ms>&to=<ms>&buckets=<n>` | 3-Phasen-Verlauf (L1/L2/L3 W, V, A, Frequenz, VA, VAR, cos φ) |
| `GET /api/energy/summary?days=<n>` | Tagesweise Energiebilanz (Ertrag, Bezug, Einspeisung in kWh) |
| `GET /api/status` | Geräte-Metadaten, Poller-Statistiken, SQLite-Zeilenzahlen & Dateigröße |
| `GET /api/export.csv?table=inverter\|ksem\|mppt&from=<ms>&to=<ms>` | CSV-Export für das gewählte Zeitfenster |

## Datenbank-Schema (SQLite)

Die Datenbank wird im **WAL-Modus** betrieben und mit `PRAGMA user_version = 1` versioniert:

```sql
PRAGMA journal_mode = WAL;
PRAGMA synchronous = NORMAL;
PRAGMA temp_store = MEMORY;
PRAGMA cache_size = -16000;
PRAGMA foreign_keys = ON;
PRAGMA user_version = 1;
```

### Tabellen

```sql
-- Erkannte SunSpec-Geräte (Metadaten aus Model 1 + Modellliste)
CREATE TABLE IF NOT EXISTS devices (
  role TEXT PRIMARY KEY,          -- 'inverter' | 'ksem'
  host TEXT,
  port INTEGER,
  unit_id INTEGER,
  manufacturer TEXT,
  model TEXT,
  serial TEXT,
  firmware TEXT,
  models_csv TEXT,                -- z. B. '1,103,113,120,123,160,802'
  updated_ms INTEGER
);

-- Wechselrichter-Samples (SunSpec Models 101-103, optional 124/802)
CREATE TABLE IF NOT EXISTS inverter_samples (
  ts_ms INTEGER PRIMARY KEY,      -- UTC Unix-Epoch in Millisekunden
  ac_power_w REAL,
  ac_voltage_l1 REAL,
  ac_voltage_l2 REAL,
  ac_voltage_l3 REAL,
  ac_current_a REAL,
  ac_freq_hz REAL,
  ac_va REAL,
  ac_var REAL,
  ac_pf REAL,
  ac_energy_wh REAL,
  dc_power_w REAL,
  dc_voltage_v REAL,
  dc_current_a REAL,
  cabinet_temp_c REAL,
  heatsink_temp_c REAL,
  op_state INTEGER,
  bat_soc_pct REAL,               -- NULL wenn kein Speicher erkannt
  bat_power_w REAL,               -- + Laden, - Entladen
  bat_voltage_v REAL,
  bat_current_a REAL,
  bat_soh_pct REAL,
  bat_cycles INTEGER,
  bat_cell_v_min REAL,
  bat_cell_v_max REAL,
  bat_status INTEGER,
  bat_alarm INTEGER,
  rtt_ms REAL
);

-- MPPT-String-Samples (SunSpec Model 160)
CREATE TABLE IF NOT EXISTS mppt_samples (
  ts_ms INTEGER NOT NULL,         -- UTC Unix-Epoch in Millisekunden
  string_id INTEGER NOT NULL,     -- 1..N
  voltage_v REAL,
  current_a REAL,
  power_w REAL,
  state INTEGER,
  PRIMARY KEY (ts_ms, string_id)
) WITHOUT ROWID;

-- KSEM / Smart-Meter-Samples (SunSpec Models 201-204)
CREATE TABLE IF NOT EXISTS ksem_samples (
  ts_ms INTEGER PRIMARY KEY,      -- UTC Unix-Epoch in Millisekunden
  total_power_w REAL,             -- + Netzbezug, - Einspeisung
  voltage_ln_v REAL,
  voltage_ll_v REAL,
  total_current_a REAL,
  freq_hz REAL,
  total_va REAL,
  total_var REAL,
  total_pf REAL,
  total_exp_wh REAL,
  total_imp_wh REAL,
  l1_power_w REAL,
  l2_power_w REAL,
  l3_power_w REAL,
  l1_voltage_v REAL,
  l2_voltage_v REAL,
  l3_voltage_v REAL,
  l1_current_a REAL,
  l2_current_a REAL,
  l3_current_a REAL,
  l1_pf REAL,
  l2_pf REAL,
  l3_pf REAL,
  rtt_ms REAL
);
```

### Hinweise

- **Zeitstempel:** `ts_ms` ist in allen Sample-Tabellen der UTC Unix-Zeitstempel in **Millisekunden**.
- **Vorzeichenkonvention:** `ksem_samples.total_power_w` ist positiv bei **Netzbezug** und negativ bei **Einspeisung**; `inverter_samples.bat_power_w` ist positiv beim **Laden** und negativ beim **Entladen**.
- **Speicherbedarf & Überlauf:** In der Praxis benötigt ein Wechselrichter-Sample ca. `143 B`, ein MPPT-Eintrag ca. `34 B` (`WITHOUT ROWID`) und ein KSEM-Sample ca. `179 B`. Über `--max-samples` (Standard: `2300000` Zeilen pro Tabelle ≈ `1 GB`) arbeitet die Datenbank als Ringpuffer und entfernt automatisch die ältesten Einträge aus `inverter_samples` (inkl. passender `mppt_samples`) sowie unabhängig aus `ksem_samples`.

## Tests

```bash
alr exec -- gprbuild -j0 -p -P tests/kostal_monitor_tests.gpr
./tests/bin/test_kostal_monitor
```

## Systemd-Betrieb

Siehe [deploy/kostal-monitor.service](deploy/kostal-monitor.service) und [kostal_monitor.conf.example](kostal_monitor.conf.example).

## Hinweise zu GNAT 14

`aws=25.2.0` zieht transitiv `libgpr=25.0.0` (über `gnatcoll~25.0.0`), das mit GNAT 15/16 wegen Änderungen an `time_t` nicht kompiliert. Daher deklariert `alire.toml` projektlokal `gnat = "^14.0"`, ohne den globalen Standard-Compiler zu verändern.

## Lizenz

MIT License — siehe [LICENSE](LICENSE).
