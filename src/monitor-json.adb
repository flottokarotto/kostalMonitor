--  Monitor.JSON - Implementation using Ada_JSON
--  Copyright (c) 2026 Florian Fischer
--  SPDX-License-Identifier: MIT

package body Monitor.JSON is

   use Ada_JSON;
   use type Interfaces.Integer_64;
   use type Interfaces.Unsigned_64;

   function Round_To (Val : Long_Float; Decimals : Natural) return Long_Float is
      Scale : Long_Float := 1.0;
   begin
      for I in 1 .. Decimals loop
         Scale := Scale * 10.0;
      end loop;
      return Long_Float'Rounding (Val * Scale) / Scale;
   end Round_To;

   ---------------------
   -- Set_Safe_Double --
   ---------------------

   procedure Set_Safe_Double
     (Obj      : JSON_Value;
      Name     : String;
      Val      : Interfaces.IEEE_Float_64;
      Decimals : Natural := 2)
   is
      LF : constant Long_Float := Long_Float (Val);
   begin
      if not Val'Valid or else abs (LF) > 1.0E18 then
         Set_Field (Obj, Name, JSON_Null);
      else
         Set_Field (Obj, Name, Round_To (LF, Decimals));
      end if;
   exception
      when Constraint_Error =>
         Set_Field (Obj, Name, JSON_Null);
   end Set_Safe_Double;

   --------------------
   -- Set_Safe_Float --
   --------------------

   procedure Set_Safe_Float
     (Obj      : JSON_Value;
      Name     : String;
      Val      : Float;
      Decimals : Natural := 2)
   is
   begin
      if not Val'Valid or else abs (Val) > 1.0E18 then
         Set_Field (Obj, Name, JSON_Null);
      else
         Set_Field (Obj, Name, Round_To (Long_Float (Val), Decimals));
      end if;
   exception
      when Constraint_Error =>
         Set_Field (Obj, Name, JSON_Null);
   end Set_Safe_Float;

   -------------
   -- Set_U64 --
   -------------

   procedure Set_U64
     (Obj  : JSON_Value;
      Name : String;
      Val  : Interfaces.Unsigned_64)
   is
      Max_I64 : constant Interfaces.Unsigned_64 :=
        Interfaces.Unsigned_64 (Int_64'Last);
   begin
      if Val > Max_I64 then
         Set_Field (Obj, Name, Int_64'Last);
      else
         Set_Field (Obj, Name, Int_64 (Val));
      end if;
   end Set_U64;

   ----------------
   -- Error_JSON --
   ----------------

   function Error_JSON (Message : String) return Unbounded_String is
      Root : constant JSON_Value := Create_Object;
   begin
      Set_Field (Root, "error", Message);
      return Write (Root, Compact => True);
   end Error_JSON;

   ------------------------
   -- Device_Meta_Object --
   ------------------------

   function Device_Meta_Object (Meta : Device_Metadata) return JSON_Value is
      Obj : constant JSON_Value := Create_Object;
   begin
      Set_Field (Obj, "role", Meta.Role);
      Set_Field (Obj, "host", Meta.Host);
      Set_Field (Obj, "port", Integer (Meta.Port));
      Set_Field (Obj, "unit_id", Integer (Meta.Unit_Id));
      Set_Field (Obj, "manufacturer", Meta.Manufacturer);
      Set_Field (Obj, "model", Meta.Model);
      Set_Field (Obj, "serial", Meta.Serial);
      Set_Field (Obj, "firmware", Meta.Firmware);
      Set_Field (Obj, "models", Meta.Models_CSV);
      Set_Field (Obj, "discovered", Meta.Discovered);
      Set_Field (Obj, "updated_ms", Int_64 (Meta.Updated_Ms));
      return Obj;
   end Device_Meta_Object;

   -------------------------
   -- Poller_Stats_Object --
   -------------------------

   function Poller_Stats_Object (Stats : Poller_Stats) return JSON_Value is
      Obj : constant JSON_Value := Create_Object;
   begin
      Set_Field (Obj, "enabled", Stats.Enabled);
      Set_Field (Obj, "connected", Stats.Connected);
      Set_U64 (Obj, "total_polls", Stats.Total_Polls);
      Set_U64 (Obj, "error_count", Stats.Error_Count);
      Set_Field (Obj, "last_poll_ms", Int_64 (Stats.Last_Poll_Ms));
      Set_Safe_Float (Obj, "last_rtt_ms", Stats.Last_RTT_Ms, 1);
      Set_Safe_Float (Obj, "effective_hz", Stats.Effective_Hz, 2);
      Set_Field (Obj, "last_error", Stats.Last_Error);
      return Obj;
   end Poller_Stats_Object;

   ---------------------
   -- DB_Stats_Object --
   ---------------------

   function DB_Stats_Object (Stats : DB_Stats) return JSON_Value is
      Obj : constant JSON_Value := Create_Object;
   begin
      Set_U64 (Obj, "inverter_rows", Stats.Inverter_Rows);
      Set_U64 (Obj, "ksem_rows", Stats.KSEM_Rows);
      Set_U64 (Obj, "mppt_rows", Stats.MPPT_Rows);
      Set_U64 (Obj, "event_rows", Stats.Event_Rows);
      Set_U64 (Obj, "hourly_rows", Stats.Hourly_Rows);
      Set_U64 (Obj, "daily_rows", Stats.Daily_Rows);
      Set_Field (Obj, "earliest_ms", Int_64 (Stats.Earliest_Ms));
      Set_Field (Obj, "latest_ms", Int_64 (Stats.Latest_Ms));
      Set_U64 (Obj, "file_bytes", Stats.File_Bytes);
      Set_U64 (Obj, "wal_bytes", Stats.WAL_Bytes);
      return Obj;
   end DB_Stats_Object;

   function Phase_Object (P : Phase_Reading) return JSON_Value is
      Obj : constant JSON_Value := Create_Object;
   begin
      Set_Safe_Float (Obj, "power_w", P.Power_W, 1);
      Set_Safe_Float (Obj, "voltage_v", P.Voltage_V, 1);
      Set_Safe_Float (Obj, "current_a", P.Current_A, 2);
      Set_Safe_Float (Obj, "va", P.VA, 1);
      Set_Safe_Float (Obj, "var", P.VAR, 1);
      Set_Safe_Float (Obj, "pf", P.PF, 3);
      return Obj;
   end Phase_Object;

   ------------------------
   -- Live_Snapshot_JSON --
   ------------------------

   function Live_Snapshot_Object (Snap : Live_Snapshot) return JSON_Value is
      Root     : constant JSON_Value := Create_Object;
      Derived  : constant JSON_Value := Create_Object;
      Inv_Obj  : constant JSON_Value := Create_Object;
      Bat_Obj  : constant JSON_Value := Create_Object;
      MPPT_Arr : JSON_Array := Empty_Array;
      Ksem_Obj : constant JSON_Value := Create_Object;
      Meta_Obj : constant JSON_Value := Create_Object;
      St_Obj   : constant JSON_Value := Create_Object;

      Inv : Inverter_Sample renames Snap.Inverter;
      K   : KSEM_Sample renames Snap.KSEM;
      D   : Derived_Metrics renames Snap.Derived;
   begin
      Set_Field (Root, "now_ms", Int_64 (Snap.Now_Ms));
      Set_Field (Root, "start_time_ms", Int_64 (Snap.Start_Time_Ms));
      Set_Field (Root, "simulate", Snap.Simulate);
      Set_Field (Root, "active_events", Integer (Snap.Active_Events));

      --  Derived energy balance
      Set_Safe_Float (Derived, "pv_power_w", D.PV_Power_W, 1);
      Set_Safe_Float (Derived, "battery_power_w", D.Battery_Power_W, 1);
      Set_Safe_Float (Derived, "grid_power_w", D.Grid_Power_W, 1);
      Set_Safe_Float (Derived, "home_consumption_w", D.Home_Consumption_W, 1);
      Set_Field (Derived, "balance_valid", D.Balance_Valid);
      if D.Balance_Valid then
         Set_Safe_Float (Derived, "autarky_pct", D.Autarky_Pct, 1);
         Set_Safe_Float (Derived, "self_consumption_pct", D.Self_Consumption_Pct, 1);
      else
         Set_Field (Derived, "autarky_pct", JSON_Null);
         Set_Field (Derived, "self_consumption_pct", JSON_Null);
      end if;
      Set_Safe_Float (Derived, "efficiency_pct", D.Efficiency_Pct, 1);
      Set_Field (Root, "derived", Derived);

      --  Inverter
      Set_Field (Inv_Obj, "valid", Inv.Valid);
      Set_Field (Inv_Obj, "ts_ms", Int_64 (Inv.Ts_Ms));
      Set_Safe_Float (Inv_Obj, "ac_power_w", Inv.AC_Power_W, 1);
      if Inv.Has_Grid_Metrics then
         Set_Safe_Float (Inv_Obj, "ac_voltage_l1_v", Inv.AC_Voltage_L1_V, 1);
         Set_Safe_Float (Inv_Obj, "ac_voltage_l2_v", Inv.AC_Voltage_L2_V, 1);
         Set_Safe_Float (Inv_Obj, "ac_voltage_l3_v", Inv.AC_Voltage_L3_V, 1);
         Set_Safe_Float (Inv_Obj, "ac_freq_hz", Inv.AC_Frequency_Hz, 3);
      else
         Set_Field (Inv_Obj, "ac_voltage_l1_v", JSON_Null);
         Set_Field (Inv_Obj, "ac_voltage_l2_v", JSON_Null);
         Set_Field (Inv_Obj, "ac_voltage_l3_v", JSON_Null);
         Set_Field (Inv_Obj, "ac_freq_hz", JSON_Null);
      end if;
      Set_Safe_Float (Inv_Obj, "ac_current_a", Inv.AC_Current_A, 2);
      Set_Safe_Float (Inv_Obj, "ac_current_l1_a", Inv.AC_Current_L1_A, 2);
      Set_Safe_Float (Inv_Obj, "ac_current_l2_a", Inv.AC_Current_L2_A, 2);
      Set_Safe_Float (Inv_Obj, "ac_current_l3_a", Inv.AC_Current_L3_A, 2);
      Set_Safe_Float (Inv_Obj, "ac_va", Inv.AC_VA, 1);
      Set_Safe_Float (Inv_Obj, "ac_var", Inv.AC_VAR, 1);
      Set_Safe_Float (Inv_Obj, "ac_pf", Inv.AC_PF, 3);
      Set_Safe_Float (Inv_Obj, "ac_energy_wh", Inv.AC_Energy_Wh, 0);
      Set_Safe_Float (Inv_Obj, "dc_power_w", Inv.DC_Power_W, 1);
      Set_Safe_Float (Inv_Obj, "dc_voltage_v", Inv.DC_Voltage_V, 1);
      Set_Safe_Float (Inv_Obj, "dc_current_a", Inv.DC_Current_A, 2);
      Set_Safe_Float (Inv_Obj, "cabinet_temp_c", Inv.Cabinet_Temp_C, 1);
      Set_Safe_Float (Inv_Obj, "heatsink_temp_c", Inv.Heatsink_Temp_C, 1);
      Set_Field (Inv_Obj, "op_state", Integer (Inv.Op_State));
      Set_Safe_Float (Inv_Obj, "rtt_ms", Inv.RTT_Ms, 1);
      Set_Field (Inv_Obj, "has_storage", Inv.Has_Storage);

      Set_Safe_Float (Bat_Obj, "soc_pct", Inv.Bat_SOC_Pct, 1);
      Set_Safe_Float (Bat_Obj, "power_w", Inv.Bat_Power_W, 1);
      Set_Safe_Float (Bat_Obj, "voltage_v", Inv.Bat_Voltage_V, 1);
      Set_Safe_Float (Bat_Obj, "current_a", Inv.Bat_Current_A, 2);
      Set_Safe_Float (Bat_Obj, "soh_pct", Inv.Bat_SOH_Pct, 1);
      Set_Field (Bat_Obj, "cycles", Integer (Inv.Bat_Cycles));
      Set_Safe_Float (Bat_Obj, "cell_v_min", Inv.Bat_Cell_V_Min, 3);
      Set_Safe_Float (Bat_Obj, "cell_v_max", Inv.Bat_Cell_V_Max, 3);
      Set_Safe_Float (Bat_Obj, "cell_v_avg", Inv.Bat_Cell_V_Avg, 3);
      Set_Field (Bat_Obj, "status", Integer (Inv.Bat_Status));
      Set_Field (Bat_Obj, "alarm", Inv.Bat_Alarm);
      Set_Field (Inv_Obj, "battery", Bat_Obj);

      for I in 1 .. Natural'Min (Inv.MPPT_Count, Max_MPPT_Strings) loop
         if Inv.MPPT_Strings (I).Valid then
            declare
               S_Obj : constant JSON_Value := Create_Object;
            begin
               Set_Field (S_Obj, "id", Integer (Inv.MPPT_Strings (I).String_ID));
               Set_Safe_Float (S_Obj, "voltage_v", Inv.MPPT_Strings (I).Voltage_V, 1);
               Set_Safe_Float (S_Obj, "current_a", Inv.MPPT_Strings (I).Current_A, 2);
               Set_Safe_Float (S_Obj, "power_w", Inv.MPPT_Strings (I).Power_W, 1);
               Set_Field (S_Obj, "state", Integer (Inv.MPPT_Strings (I).State));
               Append (MPPT_Arr, S_Obj);
            end;
         end if;
      end loop;
      Set_Field (Inv_Obj, "mppt", MPPT_Arr);
      Set_Field (Root, "inverter", Inv_Obj);

      --  KSEM
      Set_Field (Ksem_Obj, "valid", K.Valid);
      Set_Field (Ksem_Obj, "ts_ms", Int_64 (K.Ts_Ms));
      Set_Safe_Float (Ksem_Obj, "total_power_w", K.Total_Power_W, 1);
      Set_Safe_Float (Ksem_Obj, "voltage_ln_v", K.Voltage_LN_V, 1);
      Set_Safe_Float (Ksem_Obj, "voltage_ll_v", K.Voltage_LL_V, 1);
      Set_Safe_Float (Ksem_Obj, "total_current_a", K.Total_Current_A, 2);
      Set_Safe_Float (Ksem_Obj, "freq_hz", K.Frequency_Hz, 3);
      Set_Safe_Float (Ksem_Obj, "total_va", K.Total_VA, 1);
      Set_Safe_Float (Ksem_Obj, "total_var", K.Total_VAR, 1);
      Set_Safe_Float (Ksem_Obj, "total_pf", K.Total_PF, 3);
      Set_Safe_Float (Ksem_Obj, "total_exp_wh", K.Total_Exp_Wh, 0);
      Set_Safe_Float (Ksem_Obj, "total_imp_wh", K.Total_Imp_Wh, 0);
      Set_Safe_Float (Ksem_Obj, "rtt_ms", K.RTT_Ms, 1);
      Set_Field (Ksem_Obj, "l1", Phase_Object (K.L1));
      Set_Field (Ksem_Obj, "l2", Phase_Object (K.L2));
      Set_Field (Ksem_Obj, "l3", Phase_Object (K.L3));
      Set_Field (Root, "ksem", Ksem_Obj);

      --  Metadata & Poller Stats
      Set_Field (Meta_Obj, "inverter", Device_Meta_Object (Snap.Inv_Meta));
      Set_Field (Meta_Obj, "ksem", Device_Meta_Object (Snap.KSEM_Meta));
      Set_Field (Root, "meta", Meta_Obj);

      Set_Field (St_Obj, "inverter", Poller_Stats_Object (Snap.Inv_Stats));
      Set_Field (St_Obj, "ksem", Poller_Stats_Object (Snap.KSEM_Stats));
      Set_U64 (St_Obj, "dropped_inverter", Snap.Dropped_Inv);
      Set_U64 (St_Obj, "dropped_ksem", Snap.Dropped_KSEM);
      Set_Field (Root, "stats", St_Obj);

      return Root;
   end Live_Snapshot_Object;

   ------------------------
   -- Live_Snapshot_JSON --
   ------------------------

   function Live_Snapshot_JSON (Snap : Live_Snapshot) return Unbounded_String is
   begin
      return Write (Live_Snapshot_Object (Snap), Compact => True);
   end Live_Snapshot_JSON;

   ------------------
   -- WS_Live_JSON --
   ------------------

   function WS_Live_JSON (Snap : Live_Snapshot) return Unbounded_String is
      Msg : constant JSON_Value := Create_Object;
   begin
      Set_Field (Msg, "type", "live");
      Set_Field (Msg, "data", Live_Snapshot_Object (Snap));
      return Write (Msg, Compact => True);
   end WS_Live_JSON;

   --------------------
   -- WS_Sample_JSON --
   --------------------

   function WS_Sample_JSON
     (Has_Inv  : Boolean;
      Inv      : Inverter_Sample;
      Has_KSEM : Boolean;
      KSEM     : KSEM_Sample;
      Derived  : Derived_Metrics) return Unbounded_String
   is
      Msg    : constant JSON_Value := Create_Object;
      Hist   : constant JSON_Value := Create_Object;
      Ts_Ms  : Int_64 := 0;
   begin
      if Has_KSEM and then KSEM.Valid then
         Ts_Ms := Int_64 (KSEM.Ts_Ms);
      elsif Has_Inv and then Inv.Valid then
         Ts_Ms := Int_64 (Inv.Ts_Ms);
      end if;

      Set_Field (Msg, "type", "sample");
      Set_Field (Msg, "ts_ms", Ts_Ms);

      --  HistoryPoint matching frontend/src/api.ts
      Set_Field (Hist, "ts_ms", Ts_Ms);
      if Has_Inv and then Inv.Valid then
         Set_Safe_Float (Hist, "pv_w", Inv.DC_Power_W, 1);
         Set_Safe_Float (Hist, "ac_w", Inv.AC_Power_W, 1);
         Set_Safe_Float (Hist, "pv_min_w", Inv.DC_Power_W, 1);
         Set_Safe_Float (Hist, "pv_max_w", Inv.DC_Power_W, 1);
         if Inv.Has_Storage then
            Set_Safe_Float (Hist, "bat_w", Inv.Bat_Power_W, 1);
            Set_Safe_Float (Hist, "bat_soc", Inv.Bat_SOC_Pct, 1);
         else
            Set_Field (Hist, "bat_w", JSON_Null);
            Set_Field (Hist, "bat_soc", JSON_Null);
         end if;
         Set_Safe_Float (Hist, "temp_c", Inv.Cabinet_Temp_C, 1);
      else
         Set_Field (Hist, "pv_w", JSON_Null);
         Set_Field (Hist, "ac_w", JSON_Null);
         Set_Field (Hist, "pv_min_w", JSON_Null);
         Set_Field (Hist, "pv_max_w", JSON_Null);
         Set_Field (Hist, "bat_w", JSON_Null);
         Set_Field (Hist, "bat_soc", JSON_Null);
         Set_Field (Hist, "temp_c", JSON_Null);
      end if;

      if Has_KSEM and then KSEM.Valid then
         Set_Safe_Float (Hist, "grid_w", KSEM.Total_Power_W, 1);
         Set_Safe_Float (Hist, "grid_min_w", KSEM.Total_Power_W, 1);
         Set_Safe_Float (Hist, "grid_max_w", KSEM.Total_Power_W, 1);
         Set_Safe_Float (Hist, "freq_hz", KSEM.Frequency_Hz, 3);
      else
         Set_Field (Hist, "grid_w", JSON_Null);
         Set_Field (Hist, "grid_min_w", JSON_Null);
         Set_Field (Hist, "grid_max_w", JSON_Null);
         if Has_Inv and then Inv.Valid
           and then Inv.Has_Grid_Metrics and then Inv.AC_Frequency_Hz > 0.0
         then
            Set_Safe_Float (Hist, "freq_hz", Inv.AC_Frequency_Hz, 3);
         else
            Set_Field (Hist, "freq_hz", JSON_Null);
         end if;
      end if;
      Set_Safe_Float (Hist, "home_w", Derived.Home_Consumption_W, 1);
      Set_Field (Msg, "history_point", Hist);

      --  KsemPhasePoint
      if Has_KSEM and then KSEM.Valid then
         declare
            Ph : constant JSON_Value := Create_Object;
         begin
            Set_Field (Ph, "ts_ms", Int_64 (KSEM.Ts_Ms));
            Set_Safe_Float (Ph, "total_w", KSEM.Total_Power_W, 1);
            Set_Safe_Float (Ph, "l1_w", KSEM.L1.Power_W, 1);
            Set_Safe_Float (Ph, "l2_w", KSEM.L2.Power_W, 1);
            Set_Safe_Float (Ph, "l3_w", KSEM.L3.Power_W, 1);
            Set_Safe_Float (Ph, "l1_v", KSEM.L1.Voltage_V, 1);
            Set_Safe_Float (Ph, "l2_v", KSEM.L2.Voltage_V, 1);
            Set_Safe_Float (Ph, "l3_v", KSEM.L3.Voltage_V, 1);
            Set_Safe_Float (Ph, "l1_a", KSEM.L1.Current_A, 2);
            Set_Safe_Float (Ph, "l2_a", KSEM.L2.Current_A, 2);
            Set_Safe_Float (Ph, "l3_a", KSEM.L3.Current_A, 2);
            Set_Safe_Float (Ph, "freq_hz", KSEM.Frequency_Hz, 3);
            Set_Safe_Float (Ph, "va", KSEM.Total_VA, 1);
            Set_Safe_Float (Ph, "var", KSEM.Total_VAR, 1);
            Set_Safe_Float (Ph, "pf", KSEM.Total_PF, 3);
            Set_Field (Msg, "ksem_phase", Ph);
         end;
      else
         Set_Field (Msg, "ksem_phase", JSON_Null);
      end if;

      --  MPPT string updates
      if Has_Inv and then Inv.Valid and then Inv.MPPT_Count > 0 then
         declare
            M_Obj : constant JSON_Value := Create_Object;
            S_Arr : JSON_Array := Empty_Array;
         begin
            Set_Field (M_Obj, "ts_ms", Int_64 (Inv.Ts_Ms));
            for I in 1 .. Natural'Min (Inv.MPPT_Count, Max_MPPT_Strings) loop
               if Inv.MPPT_Strings (I).Valid then
                  declare
                     S_Obj : constant JSON_Value := Create_Object;
                  begin
                     Set_Field (S_Obj, "id", Integer (Inv.MPPT_Strings (I).String_ID));
                     Set_Safe_Float (S_Obj, "voltage_v", Inv.MPPT_Strings (I).Voltage_V, 1);
                     Set_Safe_Float (S_Obj, "current_a", Inv.MPPT_Strings (I).Current_A, 2);
                     Set_Safe_Float (S_Obj, "power_w", Inv.MPPT_Strings (I).Power_W, 1);
                     Append (S_Arr, S_Obj);
                  end;
               end if;
            end loop;
            Set_Field (M_Obj, "strings", S_Arr);
            Set_Field (Msg, "mppt", M_Obj);
         end;
      else
         Set_Field (Msg, "mppt", JSON_Null);
      end if;

      return Write (Msg, Compact => True);
   end WS_Sample_JSON;

   -------------------
   -- WS_Event_JSON --
   -------------------

   function WS_Event_JSON (Ev : Event_Record) return Unbounded_String is
      Msg  : constant JSON_Value := Create_Object;
      Data : constant JSON_Value := Create_Object;
   begin
      Set_Field (Msg, "type", "event");
      Set_Field (Data, "event_uid", Ev.Event_UID);
      Set_Field (Data, "start_ts_ms", Int_64 (Ev.Start_Ts_Ms));
      if Ev.End_Ts_Ms > 0 then
         Set_Field (Data, "end_ts_ms", Int_64 (Ev.End_Ts_Ms));
      else
         Set_Field (Data, "end_ts_ms", JSON_Null);
      end if;
      Set_Field (Data, "duration_ms", Int_64 (Ev.Duration_Ms));
      Set_Field (Data, "source", Ev.Source);
      Set_Field (Data, "event_type", Ev.Event_Type);
      Set_Field (Data, "channel", Ev.Channel);
      Set_Field (Data, "severity", Ev.Severity);
      Set_Safe_Float (Data, "threshold", Ev.Threshold, 3);
      Set_Safe_Float (Data, "trigger_value", Ev.Trigger_Value, 3);
      Set_Safe_Float (Data, "peak_value", Ev.Peak_Value, 3);
      Set_Field (Data, "unit", Ev.Unit);
      Set_Field (Data, "active", Ev.Active);
      Set_Field (Data, "has_trace", Length (Ev.Trace_JSON) > 2);
      Set_Field (Msg, "data", Data);
      return Write (Msg, Compact => True);
   end WS_Event_JSON;

   ------------------------
   -- System_Status_JSON --
   ------------------------

   function System_Status_JSON
     (Snap           : Live_Snapshot;
      DB             : DB_Stats;
      Inv_Int_Ms     : Positive;
      Inv_DB_Int_Ms  : Positive;
      Inv_Tau_Ms     : Natural;
      KSEM_Int_Ms    : Positive;
      KSEM_DB_Int_Ms : Positive;
      KSEM_Tau_Ms    : Natural;
      DB_Path        : String;
      Retention_Days : Natural;
      Max_Samples    : Natural;
      Max_Events     : Natural;
      Thresholds     : Event_Thresholds) return Unbounded_String
   is
      Root    : constant JSON_Value := Create_Object;
      Cfg_Obj : constant JSON_Value := Create_Object;
      Evt_Obj : constant JSON_Value := Create_Object;
      Dev_Obj : constant JSON_Value := Create_Object;
      Pol_Obj : constant JSON_Value := Create_Object;
   begin
      Set_Field (Root, "now_ms", Int_64 (Snap.Now_Ms));
      Set_Field (Root, "start_time_ms", Int_64 (Snap.Start_Time_Ms));
      Set_Field (Root, "simulate", Snap.Simulate);

      Set_Field (Cfg_Obj, "inverter_interval_ms", Integer (Inv_Int_Ms));
      Set_Field (Cfg_Obj, "inverter_db_interval_ms", Integer (Inv_DB_Int_Ms));
      Set_Field (Cfg_Obj, "inverter_filter_tau_ms", Integer (Inv_Tau_Ms));
      Set_Field (Cfg_Obj, "ksem_interval_ms", Integer (KSEM_Int_Ms));
      Set_Field (Cfg_Obj, "ksem_db_interval_ms", Integer (KSEM_DB_Int_Ms));
      Set_Field (Cfg_Obj, "ksem_filter_tau_ms", Integer (KSEM_Tau_Ms));
      Set_Field (Cfg_Obj, "db_path", DB_Path);
      Set_Field (Cfg_Obj, "retention_days", Integer (Retention_Days));
      Set_Field (Cfg_Obj, "max_samples", Integer (Max_Samples));
      Set_Field (Cfg_Obj, "max_events", Integer (Max_Events));

      Set_Safe_Float (Evt_Obj, "voltage_high_v", Thresholds.Voltage_High_V, 1);
      Set_Safe_Float (Evt_Obj, "voltage_low_v", Thresholds.Voltage_Low_V, 1);
      Set_Safe_Float (Evt_Obj, "voltage_unbalance_pct", Thresholds.Voltage_Unbalance_Pct, 1);
      Set_Safe_Float (Evt_Obj, "freq_high_hz", Thresholds.Freq_High_Hz, 2);
      Set_Safe_Float (Evt_Obj, "freq_low_hz", Thresholds.Freq_Low_Hz, 2);
      Set_Safe_Float (Evt_Obj, "temp_high_c", Thresholds.Temp_High_C, 1);
      Set_Field (Cfg_Obj, "event_thresholds", Evt_Obj);
      Set_Field (Root, "config", Cfg_Obj);

      Set_Field (Dev_Obj, "inverter", Device_Meta_Object (Snap.Inv_Meta));
      Set_Field (Dev_Obj, "ksem", Device_Meta_Object (Snap.KSEM_Meta));
      Set_Field (Root, "devices", Dev_Obj);

      Set_Field (Pol_Obj, "inverter", Poller_Stats_Object (Snap.Inv_Stats));
      Set_Field (Pol_Obj, "ksem", Poller_Stats_Object (Snap.KSEM_Stats));
      Set_U64 (Pol_Obj, "dropped_inverter", Snap.Dropped_Inv);
      Set_U64 (Pol_Obj, "dropped_ksem", Snap.Dropped_KSEM);
      Set_Field (Root, "pollers", Pol_Obj);

      Set_Field (Root, "database", DB_Stats_Object (DB));
      return Write (Root, Compact => True);
   end System_Status_JSON;

   -----------------------
   -- Build_Health_JSON --
   -----------------------

   procedure Build_Health_JSON
     (Snap              : Live_Snapshot;
      DB_Health         : DB_Health_Status;
      Now_Mono_Ms       : Interfaces.Integer_64;
      Flush_Interval_Ms : Positive;
      Shutting_Down     : Boolean;
      Healthy           : out Boolean;
      Body_JSON         : out Unbounded_String)
   is
      Max_Stale_Ms : constant Interfaces.Integer_64 :=
        Interfaces.Integer_64'Max (30_000, Interfaces.Integer_64 (Flush_Interval_Ms) * 10);
      Flush_Age_Ms : constant Interfaces.Integer_64 :=
        (if DB_Health.Last_Flush_Mono_Ms > 0
         then Interfaces.Integer_64'Max (0, Now_Mono_Ms - DB_Health.Last_Flush_Mono_Ms)
         else -1);
      DB_OK        : constant Boolean :=
        (not Shutting_Down)
        and then DB_Health.Writer_Started
        and then DB_Health.Writer_OK
        and then DB_Health.Consecutive_Errors < 3
        and then Flush_Age_Ms >= 0
        and then Flush_Age_Ms <= Max_Stale_Ms;
      Inv_OK       : constant Boolean :=
        (not Snap.Inv_Stats.Enabled) or else Snap.Inv_Stats.Connected;
      KSEM_OK      : constant Boolean :=
        (not Snap.KSEM_Stats.Enabled) or else Snap.KSEM_Stats.Connected;
      Uptime_S     : constant Interfaces.Integer_64 :=
        Interfaces.Integer_64'Max (0, (Snap.Now_Ms - Snap.Start_Time_Ms) / 1_000);
      Status_Str   : constant String :=
        (if Shutting_Down then "stopping"
         elsif not DB_OK then "unhealthy"
         elsif not (Inv_OK and then KSEM_OK) then "degraded"
         else "ok");

      Root    : constant JSON_Value := Create_Object;
      DB_Obj  : constant JSON_Value := Create_Object;
      Pol_Obj : constant JSON_Value := Create_Object;
      Inv_Obj : constant JSON_Value := Create_Object;
      K_Obj   : constant JSON_Value := Create_Object;
   begin
      Healthy := (not Shutting_Down) and then DB_OK and then Inv_OK and then KSEM_OK;

      Set_Field (Root, "status", Status_Str);
      Set_Field (Root, "healthy", Healthy);
      Set_Field (Root, "uptime_s", Int_64 (Uptime_S));
      Set_Field (Root, "simulate", Snap.Simulate);

      Set_Field (DB_Obj, "ok", DB_OK);
      Set_Field (DB_Obj, "started", DB_Health.Writer_Started);
      Set_Field (DB_Obj, "last_flush_age_ms", Int_64 (Flush_Age_Ms));
      Set_Field (DB_Obj, "consecutive_errors", Integer (DB_Health.Consecutive_Errors));
      Set_Field (DB_Obj, "last_error", DB_Health.Last_Error);
      Set_Field (Root, "db_writer", DB_Obj);

      Set_Field (Inv_Obj, "enabled", Snap.Inv_Stats.Enabled);
      Set_Field (Inv_Obj, "connected", Snap.Inv_Stats.Connected);
      Set_Field (Inv_Obj, "ok", Inv_OK);
      Set_Field (Inv_Obj, "last_error", Snap.Inv_Stats.Last_Error);
      Set_Field (Pol_Obj, "inverter", Inv_Obj);

      Set_Field (K_Obj, "enabled", Snap.KSEM_Stats.Enabled);
      Set_Field (K_Obj, "connected", Snap.KSEM_Stats.Connected);
      Set_Field (K_Obj, "ok", KSEM_OK);
      Set_Field (K_Obj, "last_error", Snap.KSEM_Stats.Last_Error);
      Set_Field (Pol_Obj, "ksem", K_Obj);

      Set_Field (Root, "pollers", Pol_Obj);

      Body_JSON := Write (Root, Compact => True);
   end Build_Health_JSON;

end Monitor.JSON;
