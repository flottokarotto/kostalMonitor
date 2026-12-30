--  Monitor.JSON - Implementation
--  Copyright (c) 2026 Florian Fischer
--  SPDX-License-Identifier: MIT

with Ada.Float_Text_IO;
with Ada.Long_Float_Text_IO;
with Ada.Strings;
with Ada.Strings.Fixed;

package body Monitor.JSON is

   HEX : constant String := "0123456789abcdef";

   -------------------
   -- Escape_String --
   -------------------

   function Escape_String (S : String) return String is
      Buf : Unbounded_String;
   begin
      for C of S loop
         case C is
            when '"'  => Append (Buf, "\""");
            when '\'  => Append (Buf, "\\");
            when ASCII.BS => Append (Buf, "\b");
            when ASCII.FF => Append (Buf, "\f");
            when ASCII.LF => Append (Buf, "\n");
            when ASCII.CR => Append (Buf, "\r");
            when ASCII.HT => Append (Buf, "\t");
            when others =>
               if Character'Pos (C) < 32 then
                  declare
                     Code : constant Natural := Character'Pos (C);
                  begin
                     Append
                       (Buf,
                        "\u00" & HEX (HEX'First + Code / 16)
                               & HEX (HEX'First + Code mod 16));
                  end;
               else
                  Append (Buf, C);
               end if;
         end case;
      end loop;
      return To_String (Buf);
   end Escape_String;

   -----------
   -- Quote --
   -----------

   function Quote (S : String) return String is
     ('"' & Escape_String (S) & '"');

   function Quote (U : Unbounded_String) return String is
     ('"' & Escape_String (To_String (U)) & '"');

   ---------------
   -- Fmt_Float --
   ---------------

   function Fmt_Float (Val : Float; Decimals : Natural := 2) return String is
   begin
      if not Val'Valid then
         return "null";
      end if;
      if abs (Val) > 1.0E18 then
         return "null";
      end if;
      declare
         Buf : String (1 .. 48);
      begin
         Ada.Float_Text_IO.Put (Buf, Val, Aft => Decimals, Exp => 0);
         return Ada.Strings.Fixed.Trim (Buf, Ada.Strings.Both);
      end;
   exception
      when Constraint_Error =>
         return "null";
   end Fmt_Float;

   ----------------
   -- Fmt_Double --
   ----------------

   function Fmt_Double
     (Val      : Interfaces.IEEE_Float_64;
      Decimals : Natural := 2) return String
   is
      LF : constant Long_Float := Long_Float (Val);
   begin
      if not Val'Valid then
         return "null";
      end if;
      if abs (LF) > 1.0E18 then
         return "null";
      end if;
      declare
         Buf : String (1 .. 64);
      begin
         Ada.Long_Float_Text_IO.Put (Buf, LF, Aft => Decimals, Exp => 0);
         return Ada.Strings.Fixed.Trim (Buf, Ada.Strings.Both);
      end;
   exception
      when Constraint_Error =>
         return "null";
   end Fmt_Double;

   -------------
   -- Fmt_I64 --
   -------------

   function Fmt_I64 (Val : Interfaces.Integer_64) return String is
     (Ada.Strings.Fixed.Trim (Val'Image, Ada.Strings.Both));

   -------------
   -- Fmt_U64 --
   -------------

   function Fmt_U64 (Val : Interfaces.Unsigned_64) return String is
     (Ada.Strings.Fixed.Trim (Val'Image, Ada.Strings.Both));

   -------------
   -- Fmt_Int --
   -------------

   function Fmt_Int (Val : Integer) return String is
     (Ada.Strings.Fixed.Trim (Val'Image, Ada.Strings.Both));

   --------------
   -- Fmt_Bool --
   --------------

   function Fmt_Bool (Val : Boolean) return String is
     (if Val then "true" else "false");

   ----------------------
   -- Device_Meta_JSON --
   ----------------------

   function Device_Meta_JSON (Meta : Device_Metadata) return String is
   begin
      return "{"
        & """role"":" & Quote (Meta.Role)
        & ",""host"":" & Quote (Meta.Host)
        & ",""port"":" & Fmt_Int (Meta.Port)
        & ",""unit_id"":" & Fmt_Int (Meta.Unit_Id)
        & ",""manufacturer"":" & Quote (Meta.Manufacturer)
        & ",""model"":" & Quote (Meta.Model)
        & ",""serial"":" & Quote (Meta.Serial)
        & ",""firmware"":" & Quote (Meta.Firmware)
        & ",""models"":" & Quote (Meta.Models_CSV)
        & ",""discovered"":" & Fmt_Bool (Meta.Discovered)
        & ",""updated_ms"":" & Fmt_I64 (Meta.Updated_Ms)
        & "}";
   end Device_Meta_JSON;

   -----------------------
   -- Poller_Stats_JSON --
   -----------------------

   function Poller_Stats_JSON (Stats : Poller_Stats) return String is
   begin
      return "{"
        & """enabled"":" & Fmt_Bool (Stats.Enabled)
        & ",""connected"":" & Fmt_Bool (Stats.Connected)
        & ",""total_polls"":" & Fmt_U64 (Stats.Total_Polls)
        & ",""error_count"":" & Fmt_U64 (Stats.Error_Count)
        & ",""last_poll_ms"":" & Fmt_I64 (Stats.Last_Poll_Ms)
        & ",""last_rtt_ms"":" & Fmt_Float (Stats.Last_RTT_Ms, 1)
        & ",""effective_hz"":" & Fmt_Float (Stats.Effective_Hz, 2)
        & ",""last_error"":" & Quote (Stats.Last_Error)
        & "}";
   end Poller_Stats_JSON;

   ------------------------
   -- Live_Snapshot_JSON --
   ------------------------

   function Live_Snapshot_JSON (Snap : Live_Snapshot) return Unbounded_String is
      Out_S : Unbounded_String;
      Inv   : Inverter_Sample renames Snap.Inverter;
      K     : KSEM_Sample renames Snap.KSEM;
      D     : Derived_Metrics renames Snap.Derived;
   begin
      Append (Out_S, "{");
      Append (Out_S, """now_ms"":" & Fmt_I64 (Snap.Now_Ms));
      Append (Out_S, ",""start_time_ms"":" & Fmt_I64 (Snap.Start_Time_Ms));
      Append (Out_S, ",""simulate"":" & Fmt_Bool (Snap.Simulate));

      --  Derived energy balance
      Append (Out_S, ",""derived"":{");
      Append (Out_S, """pv_power_w"":" & Fmt_Float (D.PV_Power_W, 1));
      Append (Out_S, ",""battery_power_w"":" & Fmt_Float (D.Battery_Power_W, 1));
      Append (Out_S, ",""grid_power_w"":" & Fmt_Float (D.Grid_Power_W, 1));
      Append (Out_S, ",""home_consumption_w"":" & Fmt_Float (D.Home_Consumption_W, 1));
      Append (Out_S, ",""autarky_pct"":" & Fmt_Float (D.Autarky_Pct, 1));
      Append (Out_S, ",""self_consumption_pct"":" & Fmt_Float (D.Self_Consumption_Pct, 1));
      Append (Out_S, ",""efficiency_pct"":" & Fmt_Float (D.Efficiency_Pct, 1));
      Append (Out_S, "}");

      --  Inverter
      Append (Out_S, ",""inverter"":{");
      Append (Out_S, """valid"":" & Fmt_Bool (Inv.Valid));
      Append (Out_S, ",""ts_ms"":" & Fmt_I64 (Inv.Ts_Ms));
      Append (Out_S, ",""ac_power_w"":" & Fmt_Float (Inv.AC_Power_W, 1));
      Append (Out_S, ",""ac_voltage_l1_v"":" & Fmt_Float (Inv.AC_Voltage_L1_V, 1));
      Append (Out_S, ",""ac_voltage_l2_v"":" & Fmt_Float (Inv.AC_Voltage_L2_V, 1));
      Append (Out_S, ",""ac_voltage_l3_v"":" & Fmt_Float (Inv.AC_Voltage_L3_V, 1));
      Append (Out_S, ",""ac_current_a"":" & Fmt_Float (Inv.AC_Current_A, 2));
      Append (Out_S, ",""ac_current_l1_a"":" & Fmt_Float (Inv.AC_Current_L1_A, 2));
      Append (Out_S, ",""ac_current_l2_a"":" & Fmt_Float (Inv.AC_Current_L2_A, 2));
      Append (Out_S, ",""ac_current_l3_a"":" & Fmt_Float (Inv.AC_Current_L3_A, 2));
      Append (Out_S, ",""ac_freq_hz"":" & Fmt_Float (Inv.AC_Frequency_Hz, 3));
      Append (Out_S, ",""ac_va"":" & Fmt_Float (Inv.AC_VA, 1));
      Append (Out_S, ",""ac_var"":" & Fmt_Float (Inv.AC_VAR, 1));
      Append (Out_S, ",""ac_pf"":" & Fmt_Float (Inv.AC_PF, 3));
      Append (Out_S, ",""ac_energy_wh"":" & Fmt_Float (Inv.AC_Energy_Wh, 0));
      Append (Out_S, ",""dc_power_w"":" & Fmt_Float (Inv.DC_Power_W, 1));
      Append (Out_S, ",""dc_voltage_v"":" & Fmt_Float (Inv.DC_Voltage_V, 1));
      Append (Out_S, ",""dc_current_a"":" & Fmt_Float (Inv.DC_Current_A, 2));
      Append (Out_S, ",""cabinet_temp_c"":" & Fmt_Float (Inv.Cabinet_Temp_C, 1));
      Append (Out_S, ",""heatsink_temp_c"":" & Fmt_Float (Inv.Heatsink_Temp_C, 1));
      Append (Out_S, ",""op_state"":" & Fmt_Int (Inv.Op_State));
      Append (Out_S, ",""rtt_ms"":" & Fmt_Float (Inv.RTT_Ms, 1));
      Append (Out_S, ",""has_storage"":" & Fmt_Bool (Inv.Has_Storage));
      Append (Out_S, ",""battery"":{");
      Append (Out_S, """soc_pct"":" & Fmt_Float (Inv.Bat_SOC_Pct, 1));
      Append (Out_S, ",""power_w"":" & Fmt_Float (Inv.Bat_Power_W, 1));
      Append (Out_S, ",""voltage_v"":" & Fmt_Float (Inv.Bat_Voltage_V, 1));
      Append (Out_S, ",""current_a"":" & Fmt_Float (Inv.Bat_Current_A, 2));
      Append (Out_S, ",""soh_pct"":" & Fmt_Float (Inv.Bat_SOH_Pct, 1));
      Append (Out_S, ",""cycles"":" & Fmt_Int (Inv.Bat_Cycles));
      Append (Out_S, ",""cell_v_min"":" & Fmt_Float (Inv.Bat_Cell_V_Min, 3));
      Append (Out_S, ",""cell_v_max"":" & Fmt_Float (Inv.Bat_Cell_V_Max, 3));
      Append (Out_S, ",""cell_v_avg"":" & Fmt_Float (Inv.Bat_Cell_V_Avg, 3));
      Append (Out_S, ",""status"":" & Fmt_Int (Inv.Bat_Status));
      Append (Out_S, ",""alarm"":" & Fmt_Bool (Inv.Bat_Alarm));
      Append (Out_S, "}");
      Append (Out_S, ",""mppt"":[");
      declare
         First : Boolean := True;
      begin
         for I in 1 .. Natural'Min (Inv.MPPT_Count, Max_MPPT_Strings) loop
            if Inv.MPPT_Strings (I).Valid then
               if not First then
                  Append (Out_S, ",");
               end if;
               First := False;
               Append
                 (Out_S,
                  "{""id"":" & Fmt_Int (Inv.MPPT_Strings (I).String_ID)
                  & ",""voltage_v"":" & Fmt_Float (Inv.MPPT_Strings (I).Voltage_V, 1)
                  & ",""current_a"":" & Fmt_Float (Inv.MPPT_Strings (I).Current_A, 2)
                  & ",""power_w"":" & Fmt_Float (Inv.MPPT_Strings (I).Power_W, 1)
                  & ",""state"":" & Fmt_Int (Inv.MPPT_Strings (I).State)
                  & "}");
            end if;
         end loop;
      end;
      Append (Out_S, "]}");

      --  KSEM
      Append (Out_S, ",""ksem"":{");
      Append (Out_S, """valid"":" & Fmt_Bool (K.Valid));
      Append (Out_S, ",""ts_ms"":" & Fmt_I64 (K.Ts_Ms));
      Append (Out_S, ",""total_power_w"":" & Fmt_Float (K.Total_Power_W, 1));
      Append (Out_S, ",""voltage_ln_v"":" & Fmt_Float (K.Voltage_LN_V, 1));
      Append (Out_S, ",""voltage_ll_v"":" & Fmt_Float (K.Voltage_LL_V, 1));
      Append (Out_S, ",""total_current_a"":" & Fmt_Float (K.Total_Current_A, 2));
      Append (Out_S, ",""freq_hz"":" & Fmt_Float (K.Frequency_Hz, 3));
      Append (Out_S, ",""total_va"":" & Fmt_Float (K.Total_VA, 1));
      Append (Out_S, ",""total_var"":" & Fmt_Float (K.Total_VAR, 1));
      Append (Out_S, ",""total_pf"":" & Fmt_Float (K.Total_PF, 3));
      Append (Out_S, ",""total_exp_wh"":" & Fmt_Float (K.Total_Exp_Wh, 0));
      Append (Out_S, ",""total_imp_wh"":" & Fmt_Float (K.Total_Imp_Wh, 0));
      Append (Out_S, ",""rtt_ms"":" & Fmt_Float (K.RTT_Ms, 1));
      Append (Out_S, ",""l1"":{""power_w"":" & Fmt_Float (K.L1.Power_W, 1)
        & ",""voltage_v"":" & Fmt_Float (K.L1.Voltage_V, 1)
        & ",""current_a"":" & Fmt_Float (K.L1.Current_A, 2)
        & ",""pf"":" & Fmt_Float (K.L1.PF, 3) & "}");
      Append (Out_S, ",""l2"":{""power_w"":" & Fmt_Float (K.L2.Power_W, 1)
        & ",""voltage_v"":" & Fmt_Float (K.L2.Voltage_V, 1)
        & ",""current_a"":" & Fmt_Float (K.L2.Current_A, 2)
        & ",""pf"":" & Fmt_Float (K.L2.PF, 3) & "}");
      Append (Out_S, ",""l3"":{""power_w"":" & Fmt_Float (K.L3.Power_W, 1)
        & ",""voltage_v"":" & Fmt_Float (K.L3.Voltage_V, 1)
        & ",""current_a"":" & Fmt_Float (K.L3.Current_A, 2)
        & ",""pf"":" & Fmt_Float (K.L3.PF, 3) & "}");
      Append (Out_S, "}");

      Append (Out_S, ",""meta"":{""inverter"":" & Device_Meta_JSON (Snap.Inv_Meta)
        & ",""ksem"":" & Device_Meta_JSON (Snap.KSEM_Meta) & "}");
      Append (Out_S, ",""stats"":{""inverter"":" & Poller_Stats_JSON (Snap.Inv_Stats)
        & ",""ksem"":" & Poller_Stats_JSON (Snap.KSEM_Stats)
        & ",""dropped_inverter"":" & Fmt_U64 (Snap.Dropped_Inv)
        & ",""dropped_ksem"":" & Fmt_U64 (Snap.Dropped_KSEM) & "}");
      Append (Out_S, "}");
      return Out_S;
   end Live_Snapshot_JSON;

   -------------------
   -- DB_Stats_JSON --
   -------------------

   function DB_Stats_JSON (Stats : DB_Stats) return String is
   begin
      return "{"
        & """inverter_rows"":" & Fmt_U64 (Stats.Inverter_Rows)
        & ",""ksem_rows"":" & Fmt_U64 (Stats.KSEM_Rows)
        & ",""mppt_rows"":" & Fmt_U64 (Stats.MPPT_Rows)
        & ",""earliest_ms"":" & Fmt_I64 (Stats.Earliest_Ms)
        & ",""latest_ms"":" & Fmt_I64 (Stats.Latest_Ms)
        & ",""file_bytes"":" & Fmt_U64 (Stats.File_Bytes)
        & ",""wal_bytes"":" & Fmt_U64 (Stats.WAL_Bytes)
        & "}";
   end DB_Stats_JSON;

   ------------------------
   -- System_Status_JSON --
   ------------------------

   function System_Status_JSON
     (Snap           : Live_Snapshot;
      DB             : DB_Stats;
      Inv_Int_Ms     : Positive;
      KSEM_Int_Ms    : Positive;
      DB_Path        : String;
      Retention_Days : Natural) return Unbounded_String
   is
      Out_S : Unbounded_String;
   begin
      Append (Out_S, "{");
      Append (Out_S, """now_ms"":" & Fmt_I64 (Snap.Now_Ms));
      Append (Out_S, ",""start_time_ms"":" & Fmt_I64 (Snap.Start_Time_Ms));
      Append (Out_S, ",""simulate"":" & Fmt_Bool (Snap.Simulate));
      Append (Out_S, ",""config"":{");
      Append (Out_S, """inverter_interval_ms"":" & Fmt_Int (Inv_Int_Ms));
      Append (Out_S, ",""ksem_interval_ms"":" & Fmt_Int (KSEM_Int_Ms));
      Append (Out_S, ",""db_path"":" & Quote (DB_Path));
      Append (Out_S, ",""retention_days"":" & Fmt_Int (Retention_Days));
      Append (Out_S, "}");
      Append (Out_S, ",""devices"":{""inverter"":" & Device_Meta_JSON (Snap.Inv_Meta)
        & ",""ksem"":" & Device_Meta_JSON (Snap.KSEM_Meta) & "}");
      Append (Out_S, ",""pollers"":{""inverter"":" & Poller_Stats_JSON (Snap.Inv_Stats)
        & ",""ksem"":" & Poller_Stats_JSON (Snap.KSEM_Stats)
        & ",""dropped_inverter"":" & Fmt_U64 (Snap.Dropped_Inv)
        & ",""dropped_ksem"":" & Fmt_U64 (Snap.Dropped_KSEM) & "}");
      Append (Out_S, ",""database"":" & DB_Stats_JSON (DB));
      Append (Out_S, "}");
      return Out_S;
   end System_Status_JSON;

end Monitor.JSON;
