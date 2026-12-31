--  Monitor.Metrics - Implementation of Prometheus 0.0.4 exporter
--  Copyright (c) 2026 Florian Fischer
--  SPDX-License-Identifier: MIT

with Ada.Long_Float_Text_IO;
with Ada.Strings;
with Ada.Strings.Fixed;
with Interfaces; use Interfaces;

package body Monitor.Metrics is

   function Escape_Label (S : String) return String is
      Out_S : Unbounded_String;
   begin
      for C of S loop
         if C = '\' then
            Append (Out_S, "\\");
         elsif C = '"' then
            Append (Out_S, "\""");
         elsif C = ASCII.LF then
            Append (Out_S, "\n");
         elsif C /= ASCII.CR then
            Append (Out_S, C);
         end if;
      end loop;
      return To_String (Out_S);
   end Escape_Label;

   function Fmt_Double (V : Long_Float; Decimals : Natural := 3) return String is
      Buf : String (1 .. 64);
   begin
      if not V'Valid or else abs (V) > 1.0E18 then
         return "0";
      end if;
      Ada.Long_Float_Text_IO.Put (Buf, V, Aft => Decimals, Exp => 0);
      return Ada.Strings.Fixed.Trim (Buf, Ada.Strings.Both);
   exception
      when Constraint_Error =>
         return "0";
   end Fmt_Double;

   function Fmt_Float (V : Float; Decimals : Natural := 3) return String is
   begin
      if not V'Valid or else abs (V) > 1.0E18 then
         return "0";
      end if;
      return Fmt_Double (Long_Float (V), Decimals);
   end Fmt_Float;

   function Fmt_U64 (V : Unsigned_64) return String is
     (Ada.Strings.Fixed.Trim (V'Image, Ada.Strings.Both));

   function Fmt_Int (V : Integer) return String is
     (Ada.Strings.Fixed.Trim (V'Image, Ada.Strings.Both));

   procedure Add_Header
     (Buf         : in out Unbounded_String;
      Name        : String;
      Help        : String;
      Metric_Type : String)
   is
   begin
      Append (Buf, "# HELP " & Name & " " & Help & ASCII.LF);
      Append (Buf, "# TYPE " & Name & " " & Metric_Type & ASCII.LF);
   end Add_Header;

   procedure Add_Sample
     (Buf    : in out Unbounded_String;
      Name   : String;
      Labels : String;
      Val    : String)
   is
   begin
      if Labels'Length = 0 then
         Append (Buf, Name & " " & Val & ASCII.LF);
      else
         Append (Buf, Name & "{" & Labels & "} " & Val & ASCII.LF);
      end if;
   end Add_Sample;

   procedure Add_Float_Metric
     (Buf      : in out Unbounded_String;
      Name     : String;
      Help     : String;
      Val      : Float;
      Decimals : Natural := 3)
   is
   begin
      if Val'Valid and then abs (Val) <= 1.0E18 then
         Add_Header (Buf, Name, Help, "gauge");
         Add_Sample (Buf, Name, "", Fmt_Float (Val, Decimals));
      end if;
   end Add_Float_Metric;

   function Device_Info_Labels (Meta : Device_Metadata; Fallback_Role : String) return String is
      Role : constant String :=
        (if Length (Meta.Role) > 0 then To_String (Meta.Role) else Fallback_Role);
   begin
      return
        "role=""" & Escape_Label (Role) &
        """,manufacturer=""" & Escape_Label (To_String (Meta.Manufacturer)) &
        """,model=""" & Escape_Label (To_String (Meta.Model)) &
        """,serial=""" & Escape_Label (To_String (Meta.Serial)) &
        """,firmware=""" & Escape_Label (To_String (Meta.Firmware)) & """";
   end Device_Info_Labels;

   function Valid_Float (V : Float) return Boolean is
     (V'Valid and then abs (V) <= 1.0E18);

   -----------------------
   -- Render_Prometheus --
   -----------------------

   function Render_Prometheus
     (Snap : Live_Snapshot;
      DB   : DB_Stats) return Unbounded_String
   is
      Buf : Unbounded_String;
      Inv : Inverter_Sample renames Snap.Inverter;
      K   : KSEM_Sample renames Snap.KSEM;

      Uptime_S : constant Long_Float :=
        (if Snap.Start_Time_Ms > 0 and then Snap.Now_Ms > Snap.Start_Time_Ms
         then Long_Float (Snap.Now_Ms - Snap.Start_Time_Ms) / 1000.0
         else 0.0);
   begin
      --  1. Daemon & Device Info
      if Snap.Inv_Meta.Discovered or else Snap.KSEM_Meta.Discovered then
         Add_Header
           (Buf, "kostal_info",
            "Static device metadata discovered via SunSpec Model 1.", "gauge");
         if Snap.Inv_Meta.Discovered then
            Add_Sample (Buf, "kostal_info", Device_Info_Labels (Snap.Inv_Meta, "inverter"), "1");
         end if;
         if Snap.KSEM_Meta.Discovered then
            Add_Sample (Buf, "kostal_info", Device_Info_Labels (Snap.KSEM_Meta, "ksem"), "1");
         end if;
      end if;

      Add_Header (Buf, "kostal_uptime_seconds", "Daemon uptime in seconds.", "gauge");
      Add_Sample (Buf, "kostal_uptime_seconds", "", Fmt_Double (Uptime_S, 3));

      Add_Header
        (Buf, "kostal_simulate_mode",
         "1 if running with the built-in SunSpec simulator, 0 otherwise.", "gauge");
      Add_Sample (Buf, "kostal_simulate_mode", "", (if Snap.Simulate then "1" else "0"));

      Add_Header
        (Buf, "kostal_events_active",
         "Number of currently active raw power-quality or system events.", "gauge");
      Add_Sample (Buf, "kostal_events_active", "", Fmt_Int (Snap.Active_Events));

      Add_Header
        (Buf, "kostal_sunspec_event_flags",
         "Active SunSpec hardware event bitfield mask (0 = nominal).", "gauge");
      Add_Sample (Buf, "kostal_sunspec_event_flags", "source=""inverter""",
                  Fmt_U64 (Unsigned_64 (Inv.Inv_Events_1 or Inv.Inv_Vendor_Evt_1)));
      Add_Sample (Buf, "kostal_sunspec_event_flags", "source=""mppt""",
                  Fmt_U64 (Unsigned_64 (Inv.MPPT_Events)));
      Add_Sample (Buf, "kostal_sunspec_event_flags", "source=""battery""",
                  Fmt_U64 (Unsigned_64 (Inv.Bat_Events_1)));
      Add_Sample (Buf, "kostal_sunspec_event_flags", "source=""ksem""",
                  Fmt_U64 (Unsigned_64 (K.Meter_Events)));

      --  2. Poller Health & Latency
      Add_Header (Buf, "kostal_poller_enabled", "1 if device poller is enabled.", "gauge");
      Add_Sample (Buf, "kostal_poller_enabled", "device=""inverter""",
                  (if Snap.Inv_Stats.Enabled then "1" else "0"));
      Add_Sample (Buf, "kostal_poller_enabled", "device=""ksem""",
                  (if Snap.KSEM_Stats.Enabled then "1" else "0"));

      Add_Header (Buf, "kostal_poller_up", "1 if device Modbus connection is active.", "gauge");
      Add_Sample (Buf, "kostal_poller_up", "device=""inverter""",
                  (if Snap.Inv_Stats.Connected then "1" else "0"));
      Add_Sample (Buf, "kostal_poller_up", "device=""ksem""",
                  (if Snap.KSEM_Stats.Connected then "1" else "0"));

      Add_Header
        (Buf, "kostal_poller_polls_total", "Total successful Modbus poll cycles.", "counter");
      Add_Sample (Buf, "kostal_poller_polls_total", "device=""inverter""",
                  Fmt_U64 (Snap.Inv_Stats.Total_Polls));
      Add_Sample (Buf, "kostal_poller_polls_total", "device=""ksem""",
                  Fmt_U64 (Snap.KSEM_Stats.Total_Polls));

      Add_Header (Buf, "kostal_poller_errors_total", "Total Modbus poll errors.", "counter");
      Add_Sample (Buf, "kostal_poller_errors_total", "device=""inverter""",
                  Fmt_U64 (Snap.Inv_Stats.Error_Count));
      Add_Sample (Buf, "kostal_poller_errors_total", "device=""ksem""",
                  Fmt_U64 (Snap.KSEM_Stats.Error_Count));

      Add_Header
        (Buf, "kostal_poller_dropped_samples_total",
         "Samples dropped due to full database writer queue.", "counter");
      Add_Sample (Buf, "kostal_poller_dropped_samples_total", "device=""inverter""",
                  Fmt_U64 (Snap.Dropped_Inv));
      Add_Sample (Buf, "kostal_poller_dropped_samples_total", "device=""ksem""",
                  Fmt_U64 (Snap.Dropped_KSEM));

      Add_Header
        (Buf, "kostal_poller_rtt_seconds",
         "Last Modbus poll round-trip duration in seconds.", "gauge");
      Add_Sample (Buf, "kostal_poller_rtt_seconds", "device=""inverter""",
                  Fmt_Double (Long_Float (Snap.Inv_Stats.Last_RTT_Ms) / 1000.0, 6));
      Add_Sample (Buf, "kostal_poller_rtt_seconds", "device=""ksem""",
                  Fmt_Double (Long_Float (Snap.KSEM_Stats.Last_RTT_Ms) / 1000.0, 6));

      Add_Header
        (Buf, "kostal_poller_rate_hertz",
         "Measured effective Modbus polling rate in hertz.", "gauge");
      Add_Sample (Buf, "kostal_poller_rate_hertz", "device=""inverter""",
                  Fmt_Float (Snap.Inv_Stats.Effective_Hz, 3));
      Add_Sample (Buf, "kostal_poller_rate_hertz", "device=""ksem""",
                  Fmt_Float (Snap.KSEM_Stats.Effective_Hz, 3));

      --  3. Derived Energy Balance
      Add_Float_Metric (Buf, "kostal_pv_power_watts", "Derived gross PV DC power in watts.",
                        Snap.Derived.PV_Power_W, 1);
      Add_Float_Metric (Buf, "kostal_home_consumption_watts",
                        "Derived home load power in watts.",
                        Snap.Derived.Home_Consumption_W, 1);
      Add_Float_Metric (Buf, "kostal_grid_power_watts",
                        "Net grid power in watts (+import, -export).",
                        Snap.Derived.Grid_Power_W, 1);
      if Inv.Valid and then Inv.Has_Storage then
         Add_Float_Metric (Buf, "kostal_battery_power_watts",
                           "Battery power in watts (+charging, -discharging).",
                           Snap.Derived.Battery_Power_W, 1);
      end if;
      if Snap.Derived.Balance_Valid then
         Add_Float_Metric (Buf, "kostal_autarky_percent",
                           "Instantaneous autarky share in percent.",
                           Snap.Derived.Autarky_Pct, 1);
         Add_Float_Metric (Buf, "kostal_self_consumption_percent",
                           "Instantaneous PV self-consumption share in percent.",
                           Snap.Derived.Self_Consumption_Pct, 1);
      end if;
      if Inv.Valid then
         Add_Float_Metric (Buf, "kostal_inverter_efficiency_percent",
                           "Instantaneous hybrid inverter conversion efficiency in percent.",
                           Snap.Derived.Efficiency_Pct, 2);
      end if;

      --  4. Inverter Metrics
      if Inv.Valid then
         Add_Float_Metric (Buf, "kostal_inverter_ac_power_watts",
                           "Inverter AC active power in watts.", Inv.AC_Power_W, 1);
         Add_Float_Metric (Buf, "kostal_inverter_ac_apparent_power_va",
                           "Inverter AC apparent power in volt-amperes.", Inv.AC_VA, 1);
         Add_Float_Metric (Buf, "kostal_inverter_ac_reactive_power_var",
                           "Inverter AC reactive power in var (generator convention).",
                           Inv.AC_VAR, 1);
         Add_Float_Metric (Buf, "kostal_inverter_ac_power_factor",
                           "Inverter AC power factor.", Inv.AC_PF, 3);

         Add_Header (Buf, "kostal_inverter_ac_current_amperes",
                     "Inverter AC current in amperes.", "gauge");
         Add_Sample (Buf, "kostal_inverter_ac_current_amperes", "phase=""total""",
                     Fmt_Float (Inv.AC_Current_A, 3));
         Add_Sample (Buf, "kostal_inverter_ac_current_amperes", "phase=""L1""",
                     Fmt_Float (Inv.AC_Current_L1_A, 3));
         Add_Sample (Buf, "kostal_inverter_ac_current_amperes", "phase=""L2""",
                     Fmt_Float (Inv.AC_Current_L2_A, 3));
         Add_Sample (Buf, "kostal_inverter_ac_current_amperes", "phase=""L3""",
                     Fmt_Float (Inv.AC_Current_L3_A, 3));

         if Inv.Has_Grid_Metrics then
            Add_Header (Buf, "kostal_inverter_ac_voltage_volts",
                        "Inverter AC phase-to-neutral voltage in volts.", "gauge");
            Add_Sample (Buf, "kostal_inverter_ac_voltage_volts", "phase=""L1""",
                        Fmt_Float (Inv.AC_Voltage_L1_V, 2));
            Add_Sample (Buf, "kostal_inverter_ac_voltage_volts", "phase=""L2""",
                        Fmt_Float (Inv.AC_Voltage_L2_V, 2));
            Add_Sample (Buf, "kostal_inverter_ac_voltage_volts", "phase=""L3""",
                        Fmt_Float (Inv.AC_Voltage_L3_V, 2));
            Add_Float_Metric (Buf, "kostal_inverter_ac_frequency_hertz",
                              "Inverter AC grid frequency in hertz.", Inv.AC_Frequency_Hz, 3);
         end if;

         if Valid_Float (Inv.AC_Energy_Wh) and then Inv.AC_Energy_Wh > 0.0 then
            Add_Header (Buf, "kostal_inverter_ac_energy_watthours_total",
                        "Cumulative inverter AC energy yield in watt-hours.", "counter");
            Add_Sample (Buf, "kostal_inverter_ac_energy_watthours_total", "",
                        Fmt_Float (Inv.AC_Energy_Wh, 0));
         end if;

         Add_Float_Metric (Buf, "kostal_inverter_dc_power_watts",
                           "Inverter gross DC PV power in watts (sum of MPPT strings).",
                           Inv.DC_Power_W, 1);

         Add_Header (Buf, "kostal_inverter_temperature_celsius",
                     "Inverter internal temperatures in degrees Celsius.", "gauge");
         Add_Sample (Buf, "kostal_inverter_temperature_celsius", "sensor=""cabinet""",
                     Fmt_Float (Inv.Cabinet_Temp_C, 1));
         Add_Sample (Buf, "kostal_inverter_temperature_celsius", "sensor=""heatsink""",
                     Fmt_Float (Inv.Heatsink_Temp_C, 1));

         Add_Header (Buf, "kostal_inverter_operating_state",
                     "SunSpec Model 103 inverter operating state code.", "gauge");
         Add_Sample (Buf, "kostal_inverter_operating_state", "", Fmt_Int (Inv.Op_State));

         declare
            Has_MPPT : Boolean := False;
         begin
            for I in 1 .. Natural'Min (Inv.MPPT_Count, Max_MPPT_Strings) loop
               if Inv.MPPT_Strings (I).Valid then
                  Has_MPPT := True;
                  exit;
               end if;
            end loop;

            if Has_MPPT then
               Add_Header (Buf, "kostal_mppt_power_watts",
                           "MPPT string DC power in watts.", "gauge");
               for I in 1 .. Natural'Min (Inv.MPPT_Count, Max_MPPT_Strings) loop
                  if Inv.MPPT_Strings (I).Valid then
                     Add_Sample
                       (Buf, "kostal_mppt_power_watts",
                        "string=""" & Fmt_Int (Inv.MPPT_Strings (I).String_ID) & """",
                        Fmt_Float (Inv.MPPT_Strings (I).Power_W, 1));
                  end if;
               end loop;

               Add_Header (Buf, "kostal_mppt_voltage_volts",
                           "MPPT string DC voltage in volts.", "gauge");
               for I in 1 .. Natural'Min (Inv.MPPT_Count, Max_MPPT_Strings) loop
                  if Inv.MPPT_Strings (I).Valid then
                     Add_Sample
                       (Buf, "kostal_mppt_voltage_volts",
                        "string=""" & Fmt_Int (Inv.MPPT_Strings (I).String_ID) & """",
                        Fmt_Float (Inv.MPPT_Strings (I).Voltage_V, 2));
                  end if;
               end loop;

               Add_Header (Buf, "kostal_mppt_current_amperes",
                           "MPPT string DC current in amperes.", "gauge");
               for I in 1 .. Natural'Min (Inv.MPPT_Count, Max_MPPT_Strings) loop
                  if Inv.MPPT_Strings (I).Valid then
                     Add_Sample
                       (Buf, "kostal_mppt_current_amperes",
                        "string=""" & Fmt_Int (Inv.MPPT_Strings (I).String_ID) & """",
                        Fmt_Float (Inv.MPPT_Strings (I).Current_A, 3));
                  end if;
               end loop;
            end if;
         end;

         if Inv.Has_Storage then
            Add_Float_Metric (Buf, "kostal_battery_soc_percent",
                              "Battery state of charge in percent.", Inv.Bat_SOC_Pct, 1);
            if Valid_Float (Inv.Bat_SOH_Pct) and then Inv.Bat_SOH_Pct > 0.0 then
               Add_Float_Metric (Buf, "kostal_battery_soh_percent",
                                 "Battery state of health in percent.", Inv.Bat_SOH_Pct, 1);
            end if;
            if Valid_Float (Inv.Bat_Voltage_V) and then Inv.Bat_Voltage_V > 0.0 then
               Add_Float_Metric (Buf, "kostal_battery_voltage_volts",
                                 "Battery pack voltage in volts.", Inv.Bat_Voltage_V, 2);
            end if;
            Add_Float_Metric (Buf, "kostal_battery_current_amperes",
                              "Battery current in amperes (+charging, -discharging).",
                              Inv.Bat_Current_A, 3);
            if Inv.Bat_Cycles > 0 then
               Add_Header (Buf, "kostal_battery_cycles_total",
                           "Total battery charge cycles.", "counter");
               Add_Sample (Buf, "kostal_battery_cycles_total", "", Fmt_Int (Inv.Bat_Cycles));
            end if;
            if (Valid_Float (Inv.Bat_Cell_V_Min) and then Inv.Bat_Cell_V_Min > 0.0)
              or else (Valid_Float (Inv.Bat_Cell_V_Avg) and then Inv.Bat_Cell_V_Avg > 0.0)
              or else (Valid_Float (Inv.Bat_Cell_V_Max) and then Inv.Bat_Cell_V_Max > 0.0)
            then
               Add_Header (Buf, "kostal_battery_cell_voltage_volts",
                           "Battery cell voltage statistics in volts.", "gauge");
               if Valid_Float (Inv.Bat_Cell_V_Min) and then Inv.Bat_Cell_V_Min > 0.0 then
                  Add_Sample (Buf, "kostal_battery_cell_voltage_volts", "stat=""min""",
                              Fmt_Float (Inv.Bat_Cell_V_Min, 3));
               end if;
               if Valid_Float (Inv.Bat_Cell_V_Avg) and then Inv.Bat_Cell_V_Avg > 0.0 then
                  Add_Sample (Buf, "kostal_battery_cell_voltage_volts", "stat=""avg""",
                              Fmt_Float (Inv.Bat_Cell_V_Avg, 3));
               end if;
               if Valid_Float (Inv.Bat_Cell_V_Max) and then Inv.Bat_Cell_V_Max > 0.0 then
                  Add_Sample (Buf, "kostal_battery_cell_voltage_volts", "stat=""max""",
                              Fmt_Float (Inv.Bat_Cell_V_Max, 3));
               end if;
            end if;
            Add_Header (Buf, "kostal_battery_status",
                        "Battery charge status code (SunSpec Model 802).", "gauge");
            Add_Sample (Buf, "kostal_battery_status", "", Fmt_Int (Inv.Bat_Status));
            Add_Header (Buf, "kostal_battery_alarm",
                        "1 if battery alarm flag is active, 0 otherwise.", "gauge");
            Add_Sample (Buf, "kostal_battery_alarm", "", (if Inv.Bat_Alarm then "1" else "0"));
         end if;
      end if;

      --  5. KSEM / Grid Metrics
      if K.Valid then
         Add_Float_Metric (Buf, "kostal_grid_frequency_hertz",
                           "Grid frequency measured by KSEM in hertz.", K.Frequency_Hz, 3);

         Add_Header (Buf, "kostal_grid_voltage_volts",
                     "Grid phase-to-neutral voltage in volts.", "gauge");
         Add_Sample (Buf, "kostal_grid_voltage_volts", "phase=""L1""",
                     Fmt_Float (K.L1.Voltage_V, 2));
         Add_Sample (Buf, "kostal_grid_voltage_volts", "phase=""L2""",
                     Fmt_Float (K.L2.Voltage_V, 2));
         Add_Sample (Buf, "kostal_grid_voltage_volts", "phase=""L3""",
                     Fmt_Float (K.L3.Voltage_V, 2));

         Add_Header (Buf, "kostal_grid_current_amperes",
                     "Grid RMS current in amperes.", "gauge");
         Add_Sample (Buf, "kostal_grid_current_amperes", "phase=""total""",
                     Fmt_Float (K.Total_Current_A, 3));
         Add_Sample (Buf, "kostal_grid_current_amperes", "phase=""L1""",
                     Fmt_Float (K.L1.Current_A, 3));
         Add_Sample (Buf, "kostal_grid_current_amperes", "phase=""L2""",
                     Fmt_Float (K.L2.Current_A, 3));
         Add_Sample (Buf, "kostal_grid_current_amperes", "phase=""L3""",
                     Fmt_Float (K.L3.Current_A, 3));

         Add_Header (Buf, "kostal_grid_phase_power_watts",
                     "Grid per-phase active power in watts (+import, -export).", "gauge");
         Add_Sample (Buf, "kostal_grid_phase_power_watts", "phase=""L1""",
                     Fmt_Float (K.L1.Power_W, 1));
         Add_Sample (Buf, "kostal_grid_phase_power_watts", "phase=""L2""",
                     Fmt_Float (K.L2.Power_W, 1));
         Add_Sample (Buf, "kostal_grid_phase_power_watts", "phase=""L3""",
                     Fmt_Float (K.L3.Power_W, 1));

         Add_Header (Buf, "kostal_grid_apparent_power_va",
                     "Grid apparent power in volt-amperes.", "gauge");
         Add_Sample (Buf, "kostal_grid_apparent_power_va", "phase=""total""",
                     Fmt_Float (K.Total_VA, 1));
         Add_Sample (Buf, "kostal_grid_apparent_power_va", "phase=""L1""",
                     Fmt_Float (K.L1.VA, 1));
         Add_Sample (Buf, "kostal_grid_apparent_power_va", "phase=""L2""",
                     Fmt_Float (K.L2.VA, 1));
         Add_Sample (Buf, "kostal_grid_apparent_power_va", "phase=""L3""",
                     Fmt_Float (K.L3.VA, 1));

         Add_Header (Buf, "kostal_grid_reactive_power_var",
                     "Grid reactive power in var (load convention).", "gauge");
         Add_Sample (Buf, "kostal_grid_reactive_power_var", "phase=""total""",
                     Fmt_Float (K.Total_VAR, 1));
         Add_Sample (Buf, "kostal_grid_reactive_power_var", "phase=""L1""",
                     Fmt_Float (K.L1.VAR, 1));
         Add_Sample (Buf, "kostal_grid_reactive_power_var", "phase=""L2""",
                     Fmt_Float (K.L2.VAR, 1));
         Add_Sample (Buf, "kostal_grid_reactive_power_var", "phase=""L3""",
                     Fmt_Float (K.L3.VAR, 1));

         Add_Header (Buf, "kostal_grid_power_factor",
                     "Grid displacement power factor.", "gauge");
         Add_Sample (Buf, "kostal_grid_power_factor", "phase=""total""",
                     Fmt_Float (K.Total_PF, 3));
         Add_Sample (Buf, "kostal_grid_power_factor", "phase=""L1""",
                     Fmt_Float (K.L1.PF, 3));
         Add_Sample (Buf, "kostal_grid_power_factor", "phase=""L2""",
                     Fmt_Float (K.L2.PF, 3));
         Add_Sample (Buf, "kostal_grid_power_factor", "phase=""L3""",
                     Fmt_Float (K.L3.PF, 3));

         if Valid_Float (K.Total_Imp_Wh) and then K.Total_Imp_Wh > 0.0 then
            Add_Header (Buf, "kostal_grid_import_watthours_total",
                        "Cumulative grid imported energy in watt-hours.", "counter");
            Add_Sample (Buf, "kostal_grid_import_watthours_total", "",
                        Fmt_Float (K.Total_Imp_Wh, 0));
         end if;

         if Valid_Float (K.Total_Exp_Wh) and then K.Total_Exp_Wh > 0.0 then
            Add_Header (Buf, "kostal_grid_export_watthours_total",
                        "Cumulative grid exported energy in watt-hours.", "counter");
            Add_Sample (Buf, "kostal_grid_export_watthours_total", "",
                        Fmt_Float (K.Total_Exp_Wh, 0));
         end if;
      end if;

      --  6. SQLite Database Stats
      Add_Header (Buf, "kostal_db_rows", "Current row counts per SQLite table.", "gauge");
      Add_Sample (Buf, "kostal_db_rows", "table=""inverter""", Fmt_U64 (DB.Inverter_Rows));
      Add_Sample (Buf, "kostal_db_rows", "table=""ksem""", Fmt_U64 (DB.KSEM_Rows));
      Add_Sample (Buf, "kostal_db_rows", "table=""mppt""", Fmt_U64 (DB.MPPT_Rows));
      Add_Sample (Buf, "kostal_db_rows", "table=""events""", Fmt_U64 (DB.Event_Rows));
      Add_Sample (Buf, "kostal_db_rows", "table=""hourly""", Fmt_U64 (DB.Hourly_Rows));
      Add_Sample (Buf, "kostal_db_rows", "table=""daily""", Fmt_U64 (DB.Daily_Rows));

      Add_Header (Buf, "kostal_db_size_bytes", "SQLite database file sizes in bytes.", "gauge");
      Add_Sample (Buf, "kostal_db_size_bytes", "file=""main""", Fmt_U64 (DB.File_Bytes));
      Add_Sample (Buf, "kostal_db_size_bytes", "file=""wal""", Fmt_U64 (DB.WAL_Bytes));

      return Buf;
   end Render_Prometheus;

end Monitor.Metrics;
