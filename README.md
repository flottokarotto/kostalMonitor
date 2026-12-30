# KostalMonitor

High-resolution real-time monitoring for **Kostal solar inverters** (PLENTICORE plus, PIKO IQ/CI) and **Kostal Smart Energy Meters (KSEM G1/G2)** via SunSpec Modbus TCP, written in **Ada 2022**.

## Architecture

- **Modbus/SunSpec Polling**: [`AdaModbus`](https://github.com/flottokarotto/AdaModbus) — persistent TCP connections with coalesced FC03 block reads and drift-free `delay until` pacing down to **100 ms** intervals.
- **Database**: [`ada-sqlite-thin`](https://github.com/flottokarotto/ada-sqlite-thin) — SQLite in **WAL mode** (`synchronous=NORMAL`), prepared statements, batched write transactions on a dedicated writer task, lock-free read-only queries, and configurable **ring-buffer overflow eviction** (`--max-samples`, default `2300000` rows per table ≈ `1 GB`, `0` = unlimited).
- **JSON**: [`ada-json`](https://github.com/flottokarotto/ada-json) — DOM construction, RFC 8259 serialization, and validation with native `Int_64` support.
- **Web Server / REST API**: **Ada Web Server (AWS)** — serves both the JSON/CSV REST API and the built React frontend.
- **Frontend**: **React 19 + TypeScript + Vite + Recharts** — dark real-time dashboard with DE/EN language toggle, animated energy flow diagram, 3-phase phasor diagrams, per-string MPPT view, 3-phase KSEM analysis, battery status, daily energy balance, and CSV export.

## Prerequisites

- **Alire (`alr`)** >= 2.0 (automatically selects `gnat_native ^14.0` for compatibility with `aws 25.2.0`)
- **`make`**, **`libssl-dev`**
- **Node.js 20+** and **`npm`** (to build the React dashboard)

## Build

```bash
# 1. Build React dashboard -> web/dist
cd frontend
npm install
npm run build
cd ..

# 2. Build Ada backend -> bin/kostal_monitor
alr build
```

## Usage

### Production (Inverter + KSEM)

```bash
./bin/kostal_monitor \
  --inverter-host 192.168.1.50 --inverter-port 1502 --inverter-unit 71 --inverter-interval-ms 1000 \
  --ksem-host 192.168.1.100 --ksem-port 502 --ksem-unit 1 --ksem-interval-ms 200 \
  --db kostal_monitor.db \
  --http-port 8080
```

Or using a configuration file:

```bash
cp kostal_monitor.conf.example kostal_monitor.conf
./bin/kostal_monitor --config kostal_monitor.conf
```

### Demo / Simulation Mode (No Hardware Required)

```bash
./bin/kostal_monitor --simulate --http-port 8080 --inverter-interval-ms 250 --ksem-interval-ms 200
```

Starts two real SunSpec Modbus TCP servers on `127.0.0.1:11502` (PLENTICORE plus 10 with models `1, 103, 124, 160, 802`) and `127.0.0.1:10502` (KSEM G2 with models `1, 203`).

Open `http://localhost:8080` in your browser.

## REST API

| Endpoint | Description |
|---|---|
| `GET /api/live` | Latest telemetry snapshot (inverter, MPPT, battery, KSEM incl. per-phase `va`/`var`, derived balance, poller stats) |
| `GET /api/history?from=<ms>&to=<ms>&buckets=<n>` | Time series (raw millisecond resolution for short windows, automatic SQL bucketing with min/max for longer windows) |
| `GET /api/mppt/history?from=<ms>&to=<ms>&buckets=<n>` | Per-string MPPT time series (V, A, W) |
| `GET /api/ksem/phases?from=<ms>&to=<ms>&buckets=<n>` | 3-phase history (L1/L2/L3 W, V, A, frequency, VA, VAR, PF) |
| `GET /api/energy/summary?days=<n>` | Daily energy balance (yield, grid import, grid export in kWh) |
| `GET /api/status` | Device metadata, poller statistics, config summary (incl. `max_samples`), and SQLite row counts / file size |
| `GET /api/export.csv?table=inverter\|ksem\|mppt&from=<ms>&to=<ms>` | CSV export for the selected time window |

## Database Schema (SQLite)

The database runs in **WAL mode** with schema version `PRAGMA user_version = 1`:

```sql
PRAGMA journal_mode = WAL;
PRAGMA synchronous = NORMAL;
PRAGMA temp_store = MEMORY;
PRAGMA cache_size = -16000;
PRAGMA foreign_keys = ON;
PRAGMA user_version = 1;
```

### Tables

```sql
-- Discovered SunSpec devices (metadata from Model 1 + model list)
CREATE TABLE IF NOT EXISTS devices (
  role TEXT PRIMARY KEY,          -- 'inverter' | 'ksem'
  host TEXT,
  port INTEGER,
  unit_id INTEGER,
  manufacturer TEXT,
  model TEXT,
  serial TEXT,
  firmware TEXT,
  models_csv TEXT,                -- e.g. '1,103,113,120,123,160,802'
  updated_ms INTEGER
);

-- Inverter samples (SunSpec Models 101-103, optional 124/802)
CREATE TABLE IF NOT EXISTS inverter_samples (
  ts_ms INTEGER PRIMARY KEY,      -- UTC Unix epoch in milliseconds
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
  bat_soc_pct REAL,               -- NULL if no battery detected
  bat_power_w REAL,               -- + charging, - discharging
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

-- MPPT string samples (SunSpec Model 160)
CREATE TABLE IF NOT EXISTS mppt_samples (
  ts_ms INTEGER NOT NULL,         -- UTC Unix epoch in milliseconds
  string_id INTEGER NOT NULL,     -- 1..N
  voltage_v REAL,
  current_a REAL,
  power_w REAL,
  state INTEGER,
  PRIMARY KEY (ts_ms, string_id)
) WITHOUT ROWID;

-- KSEM / smart meter samples (SunSpec Models 201-204)
CREATE TABLE IF NOT EXISTS ksem_samples (
  ts_ms INTEGER PRIMARY KEY,      -- UTC Unix epoch in milliseconds
  total_power_w REAL,             -- + grid import, - grid export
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

### Notes

- **Timestamps**: `ts_ms` is the UTC Unix epoch timestamp in **milliseconds** across all sample tables.
- **Sign conventions**: `ksem_samples.total_power_w` is positive for **grid import** and negative for **grid export**; `inverter_samples.bat_power_w` is positive when **charging** and negative when **discharging**.
- **Storage size & ring-buffer overflow**: Measured on real hardware, one inverter sample uses ~`143 B`, one MPPT row ~`34 B` (`WITHOUT ROWID`), and one KSEM sample ~`179 B`. With `--max-samples` (default: `2300000` rows per table ≈ `1 GB`), the database operates as a ring buffer and automatically evicts the oldest entries from `inverter_samples` (including matching `mppt_samples`) and independently from `ksem_samples`. At `200 ms` KSEM / `1000 ms` inverter intervals, `1 GB` holds ~**5.3 days** of KSEM data and ~**26.6 days** of inverter data.

## Tests

```bash
alr exec -- gprbuild -j0 -p -P tests/kostal_monitor_tests.gpr
./tests/bin/test_kostal_monitor
```

## Systemd Service

See [deploy/kostal-monitor.service](deploy/kostal-monitor.service) and [kostal_monitor.conf.example](kostal_monitor.conf.example).

## Note on GNAT 14

`aws=25.2.0` transitively depends on `libgpr=25.0.0` (via `gnatcoll~25.0.0`), which does not compile under GNAT 15/16 due to `time_t` runtime changes. Therefore `alire.toml` declares a project-local `gnat = "^14.0"` constraint without altering your global default compiler.

## License

MIT License — see [LICENSE](LICENSE).
