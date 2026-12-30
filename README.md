# KostalMonitor

Hochauflösende Echtzeit-Überwachung für **Kostal-Wechselrichter** (PLENTICORE plus, PIKO IQ/CI) und **Kostal Smart Energy Meter (KSEM G1/G2)** via SunSpec Modbus TCP, geschrieben in **Ada 2022**.

## Architektur

- **Modbus/SunSpec Polling**: [`AdaModbus`](https://github.com/flottokarotto/AdaModbus) — persistente TCP-Verbindungen mit blockweise optimierten FC03-Abfragen (`delay until`-Takt ohne Drift) bis hinunter zu **100 ms** Intervall.
- **Datenbank**: [`ada-sqlite-thin`](https://github.com/flottokarotto/ada-sqlite-thin) — SQLite im **WAL-Modus** (`synchronous=NORMAL`), vorbereitete Statements, gebündelte Batch-Transaktionen über einen eigenen Writer-Task, sperrfreie Read-Only-Abfragen und konfigurierbarer **Ringpuffer-Überlauf** (`--max-samples`, Standard `2300000` Zeilen pro Tabelle ≈ `1 GB`, `0` = unbegrenzt).
- **JSON**: [`ada-json`](https://github.com/flottokarotto/ada-json) — vollständige DOM-Erzeugung, RFC-8259-Serialisierung und Validierung mit nativer `Int_64`-Unterstützung.
- **Webserver / REST API**: **Ada Web Server (AWS)** — liefert sowohl die JSON/CSV-REST-API als auch das gebaute React-Frontend.
- **Frontend**: **React 19 + TypeScript + Vite + Recharts** — dunkles Echtzeit-Dashboard mit animiertem Energieflussdiagramm, MPPT-String-Ansicht, 3-Phasen-KSEM-Analyse, Batterie-Status, Tages-Energiebilanz und CSV-Export.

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
