# Roadmap & Ideas

Planned and potential enhancements for **KostalMonitor**.

## 1. Long-Term Rollups (Hourly / Daily Aggregation)

- [x] Add permanent `hourly_summary` and `daily_summary` tables (a few KB/year) unaffected by the 1 GB high-resolution ring buffer
- [x] Preserve monthly and yearly PV yield, grid import/export, autarky, peak load, and min/max voltage & frequency across ring-buffer rotation
- [x] Extend the energy balance chart in the dashboard with month and year views

## 2. Event Notifications (Push / Webhook)

- [ ] Add optional `notify_url` (and optional bearer token / custom headers) in `kostal_monitor.conf`
- [ ] Dispatch notifications via `AWS.Client.Post` (compatible with `ntfy`, Gotify, Home Assistant, or Telegram webhooks) with no extra dependency
- [ ] Trigger on critical/configurable events from the raw pre-PT1 event recorder (over-/under-voltage, frequency deviations, inverter fault, battery alarm, device offline)
- [ ] Add cooldown / rate-limiting and optional recovery notifications

## 3. Prometheus `/metrics` Endpoint & Integrations

- [x] Expose `GET /metrics` in Prometheus text exposition format (live powers, voltages, currents, frequency, PF, energy counters, battery SOC/SOH, poll latency, error counters, active events)
- [x] Verify drop-in scraping with Prometheus, VictoriaMetrics, and Grafana
- [x] Optional Home Assistant / `evcc` integration helpers (e.g. MQTT bridge or REST docs)

## 4. Power Quality & Grid Diagnostics (EN 50160)

- [x] Compute EN 50160 10-minute RMS averages and 95th percentiles for L1–L3 voltages, grid frequency, and voltage unbalance
- [x] Add automatic grid impedance estimation ($R_L$, $R_{L+N}$) from detected load steps
- [x] Visualize per-phase load asymmetry (L1 / L2 / L3 shares over time)

## 5. Raspberry Pi Operations & Maintenance

- [x] Add consistent online SQLite backup via `VACUUM INTO` (configured via `kostal_monitor.conf` / CLI with retention rotation, WAL-safe, non-blocking)
- [x] Expose `GET /api/health` returning HTTP `200` / `503` based on poller connectivity and DB writer health
- [x] Support `systemd` watchdog (`WatchdogSec`) for automatic recovery on hangs
- [x] Add a fast `deploy/install-rpi.sh --update` mode (skip system/toolchain setup checks)

## 6. Energy Tariff & Cost Calculation

- [ ] Add optional grid import price and feed-in tariff (`ct/kWh`) to `kostal_monitor.conf`
- [ ] Display daily, monthly, and yearly electricity costs, self-consumption savings, and export revenue

## 7. Housekeeping & Upstream

- [ ] Switch `alire.toml` to `aws = "^27.0.0"` and drop the `gnat = "^14.0"` pin once [alire-project/alire-index#2162](https://github.com/alire-project/alire-index/pull/2162) is merged
- [ ] Refresh `docs/screenshots/phasor.jpg` with an active daytime PV generation capture showing inverter current vectors

## 8. Multi-Vendor Support (Other Inverters & Smart Meters)

- [ ] **SunSpec compatibility** (Fronius, SolarEdge, KACO, Delta, FIMER/ABB, newer SMA):
  - [ ] Make SunSpec base address configurable (currently fixed at `40000`; some devices use `50000` or `0`)
  - [ ] Support co-located smart meters (SunSpec models `201–204` exposed on the same inverter IP/port or secondary unit ID, e.g. Fronius/SolarEdge)
  - [ ] Add SunSpec float model decoders (`111–113`, `211–214`) alongside `int+SF` (`101–103`, `201–204`)
  - [ ] Handle single-phase inverters (`101`) cleanly in the UI/phasor view and support configurable sign conventions & vendor quirks
- [ ] **Pluggable Modbus driver layer** (Huawei SUN2000, SMA Modbus maps, Sungrow, GoodWe, Victron, Janitza, SDM630, Shelly Pro 3EM):
  - [ ] Extract a generic `Inverter_Driver` / `Meter_Driver` interface (`Connect`, `Discover`, `Poll_Once`, `Disconnect`) and share the pacing, reconnect, PT1 filter, and event recorder loop
  - [ ] Add per-vendor register-map drivers with configurable block sizes and poll rate limits
- [ ] **Non-Modbus & multi-device topologies** (optional larger refactor):
  - [ ] Add HTTP/JSON (`AWS.Client`) or MQTT drivers (e.g. Shelly RPC, Enphase, OpenDTU/Hoymiles, Tasmota/SML)
  - [ ] Generalize `ksem` naming in CLI flags, config, and UI to `meter` / `grid_meter` (keeping backwards-compatible aliases)
  - [ ] Support multiple inverters / meters per site (`device_id` in SQLite schema, aggregated derived balance, device selector in UI)
