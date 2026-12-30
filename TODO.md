# Roadmap & Ideas

Planned and potential enhancements for **KostalMonitor**.

## 1. Long-Term Rollups (Hourly / Daily Aggregation)

- [ ] Add permanent `hourly_summary` and `daily_summary` tables (a few KB/year) unaffected by the 1 GB high-resolution ring buffer
- [ ] Preserve monthly and yearly PV yield, grid import/export, autarky, peak load, and min/max voltage & frequency across ring-buffer rotation
- [ ] Extend the energy balance chart in the dashboard with month and year views

## 2. Event Notifications (Push / Webhook)

- [ ] Add optional `notify_url` (and optional bearer token / custom headers) in `kostal_monitor.conf`
- [ ] Dispatch notifications via `AWS.Client.Post` (compatible with `ntfy`, Gotify, Home Assistant, or Telegram webhooks) with no extra dependency
- [ ] Trigger on critical/configurable events from the raw pre-PT1 event recorder (over-/under-voltage, frequency deviations, inverter fault, battery alarm, device offline)
- [ ] Add cooldown / rate-limiting and optional recovery notifications

## 3. Prometheus `/metrics` Endpoint & Integrations

- [ ] Expose `GET /metrics` in Prometheus text exposition format (live powers, voltages, currents, frequency, PF, energy counters, battery SOC/SOH, poll latency, error counters, active events)
- [ ] Verify drop-in scraping with Prometheus, VictoriaMetrics, and Grafana
- [ ] Optional Home Assistant / `evcc` integration helpers (e.g. MQTT bridge or REST docs)

## 4. Power Quality & Grid Diagnostics (EN 50160)

- [ ] Compute EN 50160 10-minute RMS averages and 95th percentiles for L1–L3 voltages, grid frequency, and voltage unbalance
- [ ] Add automatic grid impedance estimation ($R_L$, $R_{L+N}$) from detected load steps
- [ ] Visualize per-phase load asymmetry (L1 / L2 / L3 shares over time)

## 5. Raspberry Pi Operations & Maintenance

- [ ] Add consistent online SQLite backup via `VACUUM INTO` (download action in the System tab + optional daily `systemd` timer)
- [ ] Expose `GET /api/health` returning HTTP `200` / `503` based on poller connectivity and DB writer health
- [ ] Support `systemd` watchdog (`WatchdogSec`) for automatic recovery on hangs
- [ ] Add a fast `deploy/install-rpi.sh --update` mode (skip system/toolchain setup checks)

## 6. Energy Tariff & Cost Calculation

- [ ] Add optional grid import price and feed-in tariff (`ct/kWh`) to `kostal_monitor.conf`
- [ ] Display daily, monthly, and yearly electricity costs, self-consumption savings, and export revenue

## 7. Housekeeping & Upstream

- [ ] Switch `alire.toml` to `aws = "^27.0.0"` and drop the `gnat = "^14.0"` pin once [alire-project/alire-index#2162](https://github.com/alire-project/alire-index/pull/2162) is merged
- [ ] Refresh `docs/screenshots/phasor.jpg` with an active daytime PV generation capture showing inverter current vectors
