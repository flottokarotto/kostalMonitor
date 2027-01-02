--  Test_Kostal_Monitor - SQLite & end-to-end SunSpec Modbus integration tests
--  Copyright (c) 2026 Florian Fischer
--  SPDX-License-Identifier: MIT

with Ada.Command_Line;
with Ada.Numerics;
with Ada.Numerics.Long_Elementary_Functions;
with Ada.Directories;
with Ada.Environment_Variables;
with Ada.Strings.Fixed;
with Ada.Strings.Unbounded; use Ada.Strings.Unbounded;
with Ada.Text_IO;           use Ada.Text_IO;
with Interfaces;            use Interfaces;
with Interfaces.C;
with Interfaces.C.Strings;

with Ada_JSON;
with Ada_Modbus;
with Ada_Sqlite_Thin;
with Monitor.Auth;
with Monitor.Database;
with Monitor.Events;
with Monitor.Filter;
with Monitor.JSON;
with Monitor.Metrics;
with Monitor.Modbus_Kostal;
with Monitor.Modbus_KSEM;
with Monitor.Simulator;
with Monitor.Systemd;
with Monitor.Time;
with Monitor.Types; use Monitor.Types;

procedure Test_Kostal_Monitor is

   Passed : Natural := 0;

   procedure Assert (Cond : Boolean; Name : String) is
   begin
      if not Cond then
         raise Program_Error with "FAIL: " & Name;
      end if;
      Passed := Passed + 1;
      Put_Line ("  [OK] " & Name);
   end Assert;

   function Contains (Haystack : String; Needle : String) return Boolean is
     (Ada.Strings.Fixed.Index (Haystack, Needle) > 0);

   Tmp_DB : constant String := "/tmp/kostal_monitor_unit_test.db";

   procedure Cleanup_DB is
      procedure Rm (P : String) is
      begin
         if Ada.Directories.Exists (P) then
            Ada.Directories.Delete_File (P);
         end if;
      end Rm;
   begin
      Rm (Tmp_DB);
      Rm (Tmp_DB & "-wal");
      Rm (Tmp_DB & "-shm");
   end Cleanup_DB;

   procedure Test_Time_Clock is
      T_Wall : constant Monitor.Time.Timestamp_Ms := Monitor.Time.Now_Ms;
      M0     : constant Integer_64 := Monitor.Time.Monotonic_Ms;
      U0     : constant Unsigned_32 := Monitor.Time.Modbus_Tick_Ms;
      M1     : Integer_64;
      U1     : Unsigned_32;
      Delta_M : Integer_64;
   begin
      Put_Line ("--- Portable Ada Time Clock Tests ---");
      Assert (T_Wall > 1_700_000_000_000, "Now_Ms returns valid post-2023 UTC epoch ms");
      delay 0.05;
      M1 := Monitor.Time.Monotonic_Ms;
      U1 := Monitor.Time.Modbus_Tick_Ms;
      Delta_M := M1 - M0;
      Assert (Delta_M >= 40 and then Delta_M <= 1000,
              "Monotonic_Ms advances ~50 ms across delay 0.05");
      Assert (U1 - U0 >= 40 and then U1 - U0 <= 1000,
              "Modbus_Tick_Ms advances monotonically across delay 0.05");
   end Test_Time_Clock;

   procedure Test_Database is
      W       : Monitor.Database.Writer_Handle;
      Base_Ts : constant Monitor.Time.Timestamp_Ms := Monitor.Time.Now_Ms - 10_000;
      Inv_B   : Inverter_Sample_Array (1 .. 5);
      KSEM_B  : KSEM_Sample_Array (1 .. 5);
      Meta_I  : Device_Metadata;
      Meta_K  : Device_Metadata;
   begin
      Put_Line ("--- Database Tests ---");
      Cleanup_DB;
      Monitor.Database.Initialize_Schema (Tmp_DB);
      Monitor.Database.Open_Writer (W, Tmp_DB);

      Meta_I.Role         := To_Unbounded_String ("inverter");
      Meta_I.Host         := To_Unbounded_String ("127.0.0.1");
      Meta_I.Port         := 1502;
      Meta_I.Unit_Id      := 71;
      Meta_I.Manufacturer := To_Unbounded_String ("KOSTAL");
      Meta_I.Model        := To_Unbounded_String ("PLENTICORE plus 10");
      Meta_I.Serial       := To_Unbounded_String ("TEST-INV-01");
      Meta_I.Firmware     := To_Unbounded_String ("02.07");
      Meta_I.Models_CSV   := To_Unbounded_String ("1,103,124,160,802");
      Meta_I.Discovered   := True;
      Meta_I.Updated_Ms   := Base_Ts;
      Monitor.Database.Upsert_Device (W, Meta_I);

      Meta_K.Role         := To_Unbounded_String ("ksem");
      Meta_K.Host         := To_Unbounded_String ("127.0.0.1");
      Meta_K.Port         := 502;
      Meta_K.Unit_Id      := 1;
      Meta_K.Manufacturer := To_Unbounded_String ("KOSTAL");
      Meta_K.Model        := To_Unbounded_String ("KSEM G2");
      Meta_K.Serial       := To_Unbounded_String ("TEST-KSEM-01");
      Meta_K.Firmware     := To_Unbounded_String ("2.6.0");
      Meta_K.Models_CSV   := To_Unbounded_String ("1,203");
      Meta_K.Discovered   := True;
      Meta_K.Updated_Ms   := Base_Ts;
      Monitor.Database.Upsert_Device (W, Meta_K);

      for I in 1 .. 5 loop
         declare
            Ts : constant Monitor.Time.Timestamp_Ms := Base_Ts + Integer_64 (I) * 500;
         begin
            Inv_B (I) :=
              (Ts_Ms           => Ts,
               AC_Power_W      => 3000.0 + Float (I) * 100.0,
               AC_Voltage_L1_V => 230.0,
               AC_Voltage_L2_V => 230.2,
               AC_Voltage_L3_V => 229.8,
               AC_Current_A    => 13.0,
               AC_Frequency_Hz => 50.01,
               AC_Energy_Wh    => 1_000_000.0 + Float (I) * 250.0,
               DC_Power_W      => 3150.0 + Float (I) * 100.0,
               DC_Voltage_V    => 520.0,
               DC_Current_A    => 6.1,
               Cabinet_Temp_C  => 41.0,
               Heatsink_Temp_C => 46.5,
               Op_State        => 4,
               Has_Storage     => True,
               Bat_SOC_Pct     => 60.0 + Float (I),
               Bat_Power_W     => 500.0,
               Bat_Voltage_V   => 385.0,
               Bat_Current_A   => 1.3,
               Bat_SOH_Pct     => 98.5,
               Bat_Cycles      => 120,
               Bat_Cell_V_Min  => 3.280,
               Bat_Cell_V_Max  => 3.295,
               Bat_Cell_V_Avg  => 3.288,
               Bat_Status      => 4,
               Bat_Alarm       => False,
               MPPT_Count      => 2,
               MPPT_Strings    =>
                 [1 => (1, 530.0, 3.5, 1855.0, 4, True),
                  2 => (2, 480.0, 2.9, 1392.0, 4, True),
                  others => <>],
               RTT_Ms          => 12.0,
               Valid           => True,
               others          => <>);

            KSEM_B (I) :=
              (Ts_Ms           => Ts,
               Total_Power_W   => -1200.0 + Float (I) * 50.0,
               Voltage_LN_V    => 230.0,
               Voltage_LL_V    => 398.4,
               Total_Current_A => 5.2,
               Frequency_Hz    => 50.005,
               Total_VA        => 1220.0,
               Total_VAR       => 80.0,
               Total_PF        => 0.985,
               Total_Exp_Wh    => 500_000.0 + Float (I) * 300.0,
               Total_Imp_Wh    => 200_000.0 + Float (I) * 100.0,
               L1              => (-400.0, 230.1, -1.7, 405.0, -30.0, 0.99),
               L2              => (-410.0, 229.9, -1.8, 415.0, -25.0, 0.98),
               L3              => (-390.0, 230.0, -1.7, 395.0, -25.0, 0.99),
               Meter_Events    => 0,
               RTT_Ms          => 8.0,
               Valid           => True,
               others          => <>);
         end;
      end loop;

      Monitor.Database.Flush_Batch (W, Inv_B, KSEM_B);
      Monitor.Database.Close_Writer (W);

      declare
         S : constant DB_Stats := Monitor.Database.Get_DB_Stats (Tmp_DB);
      begin
         Assert (S.Inverter_Rows = 5, "Inverter row count = 5");
         Assert (S.KSEM_Rows = 5, "KSEM row count = 5");
         Assert (S.MPPT_Rows = 10, "MPPT row count = 10 (5 samples x 2 strings)");
         Assert (S.File_Bytes > 0, "DB file size > 0");
      end;

      declare
         Hist_Str : constant String := To_String
           (Monitor.Database.Query_History_JSON
              (Tmp_DB, Base_Ts, Base_Ts + 10_000, Max_Buckets => 100));
         MPPT_Str : constant String := To_String
           (Monitor.Database.Query_MPPT_History_JSON
              (Tmp_DB, Base_Ts, Base_Ts + 10_000, Max_Buckets => 100));
         Ph_Str   : constant String := To_String
           (Monitor.Database.Query_KSEM_Phases_JSON
              (Tmp_DB, Base_Ts, Base_Ts + 10_000, Max_Buckets => 100));
         Sum_Str  : constant String := To_String
           (Monitor.Database.Query_Energy_Summary_JSON (Tmp_DB, 7));
         CSV      : constant String := To_String
           (Monitor.Database.Export_CSV
              (Tmp_DB, Monitor.Database.Table_KSEM, Base_Ts, Base_Ts + 10_000));

         Hist_Res : constant Ada_JSON.Read_Result := Ada_JSON.Read (Hist_Str);
         MPPT_Res : constant Ada_JSON.Read_Result := Ada_JSON.Read (MPPT_Str);
         Ph_Res   : constant Ada_JSON.Read_Result := Ada_JSON.Read (Ph_Str);
         Sum_Res  : constant Ada_JSON.Read_Result := Ada_JSON.Read (Sum_Str);
      begin
         Assert (Hist_Res.Success, "History JSON parses with Ada_JSON");
         Assert (Ada_JSON.Int_64'(Ada_JSON.Get (Hist_Res.Value, "bucket_ms")) = 1,
                 "Short history uses raw 1ms buckets");
         declare
            Pts : constant Ada_JSON.JSON_Array := Ada_JSON.Get (Hist_Res.Value, "points");
            P0  : Ada_JSON.JSON_Value;
         begin
            Assert (Ada_JSON.Length (Pts) = 5, "History has 5 points");
            P0 := Ada_JSON.Get (Pts, 1);
            Assert (abs (Long_Float'(Ada_JSON.Get (P0, "pv_w")) - 3250.0) < 0.01,
                    "History contains inverter PV power 3250.0");
            Assert (abs (Long_Float'(Ada_JSON.Get (P0, "grid_w")) - (-1150.0)) < 0.01,
                    "History contains KSEM grid power -1150.0");
         end;

         Assert (MPPT_Res.Success, "MPPT history JSON parses with Ada_JSON");
         declare
            Strs : constant Ada_JSON.JSON_Value := Ada_JSON.Get (MPPT_Res.Value, "strings");
         begin
            Assert (Ada_JSON.Has_Field (Strs, "1") and then Ada_JSON.Has_Field (Strs, "2"),
                    "MPPT history contains strings 1 and 2");
         end;

         Assert (Ph_Res.Success, "KSEM phases JSON parses with Ada_JSON");
         declare
            Pts : constant Ada_JSON.JSON_Array := Ada_JSON.Get (Ph_Res.Value, "points");
            P0  : constant Ada_JSON.JSON_Value := Ada_JSON.Get (Pts, 1);
         begin
            Assert (abs (Long_Float'(Ada_JSON.Get (P0, "l1_w")) - (-400.0)) < 0.01
                    and then abs (Long_Float'(Ada_JSON.Get (P0, "l3_v")) - 230.0) < 0.01,
                    "KSEM phases JSON contains L1/L3 data");
         end;

         Assert (Sum_Res.Success, "Energy summary JSON parses with Ada_JSON");
         Assert (Ada_JSON.Has_Field (Sum_Res.Value, "today"),
                 "Energy summary includes server-local today field");
         declare
            Today_S  : constant String := Ada_JSON.Get (Sum_Res.Value, "today");
            Days_Arr : constant Ada_JSON.JSON_Array := Ada_JSON.Get (Sum_Res.Value, "days");
            D0       : constant Ada_JSON.JSON_Value := Ada_JSON.Get (Days_Arr, 1);
         begin
            Assert (Today_S'Length = 10
                    and then Today_S (Today_S'First + 4) = '-'
                    and then Today_S (Today_S'First + 7) = '-',
                    "Energy summary today is formatted YYYY-MM-DD");
            Assert (abs (Long_Float'(Ada_JSON.Get (D0, "yield_kwh")) - 1.0) < 0.001,
                    "Energy summary yield delta = 1.000 kWh");
            Assert (abs (Long_Float'(Ada_JSON.Get (D0, "export_kwh")) - 1.2) < 0.001,
                    "Energy summary export delta = 1.200 kWh");
            Assert (abs (Long_Float'(Ada_JSON.Get (D0, "import_kwh")) - 0.4) < 0.001,
                    "Energy summary import delta = 0.400 kWh");
         end;

         Assert (Contains (CSV, "ts_ms,total_power_w"), "CSV export has expected header");
         Assert (Contains (CSV, "-1150.000"), "CSV export contains sample value");

         --  Bounded CSV export & streaming to file
         declare
            Limited_CSV : constant String := To_String
              (Monitor.Database.Export_CSV
                 (Tmp_DB, Monitor.Database.Table_KSEM, Base_Ts, Base_Ts + 10_000, Max_Rows => 2));
            CSV_Path    : constant String := "/tmp/kostal_monitor_export_test.csv";
            Row_Cnt     : Natural := 0;
            Trunc       : Boolean := False;
            F           : File_Type;
            Line_Cnt    : Natural := 0;
            NL_Cnt      : Natural := 0;
         begin
            for Ch of Limited_CSV loop
               if Ch = ASCII.LF then
                  NL_Cnt := NL_Cnt + 1;
               end if;
            end loop;
            Assert (NL_Cnt = 3, "Export_CSV Max_Rows=2 emits header + 2 rows");

            Monitor.Database.Export_CSV_To_File
              (DB_Path   => Tmp_DB,
               Table     => Monitor.Database.Table_KSEM,
               From_Ms   => Base_Ts,
               To_Ms     => Base_Ts + 10_000,
               File_Path => CSV_Path,
               Row_Count => Row_Cnt,
               Truncated => Trunc,
               Max_Rows  => 2);
            Assert (Row_Cnt = 2 and then Trunc,
                    "Export_CSV_To_File enforces Max_Rows=2 and flags Truncated");
            Open (F, In_File, CSV_Path);
            while not End_Of_File (F) loop
               declare
                  L : constant String := Get_Line (F);
               begin
                  if Line_Cnt = 0 then
                     Assert (Contains (L, "ts_ms,total_power_w"),
                             "Streamed CSV file has expected header");
                  end if;
                  Line_Cnt := Line_Cnt + 1;
               end;
            end loop;
            Close (F);
            Ada.Directories.Delete_File (CSV_Path);
            Assert (Line_Cnt = 3, "Streamed CSV file has header + 2 data lines");
         end;

         --  Restart recovery closes active events with end_ts_ms and duration_ms
         declare
            Orphan_Start : constant Monitor.Time.Timestamp_Ms := Monitor.Time.Now_Ms - 5_000;
            Orphan       : constant Event_Record :=
              (Event_UID     => To_Unbounded_String ("orphan-restart-1"),
               Start_Ts_Ms   => Orphan_Start,
               End_Ts_Ms     => 0,
               Duration_Ms   => 0,
               Source        => To_Unbounded_String ("ksem"),
               Event_Type    => To_Unbounded_String ("over_voltage"),
               Channel       => To_Unbounded_String ("L1"),
               Severity      => To_Unbounded_String ("warning"),
               Threshold     => 253.0,
               Trigger_Value => 255.0,
               Peak_Value    => 256.0,
               Peak_Ts_Ms    => Orphan_Start,
               Unit          => To_Unbounded_String ("V"),
               Active        => True,
               Trace_JSON    => Null_Unbounded_String);
         begin
            Monitor.Database.Open_Writer (W, Tmp_DB);
            Monitor.Database.Upsert_Events (W, [1 => Orphan]);
            Monitor.Database.Close_Writer (W);

            Monitor.Database.Initialize_Schema (Tmp_DB);
            declare
               Ev_Str : constant String := To_String
                 (Monitor.Database.Query_Events_JSON
                    (Tmp_DB, Orphan_Start - 1_000, Monitor.Time.Now_Ms + 1_000));
               Ev_Res : constant Ada_JSON.Read_Result := Ada_JSON.Read (Ev_Str);
            begin
               Assert (Ev_Res.Success, "Post-restart events JSON parses");
               declare
                  Evs : constant Ada_JSON.JSON_Array := Ada_JSON.Get (Ev_Res.Value, "events");
                  E0  : constant Ada_JSON.JSON_Value := Ada_JSON.Get (Evs, 1);
                  End_Ts : constant Integer_64 := Integer_64 (Ada_JSON.Int_64'(Ada_JSON.Get (E0, "end_ts_ms")));
                  Dur_Ms : constant Integer_64 := Integer_64 (Ada_JSON.Int_64'(Ada_JSON.Get (E0, "duration_ms")));
               begin
                  Assert (not Boolean'(Ada_JSON.Get (E0, "active")),
                          "Restart closes orphaned active event");
                  Assert (End_Ts >= Orphan_Start and then Dur_Ms > 0,
                          "Restart populates end_ts_ms and positive duration_ms");
               end;
            end;
         end;
      end;

      Cleanup_DB;
   end Test_Database;

   procedure Test_Database_Overflow is
      W       : Monitor.Database.Writer_Handle;
      Base_Ts : constant Monitor.Time.Timestamp_Ms := Monitor.Time.Now_Ms - 50_000;
      Inv_B   : Inverter_Sample_Array (1 .. 15);
      KSEM_B  : KSEM_Sample_Array (1 .. 15);
   begin
      Put_Line ("--- Database Ring-Buffer Overflow Tests ---");
      Cleanup_DB;
      Monitor.Database.Initialize_Schema (Tmp_DB);
      Monitor.Database.Open_Writer (W, Tmp_DB);

      for I in 1 .. 15 loop
         declare
            Ts : constant Monitor.Time.Timestamp_Ms := Base_Ts + Integer_64 (I) * 100;
         begin
            Inv_B (I) :=
              (Ts_Ms        => Ts,
               AC_Power_W   => Float (I) * 100.0,
               DC_Power_W   => Float (I) * 105.0,
               MPPT_Count   => 2,
               MPPT_Strings =>
                 [1 => (1, 500.0, 2.0, Float (I) * 50.0, 4, True),
                  2 => (2, 450.0, 2.0, Float (I) * 55.0, 4, True),
                  others => <>],
               Valid        => True,
               others       => <>);
            KSEM_B (I) :=
              (Ts_Ms         => Ts,
               Total_Power_W => Float (I) * 50.0,
               Valid         => True,
               others        => <>);
         end;
      end loop;

      Monitor.Database.Flush_Batch (W, Inv_B, KSEM_B);
      Monitor.Database.Enforce_Max_Samples (W, Max_Samples => 5);

      declare
         S : constant DB_Stats := Monitor.Database.Get_DB_Stats (Tmp_DB);
      begin
         Assert (S.Inverter_Rows = 5, "Overflow trimmed inverter_samples to 5");
         Assert (S.KSEM_Rows = 5, "Overflow trimmed ksem_samples to 5");
         Assert (S.MPPT_Rows = 10, "Overflow trimmed mppt_samples to 10 (5 x 2)");
         Assert (S.Earliest_Ms = Base_Ts + 11 * 100,
                 "Overflow evicted oldest 10 samples (earliest = #11)");
         Assert (S.Latest_Ms = Base_Ts + 15 * 100,
                 "Overflow kept newest sample (#15)");
      end;

      Monitor.Database.Enforce_Max_Samples (W, Max_Samples => 0);
      declare
         S : constant DB_Stats := Monitor.Database.Get_DB_Stats (Tmp_DB);
      begin
         Assert (S.Inverter_Rows = 5 and then S.KSEM_Rows = 5,
                 "Max_Samples = 0 is a safe no-op");
      end;

      Monitor.Database.Close_Writer (W);
      Cleanup_DB;
   end Test_Database_Overflow;

   procedure Test_PT1_Filter is
      Inv_F : Monitor.Filter.Inverter_PT1;
      K_F   : Monitor.Filter.KSEM_PT1;
      Raw_I : Inverter_Sample;
      Out_I : Inverter_Sample;
      Raw_K : KSEM_Sample;
      Out_K : KSEM_Sample;
   begin
      Put_Line ("--- ZOH PT1 Anti-Aliasing Filter Tests ---");

      --  0. Standalone reusable PT1_Channel tagged building block
      declare
         Ch  : Monitor.Filter.PT1_Channel;
         Out_V : Float;
      begin
         Assert (not Ch.Is_Initialized, "PT1_Channel starts uninitialized");
         Ch.Update (Raw => 0.0, Dt_Ms => 0, Tau_Ms => 2000, Output => Out_V);
         Assert (Ch.Is_Initialized and then abs (Out_V) < 0.001,
                 "PT1_Channel cold-starts cleanly on first valid sample");
         Ch.Update (Raw => 100.0, Dt_Ms => 2000, Tau_Ms => 2000, Output => Out_V);
         Assert (abs (Out_V - 63.212) < 0.05 and then abs (Ch.Value - Out_V) < 0.001,
                 "PT1_Channel hits ~63.212 at dt=tau");
         Ch.Update (Raw => 25.0, Dt_Ms => 100, Tau_Ms => 0, Output => Out_V);
         Assert (abs (Out_V - 25.0) < 0.001,
                 "PT1_Channel bypasses when Tau_Ms=0");
         Ch.Reset;
         Assert (not Ch.Is_Initialized, "PT1_Channel Reset clears state");
      end;

      --  1. Tau = 0 bypasses completely
      Raw_I := (AC_Power_W      => 1234.5,
                AC_Voltage_L1_V => 230.0,
                AC_Frequency_Hz => 50.0,
                AC_Energy_Wh    => 50_000_000.0,
                Op_State        => 4,
                Valid           => True,
                others          => <>);
      Monitor.Filter.Update (Inv_F, Raw_I, 0, Tau_Ms => 0, Filtered => Out_I);
      Raw_I.AC_Power_W := 2500.0;
      Monitor.Filter.Update (Inv_F, Raw_I, 200, Tau_Ms => 0, Filtered => Out_I);
      Assert (abs (Out_I.AC_Power_W - 2500.0) < 0.001,
              "PT1 tau=0 bypasses inverter sample unchanged");

      --  2. Cold-start snaps immediately to first valid sample
      Monitor.Filter.Reset (Inv_F);
      Raw_I := (AC_Power_W      => 0.0,
                AC_Voltage_L1_V => 230.0,
                AC_Frequency_Hz => 50.0,
                AC_Energy_Wh    => 50_000_000.0,
                Op_State        => 4,
                Has_Storage     => True,
                Bat_Cycles      => 42,
                Bat_SOC_Pct     => 55.0,
                MPPT_Count      => 1,
                MPPT_Strings    => [1 => (1, 500.0, 2.0, 1000.0, 4, True), others => <>],
                RTT_Ms          => 15.0,
                Valid           => True,
                others          => <>);
      Monitor.Filter.Update (Inv_F, Raw_I, 1000, Tau_Ms => 2000, Filtered => Out_I);
      Assert (abs (Out_I.AC_Voltage_L1_V - 230.0) < 0.001
              and then abs (Out_I.AC_Frequency_Hz - 50.0) < 0.001,
              "PT1 cold-start initializes directly without zero ramp");

      --  3. Step response at dt = tau and dt = 5*tau
      Raw_I.AC_Power_W   := 1000.0;
      Raw_I.AC_Energy_Wh := 50_001_000.0;
      Raw_I.Op_State     := 6;
      Raw_I.Bat_Cycles   := 43;
      Raw_I.RTT_Ms       := 22.0;
      Raw_I.MPPT_Strings (1).Power_W := 2000.0;
      Monitor.Filter.Update (Inv_F, Raw_I, 3000, Tau_Ms => 2000, Filtered => Out_I);
      declare
         Expected_1Tau : constant Float :=
           Float (1000.0 * (1.0 - Ada.Numerics.Long_Elementary_Functions.Exp (-1.0)));
      begin
         Assert (abs (Out_I.AC_Power_W - Expected_1Tau) < 0.1,
                 "PT1 step response at dt=tau hits ~632.12 W");
      end;

      --  5. Counters and discrete fields pass through raw
      Assert (abs (Out_I.AC_Energy_Wh - 50_001_000.0) < 0.001
              and then Out_I.Op_State = 6
              and then Out_I.Bat_Cycles = 43
              and then abs (Out_I.RTT_Ms - 22.0) < 0.001,
              "PT1 passes energy counter, op_state, bat_cycles, and rtt_ms raw");

      --  MPPT power also filtered
      declare
         Expected_MPPT : constant Float :=
           Float (1000.0 + 1000.0 * (1.0 - Ada.Numerics.Long_Elementary_Functions.Exp (-1.0)));
      begin
         Assert (abs (Out_I.MPPT_Strings (1).Power_W - Expected_MPPT) < 0.1,
                 "PT1 filters MPPT string power");
      end;

      Monitor.Filter.Update (Inv_F, Raw_I, 11_000, Tau_Ms => 2000, Filtered => Out_I);
      declare
         Expected_5Tau : constant Float :=
           Float (1000.0 * (1.0 - Ada.Numerics.Long_Elementary_Functions.Exp (-5.0)));
      begin
         Assert (abs (Out_I.AC_Power_W - Expected_5Tau) < 0.1,
                 "PT1 step response at dt=5*tau hits ~993.26 W");
      end;

      --  4. Exact ZOH time-step invariance: 10 x 200 ms == 1 x 2000 ms
      declare
         F_Multi  : Monitor.Filter.Inverter_PT1;
         F_Single : Monitor.Filter.Inverter_PT1;
         S0       : constant Inverter_Sample := (AC_Power_W => 0.0, Valid => True, others => <>);
         S1       : constant Inverter_Sample := (AC_Power_W => 1000.0, Valid => True, others => <>);
         O_Multi  : Inverter_Sample;
         O_Single : Inverter_Sample;
      begin
         Monitor.Filter.Update (F_Multi, S0, 0, Tau_Ms => 2000, Filtered => O_Multi);
         Monitor.Filter.Update (F_Single, S0, 0, Tau_Ms => 2000, Filtered => O_Single);
         for K in 1 .. 10 loop
            Monitor.Filter.Update
              (F_Multi, S1, Integer_64 (K) * 200, Tau_Ms => 2000, Filtered => O_Multi);
         end loop;
         Monitor.Filter.Update (F_Single, S1, 2000, Tau_Ms => 2000, Filtered => O_Single);
         Assert (abs (O_Multi.AC_Power_W - O_Single.AC_Power_W) < 0.05,
                 "PT1 ZOH invariance: 10x200ms equals 1x2000ms");
      end;

      --  6. KSEM 3-phase filtering, raw energy counters, and Reset
      Monitor.Filter.Reset (K_F);
      Raw_K := (Total_Power_W => 0.0,
                Frequency_Hz  => 50.0,
                Total_Imp_Wh  => 10_000_000.0,
                Total_Exp_Wh  => 20_000_000.0,
                L1            => (Power_W => 0.0, Voltage_V => 230.0, Current_A => 0.0,
                                  VA => 0.0, VAR => 0.0, PF => 1.0),
                L2            => (Power_W => 0.0, Voltage_V => 230.0, Current_A => 0.0,
                                  VA => 0.0, VAR => 0.0, PF => 1.0),
                L3            => (Power_W => 0.0, Voltage_V => 230.0, Current_A => 0.0,
                                  VA => 0.0, VAR => 0.0, PF => 1.0),
                Valid         => True,
                others        => <>);
      Monitor.Filter.Update (K_F, Raw_K, 0, Tau_Ms => 2000, Filtered => Out_K);
      Raw_K.Total_Power_W := 1000.0;
      Raw_K.L1.Power_W    := 500.0;
      Raw_K.L1.VAR        := 100.0;
      Raw_K.L1.VA         := 509.9;
      Raw_K.Total_Imp_Wh  := 10_000_500.0;
      Raw_K.Total_Exp_Wh  := 20_000_250.0;
      Monitor.Filter.Update (K_F, Raw_K, 2000, Tau_Ms => 2000, Filtered => Out_K);
      Assert (abs (Out_K.L1.Power_W - 316.06) < 0.1
              and then abs (Out_K.L1.VAR - 63.21) < 0.1
              and then abs (Out_K.Total_Imp_Wh - 10_000_500.0) < 0.001
              and then abs (Out_K.Total_Exp_Wh - 20_000_250.0) < 0.001,
              "PT1 filters KSEM phase P/VAR while preserving energy counters raw");

      Monitor.Filter.Reset (K_F);
      Raw_K.Total_Power_W := -777.0;
      Monitor.Filter.Update (K_F, Raw_K, 5000, Tau_Ms => 2000, Filtered => Out_K);
      Assert (abs (Out_K.Total_Power_W - (-777.0)) < 0.001,
              "PT1 Reset clears state and snaps cleanly to next sample");

      --  7. High-frequency aliasing rejection: +/-1000 W square wave at 200 ms (2.5 Hz)
      Monitor.Filter.Reset (K_F);
      Raw_K := (Total_Power_W => 0.0, Valid => True, others => <>);
      Monitor.Filter.Update (K_F, Raw_K, 0, Tau_Ms => 2000, Filtered => Out_K);
      declare
         Peak_After_Settle : Float := 0.0;
      begin
         for K in 1 .. 100 loop
            if K mod 2 = 0 then
               Raw_K.Total_Power_W := 1000.0;
            else
               Raw_K.Total_Power_W := -1000.0;
            end if;
            Monitor.Filter.Update
              (K_F, Raw_K, Integer_64 (K) * 200, Tau_Ms => 2000, Filtered => Out_K);
            if K > 60 and then abs (Out_K.Total_Power_W) > Peak_After_Settle then
               Peak_After_Settle := abs (Out_K.Total_Power_W);
            end if;
         end loop;
         Assert (Peak_After_Settle < 60.0,
                 "PT1 attenuates 2.5 Hz square wave to < 60 W (> 24 dB)");
      end;

      --  8. Pre-PT1 raw window extrema survive decimation into permanent rollups
      declare
         W      : Monitor.Database.Writer_Handle;
         K_Win  : Monitor.Filter.KSEM_PT1;
         Raw_S  : KSEM_Sample;
         Filt_S : KSEM_Sample;
         T_Day  : constant Monitor.Time.Timestamp_Ms := 1_766_232_000_000;
      begin
         Cleanup_DB;
         Monitor.Database.Initialize_Schema (Tmp_DB);
         for Step in 0 .. 9 loop
            Raw_S :=
              (Ts_Ms         => T_Day + Integer_64 (Step) * 200,
               Total_Power_W => (if Step = 4 then 2600.0 else 500.0),
               Frequency_Hz  => (if Step = 4 then 50.16 else 50.00),
               L1            => (200.0, (if Step = 4 then 239.5 else 230.0), 1.0, 200.0, 0.0, 1.0),
               L2            => (150.0, 230.0, 1.0, 150.0, 0.0, 1.0),
               L3            => (150.0, 230.0, 1.0, 150.0, 0.0, 1.0),
               Valid         => True,
               others        => <>);
            Monitor.Filter.Update (K_Win, Raw_S, Integer_64 (Step) * 200, 2000, Filt_S);
         end loop;
         Monitor.Filter.Attach_And_Reset_Window (K_Win, Filt_S);
         Assert (Filt_S.Total_Power_W < 1000.0 and then Filt_S.Has_Raw_Extrema
                 and then abs (Filt_S.Raw_Max_Grid_W - 2600.0) < 0.1
                 and then abs (Filt_S.Raw_V_Max_V - 239.5) < 0.1
                 and then abs (Filt_S.Raw_F_Max_Hz - 50.16) < 0.001,
                 "PT1 smooths short spike while window preserves raw extrema");

         Monitor.Database.Open_Writer (W, Tmp_DB);
         Monitor.Database.Flush_Batch (W, [1 .. 0 => <>], [1 => Filt_S]);
         Monitor.Database.Close_Writer (W);

         declare
            Res : constant Ada_JSON.Read_Result := Ada_JSON.Read
              (To_String (Monitor.Database.Query_Energy_Summary_JSON (Tmp_DB, 30, "day")));
            Ds  : constant Ada_JSON.JSON_Array := Ada_JSON.Get (Res.Value, "days");
            D0  : constant Ada_JSON.JSON_Value := Ada_JSON.Get (Ds, 1);
         begin
            Assert (abs (Long_Float'(Ada_JSON.Get (D0, "peak_load_w")) - 2600.0) < 0.5
                    and then abs (Long_Float'(Ada_JSON.Get (D0, "voltage_max_v")) - 239.5) < 0.1
                    and then abs (Long_Float'(Ada_JSON.Get (D0, "freq_max_hz")) - 50.16) < 0.001,
                    "daily_summary stores undamped raw window peak load, voltage, and frequency");
         end;

         --  Next window resets cleanly (does not carry over previous spike)
         Raw_S := (Ts_Ms         => T_Day + 2_200,
                   Total_Power_W => 400.0,
                   Frequency_Hz  => 50.01,
                   L1            => (200.0, 230.2, 1.0, 200.0, 0.0, 1.0),
                   L2            => (100.0, 230.0, 1.0, 100.0, 0.0, 1.0),
                   L3            => (100.0, 229.9, 1.0, 100.0, 0.0, 1.0),
                   Valid         => True,
                   others        => <>);
         Monitor.Filter.Update (K_Win, Raw_S, 2_200, 2000, Filt_S);
         Monitor.Filter.Attach_And_Reset_Window (K_Win, Filt_S);
         Assert (abs (Filt_S.Raw_Max_Grid_W - 400.0) < 0.1,
                 "Window extrema accumulator resets cleanly after persist");
         Cleanup_DB;
      end;
   end Test_PT1_Filter;

   procedure Test_Clock_Jump_And_Migration is
      W       : Monitor.Database.Writer_Handle;
      Base_Ts : constant Monitor.Time.Timestamp_Ms := Monitor.Time.Now_Ms - 20_000;
      Inv_B   : Inverter_Sample_Array (1 .. 3);
      KSEM_B  : KSEM_Sample_Array (1 .. 3);
   begin
      Put_Line ("--- Clock-Jump, FIFO Eviction & v1->v2 Migration Tests ---");

      --  1. Duplicate timestamps and backwards clock jump must never overwrite rows
      Cleanup_DB;
      Monitor.Database.Initialize_Schema (Tmp_DB);
      Monitor.Database.Open_Writer (W, Tmp_DB);

      declare
         Ts_Arr : constant array (1 .. 3) of Monitor.Time.Timestamp_Ms :=
           [Base_Ts, Base_Ts, Base_Ts - 3_600_000];
      begin
         for I in 1 .. 3 loop
            Inv_B (I) :=
              (Ts_Ms        => Ts_Arr (I),
               AC_Power_W   => Float (I) * 100.0,
               DC_Power_W   => Float (I) * 110.0,
               MPPT_Count   => 2,
               MPPT_Strings =>
                 [1 => (1, 500.0, 1.0, Float (I) * 50.0, 4, True),
                  2 => (2, 480.0, 1.0, Float (I) * 55.0, 4, True),
                  others => <>],
               Valid        => True,
               others       => <>);
            KSEM_B (I) :=
              (Ts_Ms         => Ts_Arr (I),
               Total_Power_W => Float (I) * 25.0,
               Valid         => True,
               others        => <>);
         end loop;
      end;

      Monitor.Database.Flush_Batch (W, Inv_B, KSEM_B);
      declare
         S : constant DB_Stats := Monitor.Database.Get_DB_Stats (Tmp_DB);
      begin
         Assert (S.Inverter_Rows = 3 and then S.KSEM_Rows = 3 and then S.MPPT_Rows = 6,
                 "Duplicate & backwards ts_ms preserved without overwrite (3/3/6)");
      end;
      Monitor.Database.Close_Writer (W);
      Cleanup_DB;

      --  2. FIFO eviction by surrogate id evicts bogus future timestamp inserted first
      Monitor.Database.Initialize_Schema (Tmp_DB);
      Monitor.Database.Open_Writer (W, Tmp_DB);

      declare
         Ten_Years_Ms : constant Integer_64 := 315_360_000_000;
         Future_Inv   : constant Inverter_Sample_Array (1 .. 1) :=
           [1 => (Ts_Ms        => Base_Ts + Ten_Years_Ms,
                  AC_Power_W   => 999.0,
                  MPPT_Count   => 2,
                  MPPT_Strings =>
                    [1 => (1, 500.0, 1.0, 500.0, 4, True),
                     2 => (2, 480.0, 1.0, 480.0, 4, True),
                     others => <>],
                  Valid        => True,
                  others       => <>)];
         Future_KSEM  : constant KSEM_Sample_Array (1 .. 1) :=
           [1 => (Ts_Ms => Base_Ts + Ten_Years_Ms, Total_Power_W => 999.0,
                  Valid => True, others => <>)];
         Norm_Inv     : Inverter_Sample_Array (1 .. 5);
         Norm_KSEM    : KSEM_Sample_Array (1 .. 5);
      begin
         Monitor.Database.Flush_Batch (W, Future_Inv, Future_KSEM);
         for I in 1 .. 5 loop
            Norm_Inv (I) :=
              (Ts_Ms        => Base_Ts + Integer_64 (I) * 1000,
               AC_Power_W   => Float (I) * 100.0,
               MPPT_Count   => 2,
               MPPT_Strings =>
                 [1 => (1, 500.0, 1.0, 100.0, 4, True),
                  2 => (2, 480.0, 1.0, 120.0, 4, True),
                  others => <>],
               Valid        => True,
               others       => <>);
            Norm_KSEM (I) :=
              (Ts_Ms         => Base_Ts + Integer_64 (I) * 1000,
               Total_Power_W => Float (I) * 50.0,
               Valid         => True,
               others        => <>);
         end loop;
         Monitor.Database.Flush_Batch (W, Norm_Inv, Norm_KSEM);
      end;

      Monitor.Database.Enforce_Max_Samples (W, Max_Samples => 5);
      declare
         S : constant DB_Stats := Monitor.Database.Get_DB_Stats (Tmp_DB);
      begin
         Assert (S.Inverter_Rows = 5 and then S.KSEM_Rows = 5 and then S.MPPT_Rows = 10,
                 "FIFO eviction kept 5/5/10 rows");
         Assert (S.Latest_Ms = Base_Ts + 5000,
                 "FIFO eviction dropped oldest-inserted bogus future row");
      end;
      Monitor.Database.Close_Writer (W);
      Cleanup_DB;

      --  3. Automatic in-place migration from schema v1 to v2
      declare
         Raw_DB : Ada_Sqlite_Thin.DB_Descriptor := null;
      begin
         Ada_Sqlite_Thin.Open (Raw_DB, Tmp_DB, Busy_Timeout => 5000);
         Ada_Sqlite_Thin.Exec (Raw_DB,
           "CREATE TABLE devices (role TEXT PRIMARY KEY,host TEXT,port INTEGER,unit_id INTEGER," &
           "manufacturer TEXT,model TEXT,serial TEXT,firmware TEXT,models_csv TEXT,updated_ms INTEGER);");
         Ada_Sqlite_Thin.Exec (Raw_DB,
           "CREATE TABLE inverter_samples (ts_ms INTEGER PRIMARY KEY,ac_power_w REAL,ac_voltage_l1 REAL," &
           "ac_voltage_l2 REAL,ac_voltage_l3 REAL,ac_current_a REAL,ac_freq_hz REAL,ac_va REAL,ac_var REAL," &
           "ac_pf REAL,ac_energy_wh REAL,dc_power_w REAL,dc_voltage_v REAL,dc_current_a REAL,cabinet_temp_c REAL," &
           "heatsink_temp_c REAL,op_state INTEGER,bat_soc_pct REAL,bat_power_w REAL,bat_voltage_v REAL," &
           "bat_current_a REAL,bat_soh_pct REAL,bat_cycles INTEGER,bat_cell_v_min REAL,bat_cell_v_max REAL," &
           "bat_status INTEGER,bat_alarm INTEGER,rtt_ms REAL);");
         Ada_Sqlite_Thin.Exec (Raw_DB,
           "CREATE TABLE mppt_samples (ts_ms INTEGER NOT NULL,string_id INTEGER NOT NULL,voltage_v REAL," &
           "current_a REAL,power_w REAL,state INTEGER,PRIMARY KEY (ts_ms, string_id)) WITHOUT ROWID;");
         Ada_Sqlite_Thin.Exec (Raw_DB,
           "CREATE TABLE ksem_samples (ts_ms INTEGER PRIMARY KEY,total_power_w REAL,voltage_ln_v REAL," &
           "voltage_ll_v REAL,total_current_a REAL,freq_hz REAL,total_va REAL,total_var REAL,total_pf REAL," &
           "total_exp_wh REAL,total_imp_wh REAL,l1_power_w REAL,l2_power_w REAL,l3_power_w REAL," &
           "l1_voltage_v REAL,l2_voltage_v REAL,l3_voltage_v REAL,l1_current_a REAL,l2_current_a REAL," &
           "l3_current_a REAL,l1_pf REAL,l2_pf REAL,l3_pf REAL,rtt_ms REAL);");

         for I in 1 .. 3 loop
            declare
               T_Img : constant String :=
                 Ada.Strings.Fixed.Trim
                   (Integer_64'Image (Base_Ts + Integer_64 (I) * 1000), Ada.Strings.Both);
            begin
               Ada_Sqlite_Thin.Exec (Raw_DB,
                 "INSERT INTO inverter_samples (ts_ms,ac_power_w,dc_power_w) VALUES (" & T_Img & ",100,110);");
               Ada_Sqlite_Thin.Exec (Raw_DB,
                 "INSERT INTO mppt_samples (ts_ms,string_id,voltage_v,current_a,power_w,state) VALUES (" &
                 T_Img & ",1,500,1,500,4);");
               Ada_Sqlite_Thin.Exec (Raw_DB,
                 "INSERT INTO mppt_samples (ts_ms,string_id,voltage_v,current_a,power_w,state) VALUES (" &
                 T_Img & ",2,480,1,480,4);");
               Ada_Sqlite_Thin.Exec (Raw_DB,
                 "INSERT INTO ksem_samples (ts_ms,total_power_w) VALUES (" & T_Img & ",250);");
            end;
         end loop;
         Ada_Sqlite_Thin.Exec (Raw_DB, "PRAGMA user_version = 1;");
         Ada_Sqlite_Thin.Close (Raw_DB);

         Monitor.Database.Initialize_Schema (Tmp_DB);

         Ada_Sqlite_Thin.Open (Raw_DB, Tmp_DB, Busy_Timeout => 5000);
         Assert (Ada_Sqlite_Thin.Get_Schema_User_Version (Raw_DB) = "4",
                 "Migration updated PRAGMA user_version to 4");
         Ada_Sqlite_Thin.Close (Raw_DB);

         declare
            S : constant DB_Stats := Monitor.Database.Get_DB_Stats (Tmp_DB);
         begin
            Assert (S.Inverter_Rows = 3 and then S.KSEM_Rows = 3 and then S.MPPT_Rows = 6,
                    "Migration preserved all v1 rows (3/3/6)");
         end;

         --  Inserting a duplicate ts_ms after migration appends cleanly (4/4/8)
         Monitor.Database.Open_Writer (W, Tmp_DB);
         declare
            Dup_I : constant Inverter_Sample_Array (1 .. 1) :=
              [1 => (Ts_Ms        => Base_Ts + 1000,
                     AC_Power_W   => 321.0,
                     MPPT_Count   => 2,
                     MPPT_Strings =>
                       [1 => (1, 510.0, 1.0, 510.0, 4, True),
                        2 => (2, 490.0, 1.0, 490.0, 4, True),
                        others => <>],
                     Valid        => True,
                     others       => <>)];
            Dup_K : constant KSEM_Sample_Array (1 .. 1) :=
              [1 => (Ts_Ms => Base_Ts + 1000, Total_Power_W => 321.0,
                     Valid => True, others => <>)];
         begin
            Monitor.Database.Flush_Batch (W, Dup_I, Dup_K);
         end;
         Monitor.Database.Close_Writer (W);

         declare
            S : constant DB_Stats := Monitor.Database.Get_DB_Stats (Tmp_DB);
         begin
            Assert (S.Inverter_Rows = 4 and then S.KSEM_Rows = 4 and then S.MPPT_Rows = 8,
                    "Post-migration duplicate ts_ms appends cleanly (4/4/8)");
         end;
      end;

      Cleanup_DB;
   end Test_Clock_Jump_And_Migration;

   procedure Test_Event_Recorder is
      KR     : Monitor.Events.KSEM_Recorder;
      IR     : Monitor.Events.Inverter_Recorder;
      Thr    : Event_Thresholds;
      Buf    : Event_Record_Array (1 .. Monitor.Events.Max_Emit_Per_Update);
      Cnt    : Natural;
      Base_T : constant Monitor.Time.Timestamp_Ms := Monitor.Time.Now_Ms - 60_000;
      K      : KSEM_Sample;
      Inv    : Inverter_Sample;
      W      : Monitor.Database.Writer_Handle;
      Trace_Ev_UID : Unbounded_String;
   begin
      Put_Line ("--- Raw Event Recorder & Trace Persistence Tests ---");
      Cleanup_DB;
      Monitor.Database.Initialize_Schema (Tmp_DB);
      Monitor.Database.Open_Writer (W, Tmp_DB);

      Monitor.Events.Init (KR, Thr, Post_Points => 2);
      Monitor.Events.Init (IR, Thr, Monitor_Grid => False, Post_Points => 2);

      --  1. Nominal samples produce zero events (build pre-trigger ring)
      for I in 1 .. 5 loop
         K := (Ts_Ms        => Base_T + Integer_64 (I) * 200,
               Frequency_Hz => 50.00,
               L1           => (Voltage_V => 230.0, others => <>),
               L2           => (Voltage_V => 230.0, others => <>),
               L3           => (Voltage_V => 230.0, others => <>),
               Valid        => True,
               others       => <>);
         Monitor.Events.Process_KSEM (KR, K, Integer_64 (I) * 200, Buf, Cnt);
         Assert (Cnt = 0 or else I /= 5, "Nominal KSEM sample emits no events");
      end loop;

      --  2. Over-voltage trigger (> 253 V) -> warning, then hysteresis holds at 252 V
      K.Ts_Ms        := Base_T + 1200;
      K.L1.Voltage_V := 254.0;
      Monitor.Events.Process_KSEM (KR, K, 1200, Buf, Cnt);
      Assert (Cnt >= 1 and then To_String (Buf (1).Event_Type) = "over_voltage"
              and then To_String (Buf (1).Channel) = "L1"
              and then To_String (Buf (1).Severity) = "warning"
              and then Buf (1).Active,
              "Over-voltage > 253 V triggers active L1 warning");
      Trace_Ev_UID := Buf (1).Event_UID;
      Monitor.Database.Upsert_Events (W, Buf (1 .. Cnt));

      --  Inside hysteresis band (252 V > 251 V clear limit): must stay active
      K.Ts_Ms        := Base_T + 1400;
      K.L1.Voltage_V := 252.0;
      Monitor.Events.Process_KSEM (KR, K, 1400, Buf, Cnt);
      Assert (Monitor.Events.Active_Count (KR) >= 1,
              "Hysteresis keeps L1 over-voltage active at 252 V");

      --  Escalate to critical (>= 264.5 V)
      K.Ts_Ms        := Base_T + 1600;
      K.L1.Voltage_V := 265.0;
      Monitor.Events.Process_KSEM (KR, K, 1600, Buf, Cnt);
      Assert (Cnt >= 1 and then To_String (Buf (1).Severity) = "critical",
              "Over-voltage >= 264.5 V escalates to critical");
      Monitor.Database.Upsert_Events (W, Buf (1 .. Cnt));

      --  Clear below 251 V + 2 post-trigger samples finalize trace_json
      K.Ts_Ms        := Base_T + 1800;
      K.L1.Voltage_V := 249.0;
      Monitor.Events.Process_KSEM (KR, K, 1800, Buf, Cnt);
      Monitor.Database.Upsert_Events (W, Buf (1 .. Cnt));

      K.Ts_Ms        := Base_T + 2000;
      K.L1.Voltage_V := 230.0;
      Monitor.Events.Process_KSEM (KR, K, 2000, Buf, Cnt);
      Monitor.Database.Upsert_Events (W, Buf (1 .. Cnt));

      K.Ts_Ms        := Base_T + 2200;
      K.L1.Voltage_V := 230.0;
      Monitor.Events.Process_KSEM (KR, K, 2200, Buf, Cnt);
      declare
         Found_Trace : Boolean := False;
      begin
         for I in 1 .. Cnt loop
            if Buf (I).Event_UID = Trace_Ev_UID
              and then Length (Buf (I).Trace_JSON) > 10
              and then not Buf (I).Active
            then
               Found_Trace := True;
            end if;
         end loop;
         Assert (Found_Trace, "Over-voltage emits finalized pre/during/post trace_json");
         Monitor.Database.Upsert_Events (W, Buf (1 .. Cnt));
      end;

      --  3. Under-frequency detection (note: voltage_unbalance trace may also finalize on same tick)
      K.Ts_Ms        := Base_T + 2400;
      K.Frequency_Hz := 49.70;
      K.L1.Voltage_V := 230.0;
      Monitor.Events.Process_KSEM (KR, K, 2400, Buf, Cnt);
      declare
         Found_UF : Boolean := False;
      begin
         for I in 1 .. Cnt loop
            if To_String (Buf (I).Event_Type) = "under_frequency" then
               Found_UF := True;
            end if;
         end loop;
         Assert (Found_UF, "Frequency 49.70 Hz triggers under_frequency");
      end;
      Monitor.Database.Upsert_Events (W, Buf (1 .. Cnt));

      --  5. Demo waveform capture (10 pre + trigger + 10 active + 15 post)
      Monitor.Events.Trigger_Demo (KR, Duration_Ticks => 10);
      declare
         Saw_Demo_Open  : Boolean := False;
         Saw_Demo_Trace : Boolean := False;
         Demo_Len       : Natural := 0;
      begin
         for Step in 1 .. 35 loop
            K.Ts_Ms        := Base_T + 3_000 + Integer_64 (Step) * 200;
            K.L1.Voltage_V := 230.0 + Float (Step mod 5) * 0.2;
            Monitor.Events.Process_KSEM (KR, K, 3_000 + Integer_64 (Step) * 200, Buf, Cnt);
            for I in 1 .. Cnt loop
               if To_String (Buf (I).Event_Type) = "demo_capture" then
                  if Buf (I).Active then
                     Saw_Demo_Open := True;
                  elsif Length (Buf (I).Trace_JSON) > 10 then
                     Saw_Demo_Trace := True;
                     declare
                        TR : constant Ada_JSON.Read_Result :=
                          Ada_JSON.Read (Buf (I).Trace_JSON);
                     begin
                        if TR.Success then
                           Demo_Len := Ada_JSON.Length (Ada_JSON.Get (TR.Value));
                        end if;
                     end;
                  end if;
               end if;
            end loop;
            if Cnt > 0 then
               Monitor.Database.Upsert_Events (W, Buf (1 .. Cnt));
            end if;
         end loop;
         --  Test_Event_Recorder initializes KR with Post_Points => 2, and ~12 pre-trigger
         --  samples are buffered so far -> expect >= 20 points (12 pre + 10 active + 2 post = 24).
         Assert (Saw_Demo_Open and then Saw_Demo_Trace and then Demo_Len >= 20,
                 "Demo waveform capture emits pre/during/post trace (>= 20 pts, got"
                 & Demo_Len'Image & ")");
      end;

      declare
         Synth : constant Event_Record :=
           Monitor.Events.Make_Synthetic_Demo_Event (Base_T + 20_000);
      begin
         Assert (To_String (Synth.Event_Type) = "demo_capture"
                 and then Length (Synth.Trace_JSON) > 50,
                 "Synthetic demo waveform fallback returns populated trace_json");
      end;

      --  4. Inverter over-temp, fault & battery alarm
      Inv := (Ts_Ms          => Base_T + 3000,
              Cabinet_Temp_C => 75.0,
              Heatsink_Temp_C => 50.0,
              Op_State       => 7,
              Has_Storage    => True,
              Bat_Alarm      => True,
              Valid          => True,
              others         => <>);
      Monitor.Events.Process_Inverter (IR, Inv, 3000, Buf, Cnt);
      Assert (Cnt = 3, "Inverter over_temp + fault + battery_alarm emit 3 events");
      Monitor.Database.Upsert_Events (W, Buf (1 .. Cnt));

      --  4b. SunSpec hardware event bitfields (Models 103, 160, 802, 203)
      Inv := (Ts_Ms          => Base_T + 3500,
              Cabinet_Temp_C => 40.0,
              Heatsink_Temp_C => 40.0,
              Op_State       => 4,
              Has_Storage    => True,
              Inv_Events_1   => 16#0000_0010#,
              MPPT_Events    => 16#0000_0002#,
              Bat_Events_1   => 16#0000_0008#,
              Valid          => True,
              others         => <>);
      Monitor.Events.Process_Inverter (IR, Inv, 3500, Buf, Cnt);
      declare
         Saw_Inv_SF  : Boolean := False;
         Saw_MPPT_SF : Boolean := False;
         Saw_Bat_SF  : Boolean := False;
      begin
         for I in 1 .. Cnt loop
            if To_String (Buf (I).Event_Type) = "sunspec_inverter_event"
              and then To_String (Buf (I).Channel) = "grid_disconnect"
            then
               Saw_Inv_SF := True;
            elsif To_String (Buf (I).Event_Type) = "sunspec_mppt_event"
              and then To_String (Buf (I).Channel) = "input_over_voltage"
            then
               Saw_MPPT_SF := True;
            elsif To_String (Buf (I).Event_Type) = "battery_alarm"
              and then To_String (Buf (I).Channel) = "under_voltage"
            then
               Saw_Bat_SF := True;
            end if;
         end loop;
         Assert (Saw_Inv_SF and then Saw_MPPT_SF and then Saw_Bat_SF,
                 "SunSpec 103/160/802 bitfields decode to named channels");
      end;

      Inv.Inv_Events_1 := 0;
      Inv.MPPT_Events  := 0;
      Inv.Bat_Events_1 := 0;
      Inv.Ts_Ms        := Base_T + 4000;
      Monitor.Events.Process_Inverter (IR, Inv, 4000, Buf, Cnt);
      Assert (Cnt >= 3, "Clearing SunSpec 103/160/802 bitfields closes events");

      K.Ts_Ms        := Base_T + 4200;
      K.L1.Voltage_V := 230.0;
      K.Meter_Events := 16#0000_0040#;
      Monitor.Events.Process_KSEM (KR, K, 4200, Buf, Cnt);
      declare
         Saw_KSEM_SF : Boolean := False;
      begin
         for I in 1 .. Cnt loop
            if To_String (Buf (I).Event_Type) = "sunspec_meter_event"
              and then To_String (Buf (I).Channel) = "over_voltage"
            then
               Saw_KSEM_SF := True;
            end if;
         end loop;
         Assert (Saw_KSEM_SF, "SunSpec 203 meter event bitfield decodes over_voltage");
      end;

      Monitor.Database.Close_Writer (W);

      --  5. Verify SQLite JSON queries, trace endpoint, CSV export, and FIFO eviction
      declare
         Ev_Res : constant Ada_JSON.Read_Result :=
           Ada_JSON.Read (Monitor.Database.Query_Events_JSON (Tmp_DB, Base_T, Base_T + 10_000));
         CSV    : constant String :=
           To_String (Monitor.Database.Export_CSV
                        (Tmp_DB, Monitor.Database.Table_Events, Base_T, Base_T + 10_000));
         Stats  : constant DB_Stats := Monitor.Database.Get_DB_Stats (Tmp_DB);
      begin
         Assert (Ev_Res.Success, "Query_Events_JSON parses with Ada_JSON");
         Assert (Stats.Event_Rows >= 5, "DB stats report >= 5 recorded events");
         declare
            Arr : constant Ada_JSON.JSON_Array := Ada_JSON.Get (Ev_Res.Value, "events");
            Found_Id : Integer_64 := 0;
         begin
            for I in 1 .. Ada_JSON.Length (Arr) loop
               declare
                  Item : constant Ada_JSON.JSON_Value := Ada_JSON.Get (Arr, I);
               begin
                  if String'(Ada_JSON.Get (Item, "event_uid")) = To_String (Trace_Ev_UID) then
                     Found_Id := Integer_64 (Ada_JSON.Int_64'(Ada_JSON.Get (Item, "id")));
                     Assert (Boolean'(Ada_JSON.Get (Item, "has_trace")),
                             "Query_Events_JSON reports has_trace = true");
                  end if;
               end;
            end loop;
            Assert (Found_Id > 0, "Found persisted over_voltage event id");
            declare
               Tr_Res : constant Ada_JSON.Read_Result :=
                 Ada_JSON.Read (Monitor.Database.Query_Event_Trace_JSON (Tmp_DB, Found_Id));
               Tr_Arr : constant Ada_JSON.JSON_Array := Ada_JSON.Get (Tr_Res.Value, "trace");
            begin
               Assert (Tr_Res.Success and then Ada_JSON.Length (Tr_Arr) >= 8,
                       "Event trace contains pre-, during-, and post-trigger points");
            end;
         end;
         Assert (Contains (CSV, "event_type") and then Contains (CSV, "over_voltage"),
                 "Events CSV export contains header and over_voltage row");
      end;

      --  FIFO Enforce_Max_Events keeps only newest 2 rows
      Monitor.Database.Open_Writer (W, Tmp_DB);
      Monitor.Database.Enforce_Max_Events (W, Max_Events => 2);
      Monitor.Database.Close_Writer (W);
      Assert (Monitor.Database.Get_DB_Stats (Tmp_DB).Event_Rows = 2,
              "Enforce_Max_Events trims events table FIFO to 2");

      Cleanup_DB;
   end Test_Event_Recorder;

   procedure Test_Grid_Quality is
      W       : Monitor.Database.Writer_Handle;
      Base_Ts : constant Monitor.Time.Timestamp_Ms := 1_700_000_400_000;
      --  25 buckets x 10s = 250s baseline inside first 10-min window,
      --  then 3P balanced step (+10A, -0.70V -> R_L = 70 mOhm),
      --  then 1P L1 step (+10A, -1.10V -> R_L+N = 110 mOhm, R_N = 40 mOhm)
      --  spanning into a second 10-min window.
      Batch   : KSEM_Sample_Array (1 .. 70);
      Ts      : Monitor.Time.Timestamp_Ms;
      I1, I2, I3 : Float;
      V1, V2, V3 : Float;
      JSON_S  : Unbounded_String;
   begin
      Put_Line ("--- EN 50160 Power Quality & Grid Impedance Tests ---");
      Cleanup_DB;
      Monitor.Database.Initialize_Schema (Tmp_DB);

      for K in Batch'Range loop
         --  Buckets 1..15 in window 1, then jump 400s for second 10-min window on later samples
         if K <= 40 then
            Ts := Base_Ts + Integer_64 (K - 1) * 10_000;
         else
            Ts := Base_Ts + 600_000 + Integer_64 (K - 41) * 10_000;
         end if;

         --  Default steady state
         I1 := 2.0; I2 := 1.0; I3 := 0.5;
         V1 := 230.0; V2 := 230.0; V3 := 230.0;

         if K in 10 .. 20 then
            --  3-phase balanced step: +10 A on all phases, -0.70 V -> 70 mOhm
            I1 := 12.0; I2 := 11.0; I3 := 10.5;
            V1 := 229.30; V2 := 229.30; V3 := 229.30;
         elsif K in 30 .. 40 then
            --  1-phase L1 step: +10 A on L1 only, -1.10 V -> 110 mOhm
            I1 := 12.0; I2 := 1.0; I3 := 0.5;
            V1 := 228.90; V2 := 230.15; V3 := 230.10;
         elsif K >= 41 then
            --  Second 10-min window steady load (L1 dominant)
            I1 := 3.0; I2 := 1.0; I3 := 0.5;
         end if;

         Batch (K) :=
           (Ts_Ms           => Ts,
            Total_Power_W   => (I1 * V1) + (I2 * V2) + (I3 * V3),
            Frequency_Hz    => 50.00 + (if K mod 2 = 0 then 0.01 else -0.01),
            L1              => (Power_W => I1 * V1, Voltage_V => V1, Current_A => I1,
                                VA => I1 * V1, VAR => 0.0, PF => 1.0),
            L2              => (Power_W => I2 * V2, Voltage_V => V2, Current_A => I2,
                                VA => I2 * V2, VAR => 0.0, PF => 1.0),
            L3              => (Power_W => I3 * V3, Voltage_V => V3, Current_A => I3,
                                VA => I3 * V3, VAR => 0.0, PF => 1.0),
            Valid           => True,
            others          => <>);
      end loop;

      Monitor.Database.Open_Writer (W, Tmp_DB);
      Monitor.Database.Flush_Batch (W, [1 .. 0 => <>], Batch);
      Monitor.Database.Close_Writer (W);

      JSON_S := Monitor.Database.Query_Grid_Quality_JSON
        (Tmp_DB, Base_Ts - 10_000, Base_Ts + 1_200_000);
      declare
         Res : constant Ada_JSON.Read_Result := Ada_JSON.Read (JSON_S);
      begin
         Assert (Res.Success, "Grid quality JSON parses with Ada_JSON");
         declare
            EN   : constant Ada_JSON.JSON_Value := Ada_JSON.Get (Res.Value, "en50160");
            Imp  : constant Ada_JSON.JSON_Value := Ada_JSON.Get (Res.Value, "impedance");
            Asym : constant Ada_JSON.JSON_Value := Ada_JSON.Get (Res.Value, "phase_asymmetry");
            TL   : constant Ada_JSON.JSON_Array := Ada_JSON.Get (Res.Value, "timeline");
            RL   : constant Float := Float (Long_Float'(Ada_JSON.Get (Imp, "r_l_mohm")));
            RLN  : constant Float := Float (Long_Float'(Ada_JSON.Get (Imp, "r_ln_mohm")));
            RN   : constant Float := Float (Long_Float'(Ada_JSON.Get (Imp, "r_n_mohm")));
            L1_S : constant Float := Float (Long_Float'(Ada_JSON.Get (Asym, "l1_share_pct")));
            L2_S : constant Float := Float (Long_Float'(Ada_JSON.Get (Asym, "l2_share_pct")));
         begin
            Assert (Boolean'(Ada_JSON.Get (EN, "compliant")),
                    "EN 50160 compliant on nominal synthetic dataset");
            Assert (Integer (Ada_JSON.Int_64'(Ada_JSON.Get (EN, "buckets_10m_count"))) >= 2,
                    "EN 50160 reports >= 2 ten-minute windows");
            Assert (Integer (Ada_JSON.Int_64'(Ada_JSON.Get (EN, "buckets_10s_count"))) >= 10,
                    "EN 50160 reports >= 10 ten-second buckets");
            Assert (Integer'(Ada_JSON.Get (Imp, "steps_3p")) >= 1
                    and then RL >= 65.0 and then RL <= 75.0,
                    "3-phase load step yields R_L near 70 mOhm (got" & RL'Image & ")");
            Assert (Integer'(Ada_JSON.Get (Imp, "steps_1p")) >= 1
                    and then RLN >= 105.0 and then RLN <= 115.0,
                    "1-phase load step yields R_L+N near 110 mOhm (got" & RLN'Image & ")");
            Assert (RN >= 35.0 and then RN <= 45.0,
                    "Derived R_N near 40 mOhm (got" & RN'Image & ")");
            Assert (L1_S > L2_S,
                    "Phase asymmetry identifies L1 share > L2 share");
            Assert (Ada_JSON.Length (TL) >= 2,
                    "Grid quality timeline contains >= 2 points");
         end;
      end;
      Cleanup_DB;
   exception
      when others =>
         Cleanup_DB;
         raise;
   end Test_Grid_Quality;

   procedure Test_Simulator_End_To_End is
      Inv_Port  : constant Natural := 21502;
      KSEM_Port : constant Natural := 20502;
      Inv_Info  : Monitor.Modbus_Kostal.Discovery_Info;
      Inv_S     : Inverter_Sample;
      Inv_OK    : Boolean;
      Inv_St    : Ada_Modbus.Status;
      K_Info    : Monitor.Modbus_KSEM.Discovery_Info;
      K_S       : KSEM_Sample;
      K_OK      : Boolean;
      K_St      : Ada_Modbus.Status;
      W         : Monitor.Database.Writer_Handle;
   begin
      Put_Line ("--- End-to-End SunSpec Simulator Tests ---");
      Cleanup_DB;
      Monitor.Database.Initialize_Schema (Tmp_DB);

      Monitor.Simulator.Start
        (Inv_Port  => Inv_Port,
         Inv_Unit  => 71,
         KSEM_Port => KSEM_Port,
         KSEM_Unit => 1);
      delay 0.35;

      declare
         Bad_S : Inverter_Sample :=
           (Op_State   => 1,
            AC_Power_W => 0.0,
            AC_VA      => 0.0,
            AC_VAR     => 27_041.0,
            Valid      => True,
            others     => <>);
         Good_Day : Inverter_Sample :=
           (Op_State   => 4,
            AC_Power_W => 685.0,
            AC_VA      => 746.0,
            AC_VAR     => 377.0,
            Valid      => True,
            others     => <>);
         Good_Standby : Inverter_Sample :=
           (Op_State   => 1,
            AC_Power_W => 0.0,
            AC_VA      => 19.0,
            AC_VAR     => 19.0,
            Valid      => True,
            others     => <>);
      begin
         Monitor.Modbus_Kostal.Sanitize_Sample (Bad_S);
         Assert (Bad_S.AC_VAR = 0.0,
                 "Sanitize_Sample clamps bogus OFF-state 27041 var to 0");
         Monitor.Modbus_Kostal.Sanitize_Sample (Good_Day);
         Assert (abs (Good_Day.AC_VAR - 377.0) < 0.001,
                 "Sanitize_Sample preserves valid daytime reactive power");
         Monitor.Modbus_Kostal.Sanitize_Sample (Good_Standby);
         Assert (abs (Good_Standby.AC_VAR - 19.0) < 0.001,
                 "Sanitize_Sample preserves valid small standby reactive power");
      end;

      Monitor.Modbus_Kostal.Run_Poll_Once_Test
        ("127.0.0.1", Inv_Port, 71, Inv_Info, Inv_S, Inv_OK, Inv_St);
      Assert (Inv_OK, "Kostal poll succeeded (" & Inv_St'Image & ")");
      Assert (To_String (Inv_Info.Meta.Manufacturer) = "KOSTAL",
              "Kostal manufacturer is KOSTAL");
      Assert (To_String (Inv_Info.Meta.Model) = "PLENTICORE plus 10",
              "Kostal model is PLENTICORE plus 10");
      Assert (Inv_S.AC_Power_W > 100.0, "Kostal AC power > 100 W");
      Assert (Inv_S.DC_Power_W > 100.0, "Kostal DC power > 100 W");
      Assert (Inv_S.MPPT_Count = 3, "Kostal discovered 3 MPPT strings");
      Assert (Inv_S.MPPT_Strings (1).Valid and then Inv_S.MPPT_Strings (1).Power_W > 100.0,
              "MPPT string 1 valid and > 100 W");
      Assert (Inv_S.Has_Storage and then Inv_S.Bat_SOC_Pct > 10.0,
              "Battery SOC decoded (> 10%)");
      Assert (Inv_S.Bat_Power_W >= 0.0,
              "Model 802 negative charging power normalized to positive");
      Assert (Inv_S.Bat_Cell_V_Max > 3.0 and then Inv_S.Bat_Cell_V_Min > 3.0,
              "Battery cell voltages decoded");

      Monitor.Modbus_KSEM.Run_Poll_Once_Test
        ("127.0.0.1", KSEM_Port, 1, K_Info, K_S, K_OK, K_St);
      Assert (K_OK, "KSEM poll succeeded (" & K_St'Image & ")");
      Assert (To_String (K_Info.Meta.Model) = "KSEM G2",
              "KSEM model is KSEM G2");
      Assert (K_S.Frequency_Hz > 49.0 and then K_S.Frequency_Hz < 51.0,
              "KSEM frequency near 50 Hz");
      Assert (K_S.L1.Voltage_V > 200.0 and then K_S.L2.Voltage_V > 200.0
              and then K_S.L3.Voltage_V > 200.0,
              "KSEM 3-phase voltages near 230 V");
      Assert (K_S.Total_Imp_Wh > 1_000_000.0 and then K_S.Total_Exp_Wh > 1_000_000.0,
              "KSEM energy counters decoded");

      Monitor.Database.Open_Writer (W, Tmp_DB);
      Monitor.Database.Upsert_Device (W, Inv_Info.Meta);
      Monitor.Database.Upsert_Device (W, K_Info.Meta);
      Monitor.Database.Flush_Batch (W, [1 => Inv_S], [1 => K_S]);
      Monitor.Database.Close_Writer (W);

      declare
         D    : constant Derived_Metrics := Compute_Derived (Inv_S, K_S);
         S    : constant DB_Stats := Monitor.Database.Get_DB_Stats (Tmp_DB);
         Snap : Live_Snapshot;
      begin
         Assert (D.PV_Power_W > 100.0, "Derived PV power > 100 W");
         Assert (D.Home_Consumption_W > 0.0, "Derived home consumption > 0 W");
         Assert (D.Balance_Valid, "Derived balance_valid is True with KSEM");
         Assert (S.Inverter_Rows = 1 and then S.KSEM_Rows = 1 and then S.MPPT_Rows = 3,
                 "Simulator samples persisted cleanly to SQLite");

         --  Hybrid efficiency covers pure PV->battery charging and battery->AC discharging
         declare
            Chg_I : constant Inverter_Sample :=
              (DC_Power_W  => 300.0,
               AC_Power_W  => 0.0,
               Has_Storage => True,
               Bat_Power_W => 240.0,
               Valid       => True,
               others      => <>);
            Dis_I : constant Inverter_Sample :=
              (DC_Power_W  => 0.0,
               AC_Power_W  => 750.0,
               Has_Storage => True,
               Bat_Power_W => -800.0,
               Valid       => True,
               others      => <>);
            D_Chg : constant Derived_Metrics := Compute_Derived (Chg_I, K_S);
            D_Dis : constant Derived_Metrics := Compute_Derived (Dis_I, K_S);
         begin
            Assert (abs (D_Chg.Efficiency_Pct - 80.0) < 0.05,
                    "Hybrid efficiency during pure PV->battery charging is 80%");
            Assert (abs (D_Dis.Efficiency_Pct - 93.75) < 0.05,
                    "Hybrid efficiency during battery->AC discharging is 93.75%");
         end;

         declare
            Empty_K   : KSEM_Sample;
            D_No_KSEM : constant Derived_Metrics := Compute_Derived (Inv_S, Empty_K);
            Snap_NK   : Live_Snapshot;
         begin
            Assert (not D_No_KSEM.Balance_Valid
                    and then D_No_KSEM.Autarky_Pct = 0.0
                    and then D_No_KSEM.Self_Consumption_Pct = 0.0,
                    "Compute_Derived marks balance invalid without KSEM");
            Snap_NK.Inverter := Inv_S;
            Snap_NK.Derived  := D_No_KSEM;
            declare
               NK_JSON : constant String :=
                 To_String (Monitor.JSON.Live_Snapshot_JSON (Snap_NK));
            begin
               Assert (Contains (NK_JSON, """balance_valid"":false")
                       and then Contains (NK_JSON, """autarky_pct"":null")
                       and then Contains (NK_JSON, """self_consumption_pct"":null"),
                       "Live JSON emits null autarky/self_consumption without KSEM");
            end;
         end;

         declare
            No_Grid_I   : Inverter_Sample := Inv_S;
            Filt_I      : Inverter_Sample;
            PT1_Check   : Monitor.Filter.Inverter_PT1;
            Snap_NG     : Live_Snapshot;
            No_Grid_CSV : Unbounded_String;
         begin
            No_Grid_I.Ts_Ms            := Inv_S.Ts_Ms + 1000;
            No_Grid_I.Has_Grid_Metrics := False;
            No_Grid_I.AC_Voltage_L1_V  := 0.0;
            No_Grid_I.AC_Voltage_L2_V  := 0.0;
            No_Grid_I.AC_Voltage_L3_V  := 0.0;
            No_Grid_I.AC_Frequency_Hz  := 0.0;

            Monitor.Filter.Update (PT1_Check, Inv_S, 1000, 5000, Filt_I);
            Monitor.Filter.Update (PT1_Check, No_Grid_I, 2000, 5000, Filt_I);
            Assert (not Filt_I.Has_Grid_Metrics
                    and then Filt_I.AC_Voltage_L1_V = 0.0
                    and then Filt_I.AC_Frequency_Hz = 0.0,
                    "PT1 preserves Has_Grid_Metrics=False without ramping");

            Snap_NG.Inverter := Filt_I;
            declare
               NG_JSON : constant String :=
                 To_String (Monitor.JSON.Live_Snapshot_JSON (Snap_NG));
            begin
               Assert (Contains (NG_JSON, """ac_voltage_l1_v"":null")
                       and then Contains (NG_JSON, """ac_voltage_l2_v"":null")
                       and then Contains (NG_JSON, """ac_voltage_l3_v"":null")
                       and then Contains (NG_JSON, """ac_freq_hz"":null"),
                       "Live JSON emits null inverter grid metrics when KSEM preferred");
            end;

            Monitor.Database.Open_Writer (W, Tmp_DB);
            Monitor.Database.Flush_Batch (W, [1 => Filt_I], [1 .. 0 => <>]);
            Monitor.Database.Close_Writer (W);

            No_Grid_CSV := Monitor.Database.Export_CSV
              (Tmp_DB, Monitor.Database.Table_Inverter,
               Filt_I.Ts_Ms, Filt_I.Ts_Ms, Max_Rows => 10);
            Assert (Contains (To_String (No_Grid_CSV), ",,,,")
                    or else Contains (To_String (No_Grid_CSV), ",,,"),
                    "SQLite stores NULL for inverter grid voltages/frequency when KSEM preferred");
         end;

         Snap.Inverter  := Inv_S;
         Snap.KSEM      := K_S;
         Snap.Inv_Meta  := Inv_Info.Meta;
         Snap.KSEM_Meta := K_Info.Meta;
         Snap.Derived   := D;
         declare
            Live_Res : constant Ada_JSON.Read_Result :=
              Ada_JSON.Read (Monitor.JSON.Live_Snapshot_JSON (Snap));
            WS_Live  : constant Ada_JSON.Read_Result :=
              Ada_JSON.Read (Monitor.JSON.WS_Live_JSON (Snap));
            WS_Smpl  : constant Ada_JSON.Read_Result :=
              Ada_JSON.Read (Monitor.JSON.WS_Sample_JSON (True, Inv_S, True, K_S, D));
            Demo_Ev  : constant Event_Record :=
              (Event_UID     => To_Unbounded_String ("ksem-1-1"),
               Start_Ts_Ms   => 1_700_000_000_000,
               Source        => To_Unbounded_String ("ksem"),
               Event_Type    => To_Unbounded_String ("over_voltage"),
               Channel       => To_Unbounded_String ("L1"),
               Severity      => To_Unbounded_String ("warning"),
               Threshold     => 253.0,
               Trigger_Value => 255.1,
               Peak_Value    => 256.2,
               Unit          => To_Unbounded_String ("V"),
               Active        => True,
               others        => <>);
            WS_Ev    : constant Ada_JSON.Read_Result :=
              Ada_JSON.Read (Monitor.JSON.WS_Event_JSON (Demo_Ev));
         begin
            Assert (Live_Res.Success, "Live snapshot JSON parses with Ada_JSON");
            Assert (Ada_JSON.Has_Field (Live_Res.Value, "inverter")
                    and then Ada_JSON.Has_Field (Live_Res.Value, "ksem")
                    and then Ada_JSON.Has_Field (Live_Res.Value, "derived"),
                    "Live snapshot JSON contains inverter, ksem, derived");
            Assert (WS_Live.Success
                    and then String'(Ada_JSON.Get (WS_Live.Value, "type")) = "live"
                    and then Ada_JSON.Has_Field (WS_Live.Value, "data"),
                    "WS live push JSON has type=live and data");
            Assert (WS_Smpl.Success
                    and then String'(Ada_JSON.Get (WS_Smpl.Value, "type")) = "sample"
                    and then Ada_JSON.Has_Field (WS_Smpl.Value, "history_point")
                    and then Ada_JSON.Has_Field (WS_Smpl.Value, "ksem_phase")
                    and then Ada_JSON.Has_Field (WS_Smpl.Value, "mppt"),
                    "WS sample push JSON contains history_point, ksem_phase, mppt");
            Assert (WS_Ev.Success
                    and then String'(Ada_JSON.Get (WS_Ev.Value, "type")) = "event"
                    and then Ada_JSON.Has_Field (WS_Ev.Value, "data"),
                    "WS event push JSON has type=event and data");
         end;
      end;

      Monitor.Simulator.Stop;
      Cleanup_DB;
   exception
      when others =>
         Monitor.Simulator.Stop;
         Cleanup_DB;
         raise;
   end Test_Simulator_End_To_End;

   procedure Test_Simulator_Cyclic_Events is
      use type Monitor.Simulator.Event_Disturbance;

      Nominal : constant Monitor.Simulator.Event_Disturbance := (others => <>);
      D       : Monitor.Simulator.Event_Disturbance;
   begin
      Put_Line ("--- Simulator Cyclic Event Disturbance Tests ---");

      --  Warm-up remains strictly nominal so startup and E2E tests stay clean
      Assert (Monitor.Simulator.Evaluate_Event_Disturbance (0.0) = Nominal,
              "Simulator disturbance is nominal at T=0.0s");
      Assert (Monitor.Simulator.Evaluate_Event_Disturbance (5.0) = Nominal,
              "Simulator disturbance is nominal at T=5.0s");
      Assert (Monitor.Simulator.Evaluate_Event_Disturbance (14.9) = Nominal,
              "Simulator disturbance is nominal at T=14.9s");

      --  Scenario 1: L1 over-voltage (warning)
      D := Monitor.Simulator.Evaluate_Event_Disturbance (18.0);
      Assert (D.Scenario = 1 and then D.DV_L1 > 25.0
              and then D.DV_L2 < 22.0 and then D.DV_L3 < 22.0,
              "Scenario 1 injects L1 over-voltage peak");

      --  Scenario 2: L2 under-voltage + unbalance
      D := Monitor.Simulator.Evaluate_Event_Disturbance (48.0);
      Assert (D.Scenario = 2 and then D.DV_L2 < -28.0,
              "Scenario 2 injects L2 under-voltage peak");

      --  Scenario 3: Under-frequency
      D := Monitor.Simulator.Evaluate_Event_Disturbance (78.0);
      Assert (D.Scenario = 3 and then D.DFreq_Hz < -0.25,
              "Scenario 3 injects under-frequency dip");

      --  Scenario 4: Over-frequency
      D := Monitor.Simulator.Evaluate_Event_Disturbance (108.0);
      Assert (D.Scenario = 4 and then D.DFreq_Hz > 0.25,
              "Scenario 4 injects over-frequency excursion");

      --  Scenario 5: Inverter heatsink over-temperature
      D := Monitor.Simulator.Evaluate_Event_Disturbance (138.5);
      Assert (D.Scenario = 5 and then D.DTemp_HS_C > 30.0
              and then D.DTemp_Cab_C < 20.0,
              "Scenario 5 injects heatsink over-temperature pulse");

      --  Scenario 6: Discrete inverter fault
      D := Monitor.Simulator.Evaluate_Event_Disturbance (167.0);
      Assert (D.Scenario = 6 and then D.Inverter_Fault
              and then not D.Battery_Alarm,
              "Scenario 6 injects discrete inverter fault");

      --  Scenario 7: Discrete battery alarm
      D := Monitor.Simulator.Evaluate_Event_Disturbance (197.0);
      Assert (D.Scenario = 7 and then D.Battery_Alarm
              and then not D.Inverter_Fault,
              "Scenario 7 injects discrete battery alarm");

      --  Quiet recovery gaps between events
      Assert (Monitor.Simulator.Evaluate_Event_Disturbance (30.0) = Nominal
              and then Monitor.Simulator.Evaluate_Event_Disturbance (60.0) = Nominal
              and then Monitor.Simulator.Evaluate_Event_Disturbance (175.0) = Nominal,
              "Recovery gaps between scenarios return to nominal");

      --  Cycle wraps cleanly after 7 * 30 s = 210 s
      D := Monitor.Simulator.Evaluate_Event_Disturbance (228.0);
      Assert (D.Scenario = 1 and then D.DV_L1 > 25.0,
              "Cyclic schedule wraps back to Scenario 1 after 210s");
   end Test_Simulator_Cyclic_Events;

   procedure Test_Prometheus_Metrics is
      Snap : Live_Snapshot;
      DB   : DB_Stats;
   begin
      Put_Line ("--- Prometheus /metrics Exposition Tests ---");
      Snap.Start_Time_Ms := 1_700_000_000_000;
      Snap.Now_Ms        := 1_700_000_065_500;
      Snap.Simulate      := True;
      Snap.Active_Events := 2;

      Snap.Inv_Meta :=
        (Role         => To_Unbounded_String ("inverter"),
         Manufacturer => To_Unbounded_String ("KOSTAL"),
         Model        => To_Unbounded_String ("PLENTICORE ""plus"" \10"),
         Serial       => To_Unbounded_String ("SN123"),
         Firmware     => To_Unbounded_String ("2.7"),
         Discovered   => True,
         others       => <>);
      Snap.KSEM_Meta :=
        (Role         => To_Unbounded_String ("ksem"),
         Manufacturer => To_Unbounded_String ("KOSTAL"),
         Model        => To_Unbounded_String ("KSEM G2"),
         Serial       => To_Unbounded_String ("K456"),
         Firmware     => To_Unbounded_String ("2.6"),
         Discovered   => True,
         others       => <>);

      Snap.Inv_Stats :=
        (Enabled      => True,
         Connected    => True,
         Total_Polls  => 42,
         Error_Count  => 1,
         Last_RTT_Ms  => 450.0,
         Effective_Hz => 0.98,
         others       => <>);
      Snap.KSEM_Stats :=
        (Enabled      => True,
         Connected    => True,
         Total_Polls  => 210,
         Error_Count  => 0,
         Last_RTT_Ms  => 5.0,
         Effective_Hz => 5.0,
         others       => <>);

      Snap.Inverter :=
        (AC_Power_W       => 0.0,
         AC_VA            => 260.0,
         AC_VAR           => 260.0,
         AC_PF            => 0.0,
         AC_Energy_Wh     => 50_551_700.0,
         DC_Power_W       => 300.0,
         Cabinet_Temp_C   => 36.2,
         Heatsink_Temp_C  => 32.8,
         Op_State         => 4,
         Has_Grid_Metrics => False,
         Has_Storage      => True,
         Bat_SOC_Pct      => 29.0,
         Bat_Power_W      => 246.0,
         Bat_Voltage_V    => 317.2,
         Bat_Current_A    => 0.77,
         Bat_SOH_Pct      => 0.0,
         Bat_Cycles       => 1307,
         Bat_Cell_V_Min   => 3.200,
         Bat_Cell_V_Avg   => 0.0,
         Bat_Cell_V_Max   => 3.300,
         Bat_Status       => 3,
         MPPT_Count       => 2,
         MPPT_Strings     =>
           [1 => (1, 346.1, 0.35, 123.0, 8, True),
            2 => (2, 467.0, 0.36, 171.0, 8, True),
            others => <>],
         Valid            => True,
         others           => <>);

      Snap.KSEM :=
        (Total_Power_W   => 780.0,
         Total_Current_A => 4.25,
         Frequency_Hz    => 49.985,
         Total_VA        => 850.0,
         Total_VAR       => -340.0,
         Total_PF        => 0.918,
         Total_Imp_Wh    => 16_210_000.0,
         Total_Exp_Wh    => 28_780_000.0,
         L1              => (400.0, 230.1, 2.41, 420.0, -120.0, 0.95),
         L2              => (220.0, 229.8, 1.12, 250.0, -110.0, 0.88),
         L3              => (160.0, 230.4, 0.72, 180.0, -110.0, 0.89),
         Valid           => True,
         others          => <>);

      Snap.Derived := Compute_Derived (Snap.Inverter, Snap.KSEM);

      DB :=
        (Inverter_Rows => 1000,
         KSEM_Rows     => 2500,
         MPPT_Rows     => 3000,
         Event_Rows    => 5,
         Hourly_Rows   => 24,
         Daily_Rows    => 7,
         File_Bytes    => 524_288,
         WAL_Bytes     => 32_768,
         others        => <>);

      declare
         Out_S : constant String := To_String (Monitor.Metrics.Render_Prometheus (Snap, DB));
      begin
         Assert (Out_S'Length > 0 and then Out_S (Out_S'Last) = ASCII.LF,
                 "Prometheus output is non-empty and newline-terminated");
         Assert (Contains (Out_S, "# TYPE kostal_poller_polls_total counter")
                 and then Contains (Out_S, "# TYPE kostal_pv_power_watts gauge"),
                 "Prometheus output contains # TYPE headers");
         Assert (Contains (Out_S, "model=""PLENTICORE \""plus\"" \\10"""),
                 "Prometheus labels properly escape quotes and backslashes");
         Assert (Contains (Out_S, "kostal_uptime_seconds 65.500")
                 and then Contains (Out_S, "kostal_events_active 2")
                 and then Contains (Out_S, "kostal_poller_rtt_seconds{device=""inverter""} 0.450000"),
                 "Prometheus includes uptime, active events, and poller RTT");
         Assert (Contains (Out_S, "kostal_grid_frequency_hertz 49.985")
                 and then Contains (Out_S, "kostal_grid_import_watthours_total 16210000")
                 and then Contains (Out_S, "kostal_battery_soc_percent 29.0")
                 and then Contains (Out_S, "kostal_mppt_power_watts{string=""2""} 171.0")
                 and then Contains (Out_S, "kostal_sunspec_event_flags{source=""ksem""} 0")
                 and then Contains (Out_S, "kostal_db_rows{table=""daily""} 7"),
                 "Prometheus includes grid, energy counter, battery, MPPT, and DB metrics");
         Assert (not Contains (Out_S, "kostal_battery_soh_percent")
                 and then not Contains (Out_S, "stat=""avg"""),
                 "Prometheus omits unimplemented battery SOH and cell avg");
         Assert (not Contains (Out_S, "kostal_inverter_ac_voltage_volts")
                 and then not Contains (Out_S, "kostal_inverter_ac_frequency_hertz"),
                 "Prometheus omits duplicate inverter grid metrics when Has_Grid_Metrics=False");
         Assert (not Contains (Out_S, "NaN") and then not Contains (Out_S, "Inf"),
                 "Prometheus output contains no NaN or Inf values");
      end;
   end Test_Prometheus_Metrics;

   procedure Test_Long_Term_Rollups is
      W   : Monitor.Database.Writer_Handle;
      T1  : constant Monitor.Time.Timestamp_Ms := 1_763_208_000_000;  --  2025-11-15 12:00Z
      T2  : constant Monitor.Time.Timestamp_Ms := 1_766_232_000_000;  --  2025-12-20 12:00Z
      T3  : constant Monitor.Time.Timestamp_Ms := 1_768_046_400_000;  --  2026-01-10 12:00Z
      Hr  : constant Integer_64 := 3_600_000;

      procedure Push_Day
        (T0          : Monitor.Time.Timestamp_Ms;
         Inv_Start   : Float;
         Inv_Delta   : Float;
         Imp_Start   : Float;
         Imp_Delta   : Float;
         Exp_Start   : Float;
         Exp_Delta   : Float;
         PV_Peak     : Float;
         Grid_Imp    : Float;
         V_Min, V_Max : Float;
         F_Min, F_Max : Float)
      is
         Inv_B : constant Inverter_Sample_Array (1 .. 2) :=
           [1 => (Ts_Ms           => T0,
                  AC_Power_W      => 1000.0,
                  DC_Power_W      => 1050.0,
                  AC_Energy_Wh    => Inv_Start,
                  Has_Grid_Metrics => False,
                  Valid           => True,
                  others          => <>),
            2 => (Ts_Ms           => T0 + Hr,
                  AC_Power_W      => 1500.0,
                  DC_Power_W      => PV_Peak,
                  AC_Energy_Wh    => Inv_Start + Inv_Delta,
                  Has_Grid_Metrics => False,
                  Valid           => True,
                  others          => <>)];
         KSEM_B : constant KSEM_Sample_Array (1 .. 2) :=
           [1 => (Ts_Ms         => T0,
                  Total_Power_W => 500.0,
                  Frequency_Hz  => F_Min,
                  Total_Imp_Wh  => Imp_Start,
                  Total_Exp_Wh  => Exp_Start,
                  L1            => (200.0, V_Min, 1.0, 200.0, 0.0, 1.0),
                  L2            => (150.0, 230.0, 1.0, 150.0, 0.0, 1.0),
                  L3            => (150.0, 230.0, 1.0, 150.0, 0.0, 1.0),
                  Valid         => True,
                  others        => <>),
            2 => (Ts_Ms         => T0 + Hr,
                  Total_Power_W => Grid_Imp,
                  Frequency_Hz  => F_Max,
                  Total_Imp_Wh  => Imp_Start + Imp_Delta,
                  Total_Exp_Wh  => Exp_Start + Exp_Delta,
                  L1            => (Grid_Imp * 0.4, V_Max, 2.0, Grid_Imp * 0.4, 0.0, 1.0),
                  L2            => (Grid_Imp * 0.3, 230.5, 2.0, Grid_Imp * 0.3, 0.0, 1.0),
                  L3            => (Grid_Imp * 0.3, 230.2, 2.0, Grid_Imp * 0.3, 0.0, 1.0),
                  Valid         => True,
                  others        => <>)];
      begin
         Monitor.Database.Flush_Batch (W, Inv_B, KSEM_B);
      end Push_Day;
   begin
      Put_Line ("--- Long-Term Rollups (Hourly/Daily/Monthly/Yearly) Tests ---");
      Cleanup_DB;
      Monitor.Database.Initialize_Schema (Tmp_DB);
      Monitor.Database.Open_Writer (W, Tmp_DB);

      --  Day 1 (2025-11-15): yield 10 kWh, imp 4 kWh, exp 6 kWh => self 4, cons 8 => 50% autarky
      Push_Day (T1, 100_000.0, 10_000.0, 50_000.0, 4_000.0, 40_000.0, 6_000.0,
                4200.0, 2500.0, 224.0, 236.0, 49.91, 50.09);
      --  Day 2 (2025-12-20): yield 5 kWh, imp 5 kWh, exp 1 kWh => self 4, cons 9
      Push_Day (T2, 110_000.0, 5_000.0, 54_000.0, 5_000.0, 46_000.0, 1_000.0,
                3100.0, 3200.0, 221.5, 239.0, 49.85, 50.14);
      --  Day 3 (2026-01-10): yield 2 kWh, imp 8 kWh, exp 0 kWh => self 2, cons 10
      Push_Day (T3, 115_000.0, 2_000.0, 59_000.0, 8_000.0, 47_000.0, 0.0,
                1800.0, 2000.0, 225.0, 235.0, 49.92, 50.08);

      --  Evict old raw samples via FIFO overflow AND retention pruning
      Monitor.Database.Enforce_Max_Samples (W, Max_Samples => 1);
      Monitor.Database.Prune_Old_Data (W, Monitor.Time.Now_Ms);
      Monitor.Database.Close_Writer (W);

      declare
         S : constant DB_Stats := Monitor.Database.Get_DB_Stats (Tmp_DB);
      begin
         Assert (S.Inverter_Rows = 0 and then S.KSEM_Rows = 0,
                 "Rollup test pruned all raw sample rows");
         Assert (S.Hourly_Rows = 6 and then S.Daily_Rows = 3,
                 "Permanent hourly (6) and daily (3) rollups survived eviction");
      end;

      declare
         Day_R : constant Ada_JSON.Read_Result := Ada_JSON.Read
           (To_String (Monitor.Database.Query_Energy_Summary_JSON (Tmp_DB, 30, "day")));
         Mon_R : constant Ada_JSON.Read_Result := Ada_JSON.Read
           (To_String (Monitor.Database.Query_Energy_Summary_JSON (Tmp_DB, 12, "month")));
         Yr_R  : constant Ada_JSON.Read_Result := Ada_JSON.Read
           (To_String (Monitor.Database.Query_Energy_Summary_JSON (Tmp_DB, 10, "year")));
         Hr_R  : constant Ada_JSON.Read_Result := Ada_JSON.Read
           (To_String (Monitor.Database.Query_Energy_Summary_JSON (Tmp_DB, 24, "hour")));
         H_CSV : constant String := To_String
           (Monitor.Database.Export_CSV (Tmp_DB, Monitor.Database.Table_Hourly, 0, T3 + Hr * 2));
         D_CSV : constant String := To_String
           (Monitor.Database.Export_CSV (Tmp_DB, Monitor.Database.Table_Daily, 0, T3 + Hr * 2));
      begin
         Assert (Day_R.Success and then Mon_R.Success and then Yr_R.Success and then Hr_R.Success,
                 "Energy summary JSON parses for day/month/year/hour");

         --  Lifetime totals survived raw eviction
         declare
            Tot : constant Ada_JSON.JSON_Value := Ada_JSON.Get (Day_R.Value, "totals");
            PT  : constant Ada_JSON.JSON_Value := Ada_JSON.Get (Day_R.Value, "period_totals");
            Ds  : constant Ada_JSON.JSON_Array := Ada_JSON.Get (Day_R.Value, "days");
            D0  : constant Ada_JSON.JSON_Value := Ada_JSON.Get (Ds, 1);
         begin
            Assert (abs (Long_Float'(Ada_JSON.Get (Tot, "yield_kwh")) - 117.0) < 0.01
                    and then abs (Long_Float'(Ada_JSON.Get (Tot, "import_kwh")) - 67.0) < 0.01
                    and then abs (Long_Float'(Ada_JSON.Get (Tot, "export_kwh")) - 47.0) < 0.01,
                    "Lifetime totals preserved from daily_summary after raw eviction");
            Assert (Ada_JSON.Length (Ds) = 3, "Day summary returns 3 preserved days");
            Assert (String'(Ada_JSON.Get (D0, "date")) = "2025-11-15"
                    and then abs (Long_Float'(Ada_JSON.Get (D0, "yield_kwh")) - 10.0) < 0.001
                    and then abs (Long_Float'(Ada_JSON.Get (D0, "autarky_pct")) - 50.0) < 0.1
                    and then abs (Long_Float'(Ada_JSON.Get (D0, "self_consumption_pct")) - 40.0) < 0.1,
                    "Day 1 rollup preserves exact yield, autarky (50%), self-cons (40%)");
            Assert (abs (Long_Float'(Ada_JSON.Get (PT, "peak_pv_w")) - 4200.0) < 0.5
                    and then abs (Long_Float'(Ada_JSON.Get (PT, "peak_load_w")) - 4700.0) < 0.5
                    and then abs (Long_Float'(Ada_JSON.Get (PT, "voltage_min_v")) - 221.5) < 0.1
                    and then abs (Long_Float'(Ada_JSON.Get (PT, "voltage_max_v")) - 239.0) < 0.1
                    and then abs (Long_Float'(Ada_JSON.Get (PT, "freq_min_hz")) - 49.85) < 0.001
                    and then abs (Long_Float'(Ada_JSON.Get (PT, "freq_max_hz")) - 50.14) < 0.001,
                    "Period totals preserve peak PV/load and min/max voltage/frequency");
         end;

         --  Monthly summary (3 months: 2025-11, 2025-12, 2026-01)
         declare
            Ms : constant Ada_JSON.JSON_Array := Ada_JSON.Get (Mon_R.Value, "days");
         begin
            Assert (String'(Ada_JSON.Get (Mon_R.Value, "granularity")) = "month"
                    and then Ada_JSON.Length (Ms) = 3,
                    "Month summary returns 3 monthly buckets");
         end;

         --  Yearly summary (2 years: 2025 = 15 kWh, 2026 = 2 kWh)
         declare
            Ys : constant Ada_JSON.JSON_Array := Ada_JSON.Get (Yr_R.Value, "days");
            Y0 : constant Ada_JSON.JSON_Value := Ada_JSON.Get (Ys, 1);
            Y1 : constant Ada_JSON.JSON_Value := Ada_JSON.Get (Ys, 2);
         begin
            Assert (Ada_JSON.Length (Ys) = 2
                    and then String'(Ada_JSON.Get (Y0, "date")) = "2025"
                    and then abs (Long_Float'(Ada_JSON.Get (Y0, "yield_kwh")) - 15.0) < 0.001
                    and then String'(Ada_JSON.Get (Y1, "date")) = "2026"
                    and then abs (Long_Float'(Ada_JSON.Get (Y1, "yield_kwh")) - 2.0) < 0.001,
                    "Year summary aggregates 2025 (15 kWh) and 2026 (2 kWh)");
         end;

         --  Hourly summary (6 buckets)
         Assert (Ada_JSON.Length (Ada_JSON.JSON_Array'(Ada_JSON.Get (Hr_R.Value, "days"))) = 6,
                 "Hour summary returns 6 hourly buckets");

         --  CSV exports for rollups
         Assert (Contains (H_CSV, "hour_key,hour_ts_ms,yield_wh")
                 and then Contains (H_CSV, "2025-11-15"),
                 "Hourly rollup CSV export contains header and rows");
         Assert (Contains (D_CSV, "day_key,day_ts_ms,yield_wh")
                 and then Contains (D_CSV, "2026-01-10"),
                 "Daily rollup CSV export contains header and rows");
      end;
      Cleanup_DB;

      --  Verify automatic v3 -> v4 backfill from existing raw samples
      declare
         Raw_DB : Ada_Sqlite_Thin.DB_Descriptor := null;
      begin
         Ada_Sqlite_Thin.Open (Raw_DB, Tmp_DB, Busy_Timeout => 5000);
         Ada_Sqlite_Thin.Exec (Raw_DB,
           "CREATE TABLE devices (role TEXT PRIMARY KEY,host TEXT,port INTEGER,unit_id INTEGER," &
           "manufacturer TEXT,model TEXT,serial TEXT,firmware TEXT,models_csv TEXT,updated_ms INTEGER);");
         Ada_Sqlite_Thin.Exec (Raw_DB,
           "CREATE TABLE inverter_samples (id INTEGER PRIMARY KEY,ts_ms INTEGER NOT NULL," &
           "ac_power_w REAL,ac_voltage_l1 REAL,ac_voltage_l2 REAL,ac_voltage_l3 REAL," &
           "ac_current_a REAL,ac_freq_hz REAL,ac_va REAL,ac_var REAL,ac_pf REAL,ac_energy_wh REAL," &
           "dc_power_w REAL,dc_voltage_v REAL,dc_current_a REAL,cabinet_temp_c REAL," &
           "heatsink_temp_c REAL,op_state INTEGER,bat_soc_pct REAL,bat_power_w REAL," &
           "bat_voltage_v REAL,bat_current_a REAL,bat_soh_pct REAL,bat_cycles INTEGER," &
           "bat_cell_v_min REAL,bat_cell_v_max REAL,bat_status INTEGER,bat_alarm INTEGER,rtt_ms REAL);");
         Ada_Sqlite_Thin.Exec (Raw_DB,
           "CREATE TABLE mppt_samples (sample_id INTEGER NOT NULL,ts_ms INTEGER NOT NULL," &
           "string_id INTEGER NOT NULL,voltage_v REAL,current_a REAL,power_w REAL,state INTEGER," &
           "PRIMARY KEY (sample_id, string_id)) WITHOUT ROWID;");
         Ada_Sqlite_Thin.Exec (Raw_DB,
           "CREATE TABLE ksem_samples (id INTEGER PRIMARY KEY,ts_ms INTEGER NOT NULL," &
           "total_power_w REAL,voltage_ln_v REAL,voltage_ll_v REAL,total_current_a REAL," &
           "freq_hz REAL,total_va REAL,total_var REAL,total_pf REAL,total_exp_wh REAL," &
           "total_imp_wh REAL,l1_power_w REAL,l2_power_w REAL,l3_power_w REAL,l1_voltage_v REAL," &
           "l2_voltage_v REAL,l3_voltage_v REAL,l1_current_a REAL,l2_current_a REAL," &
           "l3_current_a REAL,l1_pf REAL,l2_pf REAL,l3_pf REAL,rtt_ms REAL);");
         Ada_Sqlite_Thin.Exec (Raw_DB,
           "INSERT INTO inverter_samples (ts_ms,ac_power_w,dc_power_w,ac_energy_wh) VALUES " &
           "(1766232000000,1000,1100,200000),(1766235600000,2000,2500,203500);");
         Ada_Sqlite_Thin.Exec (Raw_DB,
           "INSERT INTO ksem_samples (ts_ms,total_power_w,freq_hz,total_imp_wh,total_exp_wh," &
           "l1_voltage_v,l2_voltage_v,l3_voltage_v) VALUES " &
           "(1766232000000,500,49.95,10000,20000,228.0,229.0,230.0)," &
           "(1766235600000,1200,50.06,11500,22000,231.0,232.0,234.0);");
         Ada_Sqlite_Thin.Exec (Raw_DB, "PRAGMA user_version = 3;");
         Ada_Sqlite_Thin.Close (Raw_DB);

         Monitor.Database.Initialize_Schema (Tmp_DB);
         declare
            S   : constant DB_Stats := Monitor.Database.Get_DB_Stats (Tmp_DB);
            Res : constant Ada_JSON.Read_Result := Ada_JSON.Read
              (To_String (Monitor.Database.Query_Energy_Summary_JSON (Tmp_DB, 30, "day")));
            Ds  : constant Ada_JSON.JSON_Array := Ada_JSON.Get (Res.Value, "days");
            D0  : constant Ada_JSON.JSON_Value := Ada_JSON.Get (Ds, 1);
         begin
            Assert (S.Hourly_Rows = 2 and then S.Daily_Rows = 1,
                    "v3->v4 migration backfilled 2 hourly and 1 daily rollup rows");
            Assert (abs (Long_Float'(Ada_JSON.Get (D0, "yield_kwh")) - 3.5) < 0.001
                    and then abs (Long_Float'(Ada_JSON.Get (D0, "import_kwh")) - 1.5) < 0.001
                    and then abs (Long_Float'(Ada_JSON.Get (D0, "export_kwh")) - 2.0) < 0.001
                    and then abs (Long_Float'(Ada_JSON.Get (D0, "peak_pv_w")) - 2500.0) < 0.5
                    and then abs (Long_Float'(Ada_JSON.Get (D0, "peak_load_w")) - 3200.0) < 0.5
                    and then abs (Long_Float'(Ada_JSON.Get (D0, "voltage_min_v")) - 228.0) < 0.1
                    and then abs (Long_Float'(Ada_JSON.Get (D0, "voltage_max_v")) - 234.0) < 0.1,
                    "v3->v4 backfill preserves energy deltas, peaks, and voltage bounds");
         end;
      end;
      Cleanup_DB;
   end Test_Long_Term_Rollups;

   procedure Test_Auth is
      use type Monitor.Auth.Login_Result;
      Res   : Monitor.Auth.Login_Result;
      Tok   : Unbounded_String;
      Tok2  : Unbounded_String;
      Now_M : constant Integer_64 := 1_000_000;
   begin
      Put_Line ("--- Optional Password Auth & Session Tests ---");
      Monitor.Auth.Configure ("");
      Assert (not Monitor.Auth.Is_Enabled, "Auth disabled when password is empty");
      Assert (Monitor.Auth.Verify_Password ("anything"),
              "Verify_Password allows all when auth is disabled");

      Assert (Monitor.Auth.Constant_Time_Equals ("abc", "abc"),
              "Constant_Time_Equals matches equal strings");
      Assert (not Monitor.Auth.Constant_Time_Equals ("abc", "abd"),
              "Constant_Time_Equals rejects different char");
      Assert (not Monitor.Auth.Constant_Time_Equals ("abc", "abcd"),
              "Constant_Time_Equals rejects different length");
      Assert (Monitor.Auth.Constant_Time_Equals ("", ""),
              "Constant_Time_Equals matches empty strings");

      Monitor.Auth.Configure ("s3cr3t!");
      Assert (Monitor.Auth.Is_Enabled, "Auth enabled when password is set");
      Assert (Monitor.Auth.Verify_Password ("s3cr3t!"),
              "Verify_Password accepts matching password");
      Assert (not Monitor.Auth.Verify_Password ("wrong"),
              "Verify_Password rejects wrong password");

      Monitor.Auth.Try_Login ("s3cr3t!", Now_M, Res, Tok);
      Assert (Res = Monitor.Auth.Login_OK
              and then Length (Tok) = Monitor.Auth.Token_Length,
              "Try_Login issues 64-char hex token on valid password");
      Assert (Monitor.Auth.Validate_Token (To_String (Tok), Now_M + 1_000),
              "Validate_Token accepts active token");
      Assert (not Monitor.Auth.Validate_Token
                (To_String (Tok), Now_M + Monitor.Auth.Session_TTL_Ms + 1),
              "Validate_Token rejects expired token");

      Monitor.Auth.Revoke_Token (To_String (Tok));
      Assert (not Monitor.Auth.Validate_Token (To_String (Tok), Now_M + 1_000),
              "Revoke_Token invalidates session token");

      --  Brute-force lockout: 5 wrong attempts trigger rate limit
      for I in 1 .. 4 loop
         Monitor.Auth.Try_Login ("bad", Now_M + Integer_64 (I) * 100, Res, Tok2);
         Assert (Res = Monitor.Auth.Login_Invalid,
                 "Wrong attempt" & I'Image & " returns Login_Invalid");
      end loop;
      Monitor.Auth.Try_Login ("bad", Now_M + 500, Res, Tok2);
      Assert (Res = Monitor.Auth.Login_Rate_Limited,
              "5th consecutive wrong attempt triggers Login_Rate_Limited");
      Monitor.Auth.Try_Login ("s3cr3t!", Now_M + 1_000, Res, Tok2);
      Assert (Res = Monitor.Auth.Login_Rate_Limited,
              "Valid password is rejected while lockout is active");
      Monitor.Auth.Try_Login ("s3cr3t!", Now_M + 11_000, Res, Tok2);
      Assert (Res = Monitor.Auth.Login_OK and then Length (Tok2) = Monitor.Auth.Token_Length,
              "Valid password succeeds again after lockout expires");

      Assert (Monitor.Auth.Extract_Cookie_Value ("kostal_session=abc123", "kostal_session")
              = "abc123",
              "Extract_Cookie_Value parses single cookie");
      Assert (Monitor.Auth.Extract_Cookie_Value
                ("foo=bar; kostal_session=tok42; theme=dark", "kostal_session") = "tok42",
              "Extract_Cookie_Value parses cookie among multiple entries");
      Assert (Monitor.Auth.Extract_Cookie_Value ("foo=bar; baz=qux", "kostal_session") = "",
              "Extract_Cookie_Value returns empty string when cookie missing");

      Monitor.Auth.Configure ("");
   end Test_Auth;

   procedure Test_Online_Backup is
      Bdir : constant String := "/tmp/kostal_backup_unit_test";
      W    : Monitor.Database.Writer_Handle;
      Base : constant Monitor.Time.Timestamp_Ms := 1_766_232_000_000;
      Dest : constant String := Monitor.Database.Make_Backup_Path (Bdir, Base);
      Keep_Other : constant String := Bdir & "/unrelated.txt";

      procedure Cleanup_Backup_Dir is
      begin
         if Ada.Directories.Exists (Bdir) then
            Ada.Directories.Delete_Tree (Bdir);
         end if;
      end Cleanup_Backup_Dir;

      procedure Touch_File (Path : String) is
         F : File_Type;
      begin
         Create (F, Out_File, Path);
         Put_Line (F, "test");
         Close (F);
      end Touch_File;
   begin
      Put_Line ("--- Online SQLite Backup (VACUUM INTO) & Rotation Tests ---");
      Cleanup_DB;
      Cleanup_Backup_Dir;

      Assert (Contains (Dest, "/kostal_monitor_backup_"),
              "Make_Backup_Path generates expected filename prefix");

      Monitor.Database.Initialize_Schema (Tmp_DB);
      Monitor.Database.Open_Writer (W, Tmp_DB);

      --  Keep Writer_Handle open in WAL mode while performing live writes + backup
      declare
         Inv_B : constant Inverter_Sample_Array (1 .. 2) :=
           [1 => (Ts_Ms => Base, AC_Power_W => 1200.0, DC_Power_W => 1300.0,
                  AC_Energy_Wh => 10_000.0, Valid => True, others => <>),
            2 => (Ts_Ms => Base + 5_000, AC_Power_W => 1400.0, DC_Power_W => 1500.0,
                  AC_Energy_Wh => 10_002.0, Valid => True, others => <>)];
         KSEM_B : constant KSEM_Sample_Array (1 .. 2) :=
           [1 => (Ts_Ms => Base, Total_Power_W => 300.0, Frequency_Hz => 50.01,
                  Total_Imp_Wh => 5_000.0, Total_Exp_Wh => 2_000.0,
                  Valid => True, others => <>),
            2 => (Ts_Ms => Base + 2_000, Total_Power_W => 350.0, Frequency_Hz => 50.02,
                  Total_Imp_Wh => 5_001.0, Total_Exp_Wh => 2_000.0,
                  Valid => True, others => <>)];
      begin
         Monitor.Database.Flush_Batch (W, Inv_B, KSEM_B);
      end;

      Monitor.Database.Backup_Database (Tmp_DB, Dest);

      Assert (Ada.Directories.Exists (Dest),
              "Backup_Database created destination file while WAL writer is open");
      Assert (not Ada.Directories.Exists (Dest & ".tmp"),
              "Backup_Database cleaned up temporary .tmp file");

      declare
         Orig_S : constant DB_Stats := Monitor.Database.Get_DB_Stats (Tmp_DB);
         Back_S : constant DB_Stats := Monitor.Database.Get_DB_Stats (Dest);
      begin
         Assert (Back_S.Inverter_Rows = Orig_S.Inverter_Rows
                 and then Back_S.KSEM_Rows = Orig_S.KSEM_Rows
                 and then Back_S.Hourly_Rows = Orig_S.Hourly_Rows
                 and then Back_S.Daily_Rows = Orig_S.Daily_Rows
                 and then Back_S.Inverter_Rows = 2,
                 "Backup DB matches active WAL DB row counts (2/2/rollups)");
      end;

      Assert (Monitor.Database.Has_Recent_Backup (Bdir, 3_600),
              "Has_Recent_Backup detects freshly created backup");

      Monitor.Database.Close_Writer (W);

      --  Verify FIFO backup rotation keeps only newest Keep_Count files and ignores unrelated files
      Touch_File (Bdir & "/kostal_monitor_backup_20250101_000001.db");
      Touch_File (Bdir & "/kostal_monitor_backup_20250102_000001.db");
      Touch_File (Bdir & "/kostal_monitor_backup_20250103_000001.db");
      Touch_File (Bdir & "/kostal_monitor_backup_20250104_000001.db");
      Touch_File (Bdir & "/kostal_monitor_backup_20250105_000001.db");
      Touch_File (Keep_Other);

      --  With Dest (20251220_...) plus 5 files above = 6 backups -> keep 2
      Monitor.Database.Rotate_Backups (Bdir, Keep_Count => 2);

      Assert (not Ada.Directories.Exists (Bdir & "/kostal_monitor_backup_20250101_000001.db")
              and then not Ada.Directories.Exists (Bdir & "/kostal_monitor_backup_20250102_000001.db")
              and then not Ada.Directories.Exists (Bdir & "/kostal_monitor_backup_20250103_000001.db")
              and then not Ada.Directories.Exists (Bdir & "/kostal_monitor_backup_20250104_000001.db"),
              "Rotate_Backups removed 4 oldest backups");
      Assert (Ada.Directories.Exists (Bdir & "/kostal_monitor_backup_20250105_000001.db")
              and then Ada.Directories.Exists (Dest),
              "Rotate_Backups preserved 2 newest backups");
      Assert (Ada.Directories.Exists (Keep_Other),
              "Rotate_Backups ignored unrelated files");

      Cleanup_Backup_Dir;
      Cleanup_DB;
   end Test_Online_Backup;

   procedure Test_Health_JSON is
      Snap    : Live_Snapshot;
      DB_H    : DB_Health_Status;
      Healthy : Boolean;
      Body_J  : Unbounded_String;
      Res     : Ada_JSON.Read_Result;
   begin
      Put_Line ("--- Health Endpoint JSON Tests ---");
      Snap.Start_Time_Ms        := 1_000;
      Snap.Now_Ms               := 11_000;
      Snap.Inv_Stats.Enabled    := True;
      Snap.Inv_Stats.Connected  := True;
      Snap.KSEM_Stats.Enabled   := True;
      Snap.KSEM_Stats.Connected := True;

      DB_H :=
        (Writer_Started     => True,
         Writer_OK          => True,
         Last_Flush_Mono_Ms => 10_000,
         Last_Flush_Wall_Ms => 10_500,
         Consecutive_Errors => 0,
         Last_Error         => Null_Unbounded_String);

      --  1. Healthy
      Monitor.JSON.Build_Health_JSON (Snap, DB_H, 12_000, 1_000, False, Healthy, Body_J);
      Res := Ada_JSON.Read (To_String (Body_J));
      Assert (Healthy and then Res.Success
              and then String'(Ada_JSON.Get (Res.Value, "status")) = "ok"
              and then Boolean'(Ada_JSON.Get (Res.Value, "healthy"))
              and then Integer'(Ada_JSON.Get (Res.Value, "uptime_s")) = 10,
              "Build_Health_JSON reports ok/healthy when DB and enabled pollers are connected");

      --  2. Degraded (enabled KSEM disconnected)
      Snap.KSEM_Stats.Connected := False;
      Monitor.JSON.Build_Health_JSON (Snap, DB_H, 12_000, 1_000, False, Healthy, Body_J);
      Res := Ada_JSON.Read (To_String (Body_J));
      Assert (not Healthy and then Res.Success
              and then String'(Ada_JSON.Get (Res.Value, "status")) = "degraded",
              "Build_Health_JSON reports degraded when enabled KSEM is disconnected");

      --  3. Unhealthy (stale DB writer heartbeat)
      Snap.KSEM_Stats.Connected := True;
      Monitor.JSON.Build_Health_JSON (Snap, DB_H, 50_000, 1_000, False, Healthy, Body_J);
      Res := Ada_JSON.Read (To_String (Body_J));
      Assert (not Healthy and then Res.Success
              and then String'(Ada_JSON.Get (Res.Value, "status")) = "unhealthy",
              "Build_Health_JSON reports unhealthy when DB writer flush is stale");

      --  4. Unhealthy (consecutive DB errors)
      DB_H.Consecutive_Errors := 3;
      DB_H.Writer_OK := False;
      Monitor.JSON.Build_Health_JSON (Snap, DB_H, 12_000, 1_000, False, Healthy, Body_J);
      Res := Ada_JSON.Read (To_String (Body_J));
      Assert (not Healthy and then Res.Success
              and then String'(Ada_JSON.Get (Res.Value, "status")) = "unhealthy",
              "Build_Health_JSON reports unhealthy when DB writer failed");

      --  5. Stopping
      DB_H.Consecutive_Errors := 0;
      DB_H.Writer_OK := True;
      Monitor.JSON.Build_Health_JSON (Snap, DB_H, 12_000, 1_000, True, Healthy, Body_J);
      Res := Ada_JSON.Read (To_String (Body_J));
      Assert (not Healthy and then Res.Success
              and then String'(Ada_JSON.Get (Res.Value, "status")) = "stopping",
              "Build_Health_JSON reports stopping during shutdown");
   end Test_Health_JSON;

   procedure Test_Systemd_Watchdog is
      package Env renames Ada.Environment_Variables;
      use type Interfaces.C.int;

      function C_Bind (Path : Interfaces.C.Strings.chars_ptr) return Interfaces.C.int
        with Import, Convention => C, External_Name => "kostal_test_dgram_bind";

      function C_Recv
        (FD      : Interfaces.C.int;
         Buf     : Interfaces.C.Strings.chars_ptr;
         Buf_Len : Interfaces.C.int) return Interfaces.C.int
        with Import, Convention => C, External_Name => "kostal_test_dgram_recv";

      procedure C_Close
        (FD   : Interfaces.C.int;
         Path : Interfaces.C.Strings.chars_ptr)
        with Import, Convention => C, External_Name => "kostal_test_dgram_close";

      function C_Getpid return Interfaces.C.long
        with Import, Convention => C, External_Name => "kostal_getpid";

      Sock_Path : constant String :=
        "/tmp/kostal_sd_test_" &
        Ada.Strings.Fixed.Trim (Long_Integer'Image (Long_Integer (C_Getpid)), Ada.Strings.Both) &
        ".sock";
      C_Path : Interfaces.C.Strings.chars_ptr := Interfaces.C.Strings.New_String (Sock_Path);
      FD     : Interfaces.C.int := -1;

      function Recv_Msg return String is
         Buf : Interfaces.C.Strings.chars_ptr :=
           Interfaces.C.Strings.New_String ([1 .. 128 => ' ']);
         N   : constant Interfaces.C.int := C_Recv (FD, Buf, 128);
      begin
         if N <= 0 then
            Interfaces.C.Strings.Free (Buf);
            return "";
         end if;
         declare
            S : constant String := Interfaces.C.Strings.Value (Buf);
         begin
            Interfaces.C.Strings.Free (Buf);
            return S;
         end;
      end Recv_Msg;

      procedure Clear_Env is
      begin
         Env.Clear ("NOTIFY_SOCKET");
         Env.Clear ("WATCHDOG_USEC");
         Env.Clear ("WATCHDOG_PID");
      end Clear_Env;
   begin
      Put_Line ("--- systemd sd_notify & Watchdog Tests ---");
      Clear_Env;

      Assert (Monitor.Systemd.Watchdog_Interval_Ms = 0,
              "Watchdog_Interval_Ms is 0 when WATCHDOG_USEC is unset");

      Env.Set ("WATCHDOG_USEC", "60000000");
      Assert (Monitor.Systemd.Watchdog_Interval_Ms = 60_000,
              "Watchdog_Interval_Ms parses WATCHDOG_USEC=60000000 -> 60000 ms");

      Env.Set ("WATCHDOG_PID", "1");
      Assert (Monitor.Systemd.Watchdog_Interval_Ms = 0,
              "Watchdog_Interval_Ms returns 0 when WATCHDOG_PID does not match");

      Env.Set ("WATCHDOG_PID",
               Ada.Strings.Fixed.Trim (Long_Integer'Image (Long_Integer (C_Getpid)), Ada.Strings.Both));
      Assert (Monitor.Systemd.Watchdog_Interval_Ms = 60_000,
              "Watchdog_Interval_Ms matches own WATCHDOG_PID");

      Assert (not Monitor.Systemd.Notify ("READY=1"),
              "Notify returns False safely when NOTIFY_SOCKET is unset");

      FD := C_Bind (C_Path);
      Assert (FD >= 0, "Bound temporary AF_UNIX SOCK_DGRAM test socket");

      Env.Set ("NOTIFY_SOCKET", Sock_Path);
      Monitor.Systemd.Notify_Ready;
      Assert (Recv_Msg = "READY=1", "Notify_Ready delivers READY=1 datagram");

      Monitor.Systemd.Notify_Watchdog;
      Assert (Recv_Msg = "WATCHDOG=1", "Notify_Watchdog delivers WATCHDOG=1 datagram");

      Monitor.Systemd.Notify_Stopping;
      Assert (Recv_Msg = "STOPPING=1", "Notify_Stopping delivers STOPPING=1 datagram");

      C_Close (FD, C_Path);
      Interfaces.C.Strings.Free (C_Path);
      Clear_Env;
   exception
      when others =>
         if FD >= 0 then
            C_Close (FD, C_Path);
         end if;
         Interfaces.C.Strings.Free (C_Path);
         Clear_Env;
         raise;
   end Test_Systemd_Watchdog;

   procedure Dump_Contract_Samples (Out_Path : String) is
      DB_File : constant String := "/tmp/kostal_contract_emit.db";
      W       : Monitor.Database.Writer_Handle;
      Base_Ts : constant Monitor.Time.Timestamp_Ms := 1_766_232_000_000;
      Samples : Ada_JSON.JSON_Array := Ada_JSON.Empty_Array;
      Root    : constant Ada_JSON.JSON_Value := Ada_JSON.Create_Object;

      procedure Rm_Emit_DB is
         procedure Rm (P : String) is
         begin
            if Ada.Directories.Exists (P) then
               Ada.Directories.Delete_File (P);
            end if;
         end Rm;
      begin
         Rm (DB_File);
         Rm (DB_File & "-wal");
         Rm (DB_File & "-shm");
      end Rm_Emit_DB;

      procedure Add_Sample (Schema_Name : String; Label : String; Raw_JSON : String) is
         Parsed : constant Ada_JSON.Read_Result := Ada_JSON.Read (Raw_JSON);
         Entry_Obj : constant Ada_JSON.JSON_Value := Ada_JSON.Create_Object;
      begin
         if not Parsed.Success then
            raise Program_Error with "Invalid JSON emitted for " & Label & ": " & Raw_JSON;
         end if;
         Ada_JSON.Set_Field (Entry_Obj, "schema", Schema_Name);
         Ada_JSON.Set_Field (Entry_Obj, "label", Label);
         Ada_JSON.Set_Field (Entry_Obj, "payload", Parsed.Value);
         Ada_JSON.Append (Samples, Entry_Obj);
      end Add_Sample;

      Inv_Full : constant Inverter_Sample :=
        (Ts_Ms            => Base_Ts,
         AC_Power_W       => 2400.0,
         AC_Voltage_L1_V  => 230.2,
         AC_Voltage_L2_V  => 230.5,
         AC_Voltage_L3_V  => 229.8,
         AC_Current_A     => 10.4,
         AC_Current_L1_A  => 3.5,
         AC_Current_L2_A  => 3.5,
         AC_Current_L3_A  => 3.4,
         AC_Frequency_Hz  => 50.01,
         AC_VA            => 2420.0,
         AC_VAR           => 120.0,
         AC_PF            => 0.992,
         AC_Energy_Wh     => 125_000.0,
         DC_Power_W       => 2850.0,
         DC_Voltage_V     => 510.0,
         DC_Current_A     => 5.6,
         Cabinet_Temp_C   => 38.2,
         Heatsink_Temp_C  => 34.1,
         Op_State         => 4,
         Has_Grid_Metrics => False,
         Has_Storage      => True,
         Bat_SOC_Pct      => 64.5,
         Bat_Power_W      => 300.0,
         Bat_Voltage_V    => 318.0,
         Bat_Current_A    => 0.94,
         Bat_SOH_Pct      => 98.0,
         Bat_Cycles       => 142,
         Bat_Cell_V_Min   => 3.240,
         Bat_Cell_V_Max   => 3.260,
         Bat_Cell_V_Avg   => 3.250,
         Bat_Status       => 2,
         Bat_Alarm        => False,
         MPPT_Count       => 2,
         MPPT_Strings     =>
           [1 => (1, 495.0, 3.0, 1485.0, 4, True),
            2 => (2, 520.0, 2.6, 1365.0, 4, True),
            others => <>],
         RTT_Ms           => 420.0,
         Valid            => True,
         others           => <>);

      Inv_Solo : constant Inverter_Sample :=
        (Ts_Ms            => Base_Ts,
         AC_Power_W       => 1800.0,
         AC_Voltage_L1_V  => 230.0,
         AC_Voltage_L2_V  => 230.0,
         AC_Voltage_L3_V  => 230.0,
         AC_Frequency_Hz  => 50.0,
         DC_Power_W       => 1900.0,
         Has_Grid_Metrics => True,
         Has_Storage      => False,
         Valid            => True,
         others           => <>);

      KSEM_Full : constant KSEM_Sample :=
        (Ts_Ms           => Base_Ts,
         Total_Power_W   => -1150.0,
         Voltage_LN_V    => 230.1,
         Voltage_LL_V    => 398.5,
         Total_Current_A => 5.1,
         Frequency_Hz    => 50.005,
         Total_VA        => 1170.0,
         Total_VAR       => -180.0,
         Total_PF        => -0.983,
         Total_Exp_Wh    => 200_000.0,
         Total_Imp_Wh    => 85_000.0,
         L1              => (-400.0, 230.1, 1.8, 410.0, -60.0, -0.976),
         L2              => (-380.0, 230.3, 1.7, 390.0, -60.0, -0.974),
         L3              => (-370.0, 229.9, 1.6, 370.0, -60.0, -1.0),
         RTT_Ms          => 6.4,
         Valid           => True,
         others          => <>);

      KSEM_Empty : KSEM_Sample;

      Snap_Full : Live_Snapshot :=
        (Now_Ms        => Base_Ts + 5_000,
         Start_Time_Ms => Base_Ts - 60_000,
         Simulate      => True,
         Inverter      => Inv_Full,
         KSEM          => KSEM_Full,
         Inv_Meta      =>
           (Role => To_Unbounded_String ("inverter"),
            Host => To_Unbounded_String ("127.0.0.1"),
            Port => 11502, Unit_Id => 71,
            Manufacturer => To_Unbounded_String ("KOSTAL"),
            Model => To_Unbounded_String ("PLENTICORE plus 10"),
            Serial => To_Unbounded_String ("SIM123"),
            Firmware => To_Unbounded_String ("2.0"),
            Models_CSV => To_Unbounded_String ("1,103,160,802"),
            Discovered => True, Updated_Ms => Base_Ts),
         KSEM_Meta     =>
           (Role => To_Unbounded_String ("ksem"),
            Host => To_Unbounded_String ("127.0.0.1"),
            Port => 10502, Unit_Id => 1,
            Manufacturer => To_Unbounded_String ("KOSTAL"),
            Model => To_Unbounded_String ("KSEM G2"),
            Serial => To_Unbounded_String ("SIM456"),
            Firmware => To_Unbounded_String ("2.5"),
            Models_CSV => To_Unbounded_String ("1,203"),
            Discovered => True, Updated_Ms => Base_Ts),
         Inv_Stats     =>
           (Enabled => True, Connected => True, Total_Polls => 100,
            Error_Count => 0, Last_Poll_Ms => Base_Ts, Last_RTT_Ms => 420.0,
            Effective_Hz => 1.0, Last_Error => Null_Unbounded_String),
         KSEM_Stats    =>
           (Enabled => True, Connected => True, Total_Polls => 500,
            Error_Count => 0, Last_Poll_Ms => Base_Ts, Last_RTT_Ms => 6.4,
            Effective_Hz => 5.0, Last_Error => Null_Unbounded_String),
         Active_Events => 1,
         Derived       => Compute_Derived (Inv_Full, KSEM_Full),
         others        => <>);

      Snap_Solo : constant Live_Snapshot :=
        (Now_Ms        => Base_Ts + 5_000,
         Start_Time_Ms => Base_Ts - 60_000,
         Inverter      => Inv_Solo,
         KSEM          => KSEM_Empty,
         Inv_Stats     => Snap_Full.Inv_Stats,
         KSEM_Stats    => (Enabled => False, Connected => False, others => <>),
         Derived       => Compute_Derived (Inv_Solo, KSEM_Empty),
         others        => <>);

      Ev_Active : constant Event_Record :=
        (Event_UID     => To_Unbounded_String ("ksem:over_voltage:L1:1"),
         Start_Ts_Ms   => Base_Ts,
         End_Ts_Ms     => 0,
         Duration_Ms   => 600,
         Source        => To_Unbounded_String ("ksem"),
         Event_Type    => To_Unbounded_String ("over_voltage"),
         Channel       => To_Unbounded_String ("L1"),
         Severity      => To_Unbounded_String ("warning"),
         Threshold     => 253.0,
         Trigger_Value => 254.2,
         Peak_Value    => 255.1,
         Peak_Ts_Ms    => Base_Ts + 200,
         Unit          => To_Unbounded_String ("V"),
         Active        => True,
         Trace_JSON    => To_Unbounded_String ("[[1766232000000,254.2],[1766232000200,255.1]]"));

      Ev_Cleared : constant Event_Record :=
        (Event_UID     => To_Unbounded_String ("ksem:over_voltage:L1:2"),
         Start_Ts_Ms   => Base_Ts + 10_000,
         End_Ts_Ms     => Base_Ts + 11_000,
         Duration_Ms   => 1_000,
         Source        => To_Unbounded_String ("ksem"),
         Event_Type    => To_Unbounded_String ("over_voltage"),
         Channel       => To_Unbounded_String ("L1"),
         Severity      => To_Unbounded_String ("critical"),
         Threshold     => 253.0,
         Trigger_Value => 265.0,
         Peak_Value    => 266.2,
         Peak_Ts_Ms    => Base_Ts + 10_400,
         Unit          => To_Unbounded_String ("V"),
         Active        => False,
         Trace_JSON    => To_Unbounded_String ("[]"));

      DB_H    : DB_Health_Status :=
        (Writer_Started => True, Writer_OK => True,
         Last_Flush_Mono_Ms => 10_000, Last_Flush_Wall_Ms => Base_Ts,
         Consecutive_Errors => 0, Last_Error => Null_Unbounded_String);
      Healthy : Boolean;
      H_JSON  : Unbounded_String;
      Out_F   : File_Type;
      Thr     : Event_Thresholds;
   begin
      Rm_Emit_DB;
      Monitor.Database.Initialize_Schema (DB_File);
      Monitor.Database.Open_Writer (W, DB_File);

      declare
         Inv_B  : Inverter_Sample_Array (1 .. 4);
         KSEM_B : KSEM_Sample_Array (1 .. 4);
         Ev_B   : constant Event_Record_Array (1 .. 2) := [Ev_Active, Ev_Cleared];
      begin
         for I in 1 .. 4 loop
            Inv_B (I) := Inv_Full;
            Inv_B (I).Ts_Ms := Base_Ts + Integer_64 (I - 1) * 10_000;
            Inv_B (I).AC_Energy_Wh := 125_000.0 + Float (I - 1) * 50.0;
            KSEM_B (I) := KSEM_Full;
            KSEM_B (I).Ts_Ms := Base_Ts + Integer_64 (I - 1) * 10_000;
            KSEM_B (I).Total_Exp_Wh := 200_000.0 + Float (I - 1) * 40.0;
            KSEM_B (I).Total_Imp_Wh := 85_000.0 + Float (I - 1) * 10.0;
         end loop;
         Monitor.Database.Flush_Batch (W, Inv_B, KSEM_B);
         Monitor.Database.Upsert_Events (W, Ev_B);
      end;
      Monitor.Database.Close_Writer (W);

      Add_Sample ("LiveSnapshot", "LiveSnapshot (full PLENTICORE+KSEM)",
                  To_String (Monitor.JSON.Live_Snapshot_JSON (Snap_Full)));
      Add_Sample ("LiveSnapshot", "LiveSnapshot (inverter-only, no KSEM)",
                  To_String (Monitor.JSON.Live_Snapshot_JSON (Snap_Solo)));

      Add_Sample ("WsMessage", "WsMessage (live)",
                  To_String (Monitor.JSON.WS_Live_JSON (Snap_Full)));
      Add_Sample ("WsMessage", "WsMessage (sample inv+ksem)",
                  To_String (Monitor.JSON.WS_Sample_JSON
                               (True, Inv_Full, True, KSEM_Full, Snap_Full.Derived)));
      Add_Sample ("WsMessage", "WsMessage (sample inv-only, no storage)",
                  To_String (Monitor.JSON.WS_Sample_JSON
                               (True, Inv_Solo, False, KSEM_Empty, Snap_Solo.Derived)));
      Add_Sample ("WsMessage", "WsMessage (event active)",
                  To_String (Monitor.JSON.WS_Event_JSON (Ev_Active)));
      Add_Sample ("WsMessage", "WsMessage (event cleared)",
                  To_String (Monitor.JSON.WS_Event_JSON (Ev_Cleared)));

      Add_Sample ("HistoryResponse", "HistoryResponse",
                  To_String (Monitor.Database.Query_History_JSON
                               (DB_File, Base_Ts - 1_000, Base_Ts + 60_000, 100)));
      Add_Sample ("MpptHistoryResponse", "MpptHistoryResponse",
                  To_String (Monitor.Database.Query_MPPT_History_JSON
                               (DB_File, Base_Ts - 1_000, Base_Ts + 60_000, 100)));
      Add_Sample ("KsemPhasesResponse", "KsemPhasesResponse",
                  To_String (Monitor.Database.Query_KSEM_Phases_JSON
                               (DB_File, Base_Ts - 1_000, Base_Ts + 60_000, 100)));
      Add_Sample ("GridQualityResponse", "GridQualityResponse",
                  To_String (Monitor.Database.Query_Grid_Quality_JSON
                               (DB_File, Base_Ts - 1_000, Base_Ts + 60_000)));
      Add_Sample ("EnergySummaryResponse", "EnergySummaryResponse (day)",
                  To_String (Monitor.Database.Query_Energy_Summary_JSON
                               (DB_File, 30, "day")));
      Add_Sample ("EnergySummaryResponse", "EnergySummaryResponse (month)",
                  To_String (Monitor.Database.Query_Energy_Summary_JSON
                               (DB_File, 12, "month")));
      Add_Sample ("EventsResponse", "EventsResponse",
                  To_String (Monitor.Database.Query_Events_JSON
                               (DB_File, Base_Ts - 1_000, Base_Ts + 60_000, 50)));
      Add_Sample ("EventTraceResponse", "EventTraceResponse",
                  To_String (Monitor.Database.Query_Event_Trace_JSON (DB_File, 1)));
      Add_Sample ("SystemStatusResponse", "SystemStatusResponse",
                  To_String (Monitor.JSON.System_Status_JSON
                               (Snap           => Snap_Full,
                                DB             => Monitor.Database.Get_DB_Stats (DB_File),
                                Inv_Int_Ms     => 1_000,
                                Inv_DB_Int_Ms  => 5_000,
                                Inv_Tau_Ms     => 5_000,
                                KSEM_Int_Ms    => 200,
                                KSEM_DB_Int_Ms => 2_000,
                                KSEM_Tau_Ms    => 2_000,
                                DB_Path        => DB_File,
                                Retention_Days => 0,
                                Max_Samples    => 2_000_000,
                                Max_Events     => 10_000,
                                Thresholds     => Thr)));

      Monitor.JSON.Build_Health_JSON (Snap_Full, DB_H, 12_000, 1_000, False, Healthy, H_JSON);
      if not Healthy then
         raise Program_Error with "Expected Healthy=True for ok contract sample";
      end if;
      Add_Sample ("HealthResponse", "HealthResponse (ok)", To_String (H_JSON));

      Snap_Full.KSEM_Stats.Connected := False;
      DB_H.Consecutive_Errors := 0;
      Monitor.JSON.Build_Health_JSON (Snap_Full, DB_H, 12_000, 1_000, False, Healthy, H_JSON);
      if Healthy then
         raise Program_Error with "Expected Healthy=False for degraded contract sample";
      end if;
      Add_Sample ("HealthResponse", "HealthResponse (degraded)", To_String (H_JSON));

      Add_Sample ("ErrorResponse", "ErrorResponse",
                  To_String (Monitor.JSON.Error_JSON ("Unauthorized")));

      Ada_JSON.Set_Field (Root, "samples", Samples);
      Create (Out_F, Out_File, Out_Path);
      Put_Line (Out_F, To_String (Ada_JSON.Write (Root, Compact => True)));
      Close (Out_F);
      Rm_Emit_DB;
   end Dump_Contract_Samples;

begin
   if Ada.Command_Line.Argument_Count = 2
     and then Ada.Command_Line.Argument (1) = "--dump-contract"
   then
      Dump_Contract_Samples (Ada.Command_Line.Argument (2));
      return;
   end if;

   Put_Line ("=== kostal_monitor Integration Tests ===");
   Test_Time_Clock;
   Test_Database;
   Test_Database_Overflow;
   Test_Clock_Jump_And_Migration;
   Test_Long_Term_Rollups;
   Test_Online_Backup;
   Test_Auth;
   Test_Health_JSON;
   Test_Systemd_Watchdog;
   Test_Event_Recorder;
   Test_PT1_Filter;
   Test_Grid_Quality;
   Test_Simulator_Cyclic_Events;
   Test_Prometheus_Metrics;
   Test_Simulator_End_To_End;
   New_Line;
   Put_Line ("All" & Passed'Image & " assertions passed.");
end Test_Kostal_Monitor;
