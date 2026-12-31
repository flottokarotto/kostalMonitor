# Integrations (Prometheus, VictoriaMetrics, Grafana, Home Assistant, evcc)

**KostalMonitor** exposes both a native **Prometheus** endpoint (`GET /metrics`, exposition format `0.0.4`) and a live JSON snapshot (`GET /api/live`), so external observability stacks and home-automation tools can consume telemetry without opening additional Modbus TCP sessions against your inverter or smart meter.

---

## 1. Prometheus

Add a scrape job to `prometheus.yml`:

```yaml
scrape_configs:
  - job_name: kostal_monitor
    scrape_interval: 10s
    metrics_path: /metrics
    static_configs:
      - targets: ["<kostal-monitor-host>:8080"]
```

Database row counts and file sizes on `/metrics` are cached for `10 s`, so even tight scrape intervals add virtually zero SQLite overhead.

### Useful PromQL Queries

```promql
# Live power balance (W)
kostal_pv_power_watts
kostal_home_consumption_watts
kostal_grid_power_watts          # +import / -export
kostal_battery_power_watts       # +charging / -discharging

# Daily energy deltas (kWh)
increase(kostal_inverter_ac_energy_watthours_total[24h]) / 1000
increase(kostal_grid_import_watthours_total[24h]) / 1000
increase(kostal_grid_export_watthours_total[24h]) / 1000

# Poller health & latency (ms)
kostal_poller_up
kostal_poller_rtt_seconds * 1000
rate(kostal_poller_errors_total[5m])
```

### Example Alerting Rules

```yaml
groups:
  - name: kostal_monitor
    rules:
      - alert: KostalDeviceOffline
        expr: kostal_poller_enabled == 1 and kostal_poller_up == 0
        for: 1m
        labels:
          severity: critical
        annotations:
          summary: "KostalMonitor {{ $labels.device }} offline"

      - alert: KostalActiveEvents
        expr: kostal_events_active > 0
        for: 15s
        labels:
          severity: warning
        annotations:
          summary: "{{ $value }} active power-quality/system event(s)"

      - alert: KostalHighTemperature
        expr: kostal_inverter_temperature_celsius{sensor="heatsink"} > 75
        for: 2m
        labels:
          severity: warning
        annotations:
          summary: "Inverter heatsink temperature high ({{ $value }} °C)"
```

---

## 2. VictoriaMetrics

With `vmagent` or single-node VictoriaMetrics (`-promscrape.config=/etc/vmscrape.yml`), the scrape config is identical to Prometheus:

```yaml
scrape_configs:
  - job_name: kostal_monitor
    scrape_interval: 5s
    metrics_path: /metrics
    static_configs:
      - targets: ["<kostal-monitor-host>:8080"]
```

---

## 3. Grafana

1. Add a **Prometheus** datasource pointing at your Prometheus or VictoriaMetrics server URL.
2. Create panels using the `kostal_*` metrics above:
   - **Power flow timeseries**: `kostal_pv_power_watts`, `kostal_home_consumption_watts`, `kostal_grid_power_watts`, `kostal_battery_power_watts`
   - **Grid quality**: `kostal_grid_voltage_volts`, `kostal_grid_frequency_hertz`, `kostal_grid_power_factor{phase="total"}`
   - **MPPT strings**: `kostal_mppt_power_watts`, `kostal_mppt_voltage_volts`
   - **Battery**: `kostal_battery_soc_percent`, `kostal_battery_cell_voltage_volts`
   - **Health**: `kostal_poller_up`, `kostal_poller_rtt_seconds * 1000`, `kostal_db_size_bytes / 1024 / 1024`

---

## 4. Home Assistant (`rest:` Integration)

Add this to `configuration.yaml` (replace `<host>:8080`). Because all sensors share a single `rest:` resource, Home Assistant makes only one lightweight HTTP request per interval.

```yaml
rest:
  - resource: http://<kostal-monitor-host>:8080/api/live
    scan_interval: 5
    sensor:
      - name: "Kostal PV Power"
        unique_id: kostal_monitor_pv_power
        value_template: "{{ value_json.derived.pv_power_w | round(0) }}"
        unit_of_measurement: "W"
        device_class: power
        state_class: measurement

      - name: "Kostal Home Consumption"
        unique_id: kostal_monitor_home_power
        value_template: "{{ value_json.derived.home_consumption_w | round(0) }}"
        unit_of_measurement: "W"
        device_class: power
        state_class: measurement

      - name: "Kostal Grid Power"
        unique_id: kostal_monitor_grid_power
        value_template: "{{ value_json.derived.grid_power_w | round(0) }}"
        unit_of_measurement: "W"
        device_class: power
        state_class: measurement

      - name: "Kostal Battery Power"
        unique_id: kostal_monitor_battery_power
        value_template: "{{ value_json.derived.battery_power_w | round(0) }}"
        unit_of_measurement: "W"
        device_class: power
        state_class: measurement

      - name: "Kostal Battery SOC"
        unique_id: kostal_monitor_battery_soc
        value_template: "{{ value_json.inverter.battery.soc_pct | round(1) }}"
        unit_of_measurement: "%"
        device_class: battery
        state_class: measurement

      - name: "Kostal Grid Frequency"
        unique_id: kostal_monitor_grid_freq
        value_template: "{{ value_json.ksem.freq_hz | round(3) }}"
        unit_of_measurement: "Hz"
        device_class: frequency
        state_class: measurement

      # Energy Dashboard cumulative counters
      - name: "Kostal PV Yield Total"
        unique_id: kostal_monitor_pv_yield_total
        value_template: "{{ (value_json.inverter.ac_energy_wh | float / 1000) | round(3) }}"
        unit_of_measurement: "kWh"
        device_class: energy
        state_class: total_increasing

      - name: "Kostal Grid Import Total"
        unique_id: kostal_monitor_grid_import_total
        value_template: "{{ (value_json.ksem.total_imp_wh | float / 1000) | round(3) }}"
        unit_of_measurement: "kWh"
        device_class: energy
        state_class: total_increasing

      - name: "Kostal Grid Export Total"
        unique_id: kostal_monitor_grid_export_total
        value_template: "{{ (value_json.ksem.total_exp_wh | float / 1000) | round(3) }}"
        unit_of_measurement: "kWh"
        device_class: energy
        state_class: total_increasing
```

---

## 5. `evcc` Custom HTTP Meters

You can feed `evcc` directly from `GET /api/live` so your inverter/KSEM only receives Modbus traffic from KostalMonitor:

```yaml
meters:
  - name: grid_kostal_monitor
    type: custom
    power:
      source: http
      uri: http://<kostal-monitor-host>:8080/api/live
      jq: .ksem.total_power_w
    energy:
      source: http
      uri: http://<kostal-monitor-host>:8080/api/live
      jq: .ksem.total_imp_wh / 1000
    currents:
      - source: http
        uri: http://<kostal-monitor-host>:8080/api/live
        jq: .ksem.l1.current_a
      - source: http
        uri: http://<kostal-monitor-host>:8080/api/live
        jq: .ksem.l2.current_a
      - source: http
        uri: http://<kostal-monitor-host>:8080/api/live
        jq: .ksem.l3.current_a

  - name: pv_kostal_monitor
    type: custom
    power:
      source: http
      uri: http://<kostal-monitor-host>:8080/api/live
      jq: .derived.pv_power_w

  - name: battery_kostal_monitor
    type: custom
    power:
      source: http
      uri: http://<kostal-monitor-host>:8080/api/live
      # evcc expects +discharging / -charging (opposite of KostalMonitor)
      jq: -.derived.battery_power_w
    soc:
      source: http
      uri: http://<kostal-monitor-host>:8080/api/live
      jq: .inverter.battery.soc_pct

site:
  meters:
    grid: grid_kostal_monitor
    pv:
      - pv_kostal_monitor
    battery:
      - battery_kostal_monitor
```
