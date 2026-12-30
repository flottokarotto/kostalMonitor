--  Monitor.Database - Implementation using Ada_Sqlite_Thin
--  Copyright (c) 2026 Florian Fischer
--  SPDX-License-Identifier: MIT

with Ada.Containers.Vectors;
with Ada.Directories;
with Ada.Exceptions;
with Ada.Long_Float_Text_IO;
with Ada.Strings;
with Ada.Strings.Fixed;
with Ada.Text_IO;
with Ada_JSON;
with Monitor.JSON;

package body Monitor.Database is

   use Ada_Sqlite_Thin;
   use Interfaces;
   use type Ada_JSON.JSON_Value_Type;

   procedure Try_Rollback (DB : DB_Descriptor) is
   begin
      Exec (DB, "ROLLBACK;");
   exception
      when E : others =>
         Ada.Text_IO.Put_Line
           (Ada.Text_IO.Standard_Error,
            "[db] rollback failed: " & Ada.Exceptions.Exception_Message (E));
   end Try_Rollback;

   function Safe_File_Size (Path : String) return Unsigned_64 is
   begin
      if Ada.Directories.Exists (Path) then
         return Unsigned_64 (Ada.Directories.Size (Path));
      end if;
      return 0;
   exception
      when others =>
         return 0;
   end Safe_File_Size;

   procedure Bind_Opt_Float
     (Stmt   : Sql_Statement;
      Column : Positive;
      Val    : Float)
   is
   begin
      if Val'Valid and then abs (Val) <= 1.0E18 then
         Bind (Stmt, Column, IEEE_Float_64 (Val));
      else
         Bind_Null (Stmt, Column);
      end if;
   end Bind_Opt_Float;

   function Col_Double (Stmt : Sql_Statement; Col : Natural) return IEEE_Float_64 is
   begin
      if Is_Null (Stmt, Col) then
         return 0.0;
      end if;
      return Column (Stmt, Col);
   end Col_Double;

   function Col_I64 (Stmt : Sql_Statement; Col : Natural) return Integer_64 is
   begin
      if Is_Null (Stmt, Col) then
         return 0;
      end if;
      return Column (Stmt, Col);
   end Col_I64;

   procedure Set_Opt_Col
     (Obj      : Ada_JSON.JSON_Value;
      Name     : String;
      Stmt     : Sql_Statement;
      Col      : Natural;
      Decimals : Natural := 1)
   is
   begin
      if Is_Null (Stmt, Col) then
         Ada_JSON.Set_Field (Obj, Name, Ada_JSON.JSON_Null);
      else
         Monitor.JSON.Set_Safe_Double (Obj, Name, Column (Stmt, Col), Decimals);
      end if;
   end Set_Opt_Col;

   function Fmt_CSV_I64 (Val : Integer_64) return String is
     (Ada.Strings.Fixed.Trim (Val'Image, Ada.Strings.Both));

   function Fmt_CSV_Double (Val : IEEE_Float_64; Decimals : Natural := 3) return String is
      LF : constant Long_Float := Long_Float (Val);
   begin
      if not Val'Valid or else abs (LF) > 1.0E18 then
         return "";
      end if;
      declare
         Buf : String (1 .. 64);
      begin
         Ada.Long_Float_Text_IO.Put (Buf, LF, Aft => Decimals, Exp => 0);
         return Ada.Strings.Fixed.Trim (Buf, Ada.Strings.Both);
      end;
   exception
      when Constraint_Error =>
         return "";
   end Fmt_CSV_Double;

   procedure Open_Read_Only (DB : out DB_Descriptor; DB_Path : String) is
   begin
      Open_V2
        (DB           => DB,
         Path         => DB_Path,
         Flags        => SQLITE_OPEN_READONLY,
         Busy_Timeout => 5000);
   end Open_Read_Only;

   -----------------------
   -- Initialize_Schema --
   -----------------------

   procedure Initialize_Schema (DB_Path : String) is
      DB  : DB_Descriptor := null;

      Inv_Cols_DDL : constant String :=
        "  id INTEGER PRIMARY KEY," &
        "  ts_ms INTEGER NOT NULL," &
        "  ac_power_w REAL," &
        "  ac_voltage_l1 REAL," &
        "  ac_voltage_l2 REAL," &
        "  ac_voltage_l3 REAL," &
        "  ac_current_a REAL," &
        "  ac_freq_hz REAL," &
        "  ac_va REAL," &
        "  ac_var REAL," &
        "  ac_pf REAL," &
        "  ac_energy_wh REAL," &
        "  dc_power_w REAL," &
        "  dc_voltage_v REAL," &
        "  dc_current_a REAL," &
        "  cabinet_temp_c REAL," &
        "  heatsink_temp_c REAL," &
        "  op_state INTEGER," &
        "  bat_soc_pct REAL," &
        "  bat_power_w REAL," &
        "  bat_voltage_v REAL," &
        "  bat_current_a REAL," &
        "  bat_soh_pct REAL," &
        "  bat_cycles INTEGER," &
        "  bat_cell_v_min REAL," &
        "  bat_cell_v_max REAL," &
        "  bat_status INTEGER," &
        "  bat_alarm INTEGER," &
        "  rtt_ms REAL";

      MPPT_Cols_DDL : constant String :=
        "  sample_id INTEGER NOT NULL," &
        "  ts_ms INTEGER NOT NULL," &
        "  string_id INTEGER NOT NULL," &
        "  voltage_v REAL," &
        "  current_a REAL," &
        "  power_w REAL," &
        "  state INTEGER," &
        "  PRIMARY KEY (sample_id, string_id)";

      KSEM_Cols_DDL : constant String :=
        "  id INTEGER PRIMARY KEY," &
        "  ts_ms INTEGER NOT NULL," &
        "  total_power_w REAL," &
        "  voltage_ln_v REAL," &
        "  voltage_ll_v REAL," &
        "  total_current_a REAL," &
        "  freq_hz REAL," &
        "  total_va REAL," &
        "  total_var REAL," &
        "  total_pf REAL," &
        "  total_exp_wh REAL," &
        "  total_imp_wh REAL," &
        "  l1_power_w REAL," &
        "  l2_power_w REAL," &
        "  l3_power_w REAL," &
        "  l1_voltage_v REAL," &
        "  l2_voltage_v REAL," &
        "  l3_voltage_v REAL," &
        "  l1_current_a REAL," &
        "  l2_current_a REAL," &
        "  l3_current_a REAL," &
        "  l1_pf REAL," &
        "  l2_pf REAL," &
        "  l3_pf REAL," &
        "  rtt_ms REAL";

      Inv_Col_Names : constant String :=
        "ts_ms,ac_power_w,ac_voltage_l1,ac_voltage_l2,ac_voltage_l3," &
        "ac_current_a,ac_freq_hz,ac_va,ac_var,ac_pf,ac_energy_wh," &
        "dc_power_w,dc_voltage_v,dc_current_a,cabinet_temp_c,heatsink_temp_c," &
        "op_state,bat_soc_pct,bat_power_w,bat_voltage_v,bat_current_a," &
        "bat_soh_pct,bat_cycles,bat_cell_v_min,bat_cell_v_max,bat_status,bat_alarm,rtt_ms";

      KSEM_Col_Names : constant String :=
        "ts_ms,total_power_w,voltage_ln_v,voltage_ll_v,total_current_a," &
        "freq_hz,total_va,total_var,total_pf,total_exp_wh,total_imp_wh," &
        "l1_power_w,l2_power_w,l3_power_w,l1_voltage_v,l2_voltage_v,l3_voltage_v," &
        "l1_current_a,l2_current_a,l3_current_a,l1_pf,l2_pf,l3_pf,rtt_ms";
   begin
      Open (DB, DB_Path, Busy_Timeout => 5000);
      Exec (DB, "PRAGMA journal_mode = WAL;");
      Exec (DB, "PRAGMA synchronous = NORMAL;");
      Exec (DB, "PRAGMA temp_store = MEMORY;");
      Exec (DB, "PRAGMA cache_size = -16000;");
      Exec (DB, "PRAGMA foreign_keys = ON;");

      Exec (DB,
        "CREATE TABLE IF NOT EXISTS devices (" &
        "  role TEXT PRIMARY KEY," &
        "  host TEXT," &
        "  port INTEGER," &
        "  unit_id INTEGER," &
        "  manufacturer TEXT," &
        "  model TEXT," &
        "  serial TEXT," &
        "  firmware TEXT," &
        "  models_csv TEXT," &
        "  updated_ms INTEGER" &
        ");");

      if Get_Schema_User_Version (DB) = "1" then
         Exec (DB, "BEGIN IMMEDIATE;");
         begin
            Exec (DB, "CREATE TABLE inverter_samples_v2 (" & Inv_Cols_DDL & ");");
            Exec (DB,
              "INSERT INTO inverter_samples_v2 (" & Inv_Col_Names & ") " &
              "SELECT " & Inv_Col_Names & " FROM inverter_samples ORDER BY ts_ms ASC;");

            Exec (DB, "CREATE TABLE mppt_samples_v2 (" & MPPT_Cols_DDL & ") WITHOUT ROWID;");
            Exec (DB,
              "INSERT INTO mppt_samples_v2 (sample_id,ts_ms,string_id,voltage_v,current_a,power_w,state) " &
              "SELECT i.id,m.ts_ms,m.string_id,m.voltage_v,m.current_a,m.power_w,m.state " &
              "FROM mppt_samples m JOIN inverter_samples_v2 i ON i.ts_ms = m.ts_ms " &
              "ORDER BY i.id ASC, m.string_id ASC;");

            Exec (DB, "CREATE TABLE ksem_samples_v2 (" & KSEM_Cols_DDL & ");");
            Exec (DB,
              "INSERT INTO ksem_samples_v2 (" & KSEM_Col_Names & ") " &
              "SELECT " & KSEM_Col_Names & " FROM ksem_samples ORDER BY ts_ms ASC;");

            Exec (DB, "DROP TABLE mppt_samples;");
            Exec (DB, "DROP TABLE inverter_samples;");
            Exec (DB, "DROP TABLE ksem_samples;");

            Exec (DB, "ALTER TABLE inverter_samples_v2 RENAME TO inverter_samples;");
            Exec (DB, "ALTER TABLE mppt_samples_v2 RENAME TO mppt_samples;");
            Exec (DB, "ALTER TABLE ksem_samples_v2 RENAME TO ksem_samples;");

            Exec (DB, "CREATE INDEX IF NOT EXISTS idx_inverter_ts ON inverter_samples (ts_ms);");
            Exec (DB, "CREATE INDEX IF NOT EXISTS idx_mppt_ts ON mppt_samples (ts_ms, string_id);");
            Exec (DB, "CREATE INDEX IF NOT EXISTS idx_ksem_ts ON ksem_samples (ts_ms);");
            Exec (DB, "COMMIT;");
         exception
            when others =>
               Try_Rollback (DB);
               raise;
         end;
      else
         Exec (DB, "CREATE TABLE IF NOT EXISTS inverter_samples (" & Inv_Cols_DDL & ");");
         Exec (DB, "CREATE TABLE IF NOT EXISTS mppt_samples (" & MPPT_Cols_DDL & ") WITHOUT ROWID;");
         Exec (DB, "CREATE TABLE IF NOT EXISTS ksem_samples (" & KSEM_Cols_DDL & ");");
         Exec (DB, "CREATE INDEX IF NOT EXISTS idx_inverter_ts ON inverter_samples (ts_ms);");
         Exec (DB, "CREATE INDEX IF NOT EXISTS idx_mppt_ts ON mppt_samples (ts_ms, string_id);");
         Exec (DB, "CREATE INDEX IF NOT EXISTS idx_ksem_ts ON ksem_samples (ts_ms);");
      end if;

      --  Schema v3: Power-quality & system event recorder table
      Exec (DB,
        "CREATE TABLE IF NOT EXISTS events (" &
        "  id INTEGER PRIMARY KEY," &
        "  event_uid TEXT UNIQUE NOT NULL," &
        "  start_ts_ms INTEGER NOT NULL," &
        "  end_ts_ms INTEGER," &
        "  duration_ms INTEGER NOT NULL DEFAULT 0," &
        "  source TEXT NOT NULL," &
        "  event_type TEXT NOT NULL," &
        "  channel TEXT NOT NULL," &
        "  severity TEXT NOT NULL," &
        "  threshold REAL," &
        "  trigger_value REAL," &
        "  peak_value REAL," &
        "  peak_ts_ms INTEGER," &
        "  unit TEXT," &
        "  active INTEGER NOT NULL DEFAULT 1," &
        "  trace_json TEXT" &
        ");");
      Exec (DB, "CREATE INDEX IF NOT EXISTS idx_events_start ON events (start_ts_ms);");
      declare
         Now_Ms : constant Monitor.Time.Timestamp_Ms := Monitor.Time.Now_Ms;
         Stmt   : Sql_Statement := null;
      begin
         Prepare
           (DB,
            "UPDATE events " &
            "SET active = 0, " &
            "    end_ts_ms = CASE WHEN ? >= start_ts_ms THEN ? ELSE start_ts_ms END, " &
            "    duration_ms = CASE " &
            "      WHEN ? >= start_ts_ms THEN MAX(duration_ms, ? - start_ts_ms) " &
            "      ELSE duration_ms " &
            "    END " &
            "WHERE active = 1;",
            Stmt);
         Bind (Stmt, 1, Now_Ms);
         Bind (Stmt, 2, Now_Ms);
         Bind (Stmt, 3, Now_Ms);
         Bind (Stmt, 4, Now_Ms);
         declare
            Dummy : constant Integer := Step (Stmt);
            pragma Unreferenced (Dummy);
         begin
            null;
         end;
         Finalize (Stmt);
      exception
         when others =>
            Finalize (Stmt);
            raise;
      end;
      Exec (DB, "PRAGMA user_version = 3;");

      Close (DB);
   exception
      when others =>
         Close (DB);
         raise;
   end Initialize_Schema;

   function Count_Table (DB : DB_Descriptor; Table_SQL : String) return Unsigned_64 is
      Stmt : Sql_Statement := null;
      Cnt  : Unsigned_64 := 0;
   begin
      Prepare (DB, Table_SQL, Stmt);
      if Step (Stmt) = SQLITE_ROW then
         Cnt := Unsigned_64 (Integer_64'Max (0, Col_I64 (Stmt, 0)));
      end if;
      Finalize (Stmt);
      return Cnt;
   exception
      when others =>
         Finalize (Stmt);
         raise;
   end Count_Table;

   -----------------
   -- Open_Writer --
   -----------------

   procedure Open_Writer (H : out Writer_Handle; DB_Path : String) is
   begin
      Open (H.DB, DB_Path, Busy_Timeout => 5000);
      Exec (H.DB, "PRAGMA journal_mode = WAL;");
      Exec (H.DB, "PRAGMA synchronous = NORMAL;");
      Exec (H.DB, "PRAGMA temp_store = MEMORY;");
      Exec (H.DB, "PRAGMA cache_size = -16000;");

      Prepare
        (H.DB,
         "INSERT INTO inverter_samples (" &
         "ts_ms,ac_power_w,ac_voltage_l1,ac_voltage_l2,ac_voltage_l3," &
         "ac_current_a,ac_freq_hz,ac_va,ac_var,ac_pf,ac_energy_wh," &
         "dc_power_w,dc_voltage_v,dc_current_a,cabinet_temp_c,heatsink_temp_c," &
         "op_state,bat_soc_pct,bat_power_w,bat_voltage_v,bat_current_a," &
         "bat_soh_pct,bat_cycles,bat_cell_v_min,bat_cell_v_max,bat_status,bat_alarm,rtt_ms" &
         ") VALUES (" &
         "?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?);",
         H.Stmt_Inv);

      Prepare
        (H.DB,
         "INSERT INTO mppt_samples (sample_id,ts_ms,string_id,voltage_v,current_a,power_w,state) " &
         "VALUES (?,?,?,?,?,?,?);",
         H.Stmt_MPPT);

      Prepare
        (H.DB,
         "INSERT INTO ksem_samples (" &
         "ts_ms,total_power_w,voltage_ln_v,voltage_ll_v,total_current_a," &
         "freq_hz,total_va,total_var,total_pf,total_exp_wh,total_imp_wh," &
         "l1_power_w,l2_power_w,l3_power_w,l1_voltage_v,l2_voltage_v,l3_voltage_v," &
         "l1_current_a,l2_current_a,l3_current_a,l1_pf,l2_pf,l3_pf,rtt_ms" &
         ") VALUES (" &
         "?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?);",
         H.Stmt_KSEM);

      Prepare
        (H.DB,
         "INSERT OR REPLACE INTO devices VALUES (?,?,?,?,?,?,?,?,?,?);",
         H.Stmt_Dev);

      Prepare
        (H.DB,
         "INSERT INTO events (" &
         "event_uid,start_ts_ms,end_ts_ms,duration_ms,source,event_type,channel," &
         "severity,threshold,trigger_value,peak_value,peak_ts_ms,unit,active,trace_json" &
         ") VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?,?) " &
         "ON CONFLICT(event_uid) DO UPDATE SET " &
         "end_ts_ms = excluded.end_ts_ms," &
         "duration_ms = excluded.duration_ms," &
         "severity = excluded.severity," &
         "peak_value = excluded.peak_value," &
         "peak_ts_ms = excluded.peak_ts_ms," &
         "active = excluded.active," &
         "trace_json = COALESCE(excluded.trace_json, events.trace_json);",
         H.Stmt_Event);

      H.Inv_Rows   := Count_Table (H.DB, "SELECT COUNT(*) FROM inverter_samples;");
      H.KSEM_Rows  := Count_Table (H.DB, "SELECT COUNT(*) FROM ksem_samples;");
      H.Event_Rows := Count_Table (H.DB, "SELECT COUNT(*) FROM events;");
   exception
      when others =>
         Close_Writer (H);
         raise;
   end Open_Writer;

   ------------------
   -- Close_Writer --
   ------------------

   procedure Close_Writer (H : in out Writer_Handle) is
   begin
      Finalize (H.Stmt_Inv);
      Finalize (H.Stmt_MPPT);
      Finalize (H.Stmt_KSEM);
      Finalize (H.Stmt_Dev);
      Finalize (H.Stmt_Event);
      if H.DB /= null then
         begin
            Exec (H.DB, "PRAGMA wal_checkpoint(TRUNCATE);");
         exception
            when E : others =>
               Ada.Text_IO.Put_Line
                 (Ada.Text_IO.Standard_Error,
                  "[db] wal_checkpoint warning: " & Ada.Exceptions.Exception_Message (E));
         end;
         Close (H.DB);
      end if;
   end Close_Writer;

   -------------------
   -- Upsert_Device --
   -------------------

   procedure Upsert_Device (H : Writer_Handle; Meta : Device_Metadata) is
      Dummy : Integer;
      pragma Unreferenced (Dummy);
   begin
      Reset (H.Stmt_Dev);
      Clear_Bindings (H.Stmt_Dev);
      Bind (H.Stmt_Dev, 1, Meta.Role);
      Bind (H.Stmt_Dev, 2, Meta.Host);
      Bind (H.Stmt_Dev, 3, Meta.Port);
      Bind (H.Stmt_Dev, 4, Meta.Unit_Id);
      Bind (H.Stmt_Dev, 5, Meta.Manufacturer);
      Bind (H.Stmt_Dev, 6, Meta.Model);
      Bind (H.Stmt_Dev, 7, Meta.Serial);
      Bind (H.Stmt_Dev, 8, Meta.Firmware);
      Bind (H.Stmt_Dev, 9, Meta.Models_CSV);
      Bind (H.Stmt_Dev, 10, Meta.Updated_Ms);
      Dummy := Step (H.Stmt_Dev);
      Reset (H.Stmt_Dev);
   end Upsert_Device;

   -----------------
   -- Flush_Batch --
   -----------------

   procedure Flush_Batch
     (H          : in out Writer_Handle;
      Inv_Batch  : Inverter_Sample_Array;
      KSEM_Batch : KSEM_Sample_Array)
   is
      Dummy    : Integer;
      Inv_Add  : Unsigned_64 := 0;
      KSEM_Add : Unsigned_64 := 0;
      pragma Unreferenced (Dummy);
   begin
      if Inv_Batch'Length = 0 and then KSEM_Batch'Length = 0 then
         return;
      end if;

      Exec (H.DB, "BEGIN IMMEDIATE;");
      begin
         for S of Inv_Batch loop
            if S.Valid then
               Reset (H.Stmt_Inv);
               Clear_Bindings (H.Stmt_Inv);
               Bind (H.Stmt_Inv, 1, S.Ts_Ms);
               Bind_Opt_Float (H.Stmt_Inv, 2, S.AC_Power_W);
               if S.Has_Grid_Metrics then
                  Bind_Opt_Float (H.Stmt_Inv, 3, S.AC_Voltage_L1_V);
                  Bind_Opt_Float (H.Stmt_Inv, 4, S.AC_Voltage_L2_V);
                  Bind_Opt_Float (H.Stmt_Inv, 5, S.AC_Voltage_L3_V);
                  Bind_Opt_Float (H.Stmt_Inv, 7, S.AC_Frequency_Hz);
               else
                  Bind_Null (H.Stmt_Inv, 3);
                  Bind_Null (H.Stmt_Inv, 4);
                  Bind_Null (H.Stmt_Inv, 5);
                  Bind_Null (H.Stmt_Inv, 7);
               end if;
               Bind_Opt_Float (H.Stmt_Inv, 6, S.AC_Current_A);
               Bind_Opt_Float (H.Stmt_Inv, 8, S.AC_VA);
               Bind_Opt_Float (H.Stmt_Inv, 9, S.AC_VAR);
               Bind_Opt_Float (H.Stmt_Inv, 10, S.AC_PF);
               Bind_Opt_Float (H.Stmt_Inv, 11, S.AC_Energy_Wh);
               Bind_Opt_Float (H.Stmt_Inv, 12, S.DC_Power_W);
               Bind_Opt_Float (H.Stmt_Inv, 13, S.DC_Voltage_V);
               Bind_Opt_Float (H.Stmt_Inv, 14, S.DC_Current_A);
               Bind_Opt_Float (H.Stmt_Inv, 15, S.Cabinet_Temp_C);
               Bind_Opt_Float (H.Stmt_Inv, 16, S.Heatsink_Temp_C);
               Bind (H.Stmt_Inv, 17, S.Op_State);
               if S.Has_Storage then
                  Bind_Opt_Float (H.Stmt_Inv, 18, S.Bat_SOC_Pct);
                  Bind_Opt_Float (H.Stmt_Inv, 19, S.Bat_Power_W);
                  Bind_Opt_Float (H.Stmt_Inv, 20, S.Bat_Voltage_V);
                  Bind_Opt_Float (H.Stmt_Inv, 21, S.Bat_Current_A);
                  Bind_Opt_Float (H.Stmt_Inv, 22, S.Bat_SOH_Pct);
                  Bind (H.Stmt_Inv, 23, S.Bat_Cycles);
                  Bind_Opt_Float (H.Stmt_Inv, 24, S.Bat_Cell_V_Min);
                  Bind_Opt_Float (H.Stmt_Inv, 25, S.Bat_Cell_V_Max);
                  Bind (H.Stmt_Inv, 26, S.Bat_Status);
                  Bind (H.Stmt_Inv, 27, S.Bat_Alarm);
               else
                  for C in 18 .. 27 loop
                     Bind_Null (H.Stmt_Inv, C);
                  end loop;
               end if;
               Bind_Opt_Float (H.Stmt_Inv, 28, S.RTT_Ms);
               Dummy := Step (H.Stmt_Inv);
               Inv_Add := Inv_Add + 1;

               declare
                  Sample_Id : constant Integer_64 := Last_Insert_Rowid (H.DB);
               begin
                  for I in 1 .. Natural'Min (S.MPPT_Count, Max_MPPT_Strings) loop
                     if S.MPPT_Strings (I).Valid then
                        Reset (H.Stmt_MPPT);
                        Clear_Bindings (H.Stmt_MPPT);
                        Bind (H.Stmt_MPPT, 1, Sample_Id);
                        Bind (H.Stmt_MPPT, 2, S.Ts_Ms);
                        Bind (H.Stmt_MPPT, 3, S.MPPT_Strings (I).String_ID);
                        Bind_Opt_Float (H.Stmt_MPPT, 4, S.MPPT_Strings (I).Voltage_V);
                        Bind_Opt_Float (H.Stmt_MPPT, 5, S.MPPT_Strings (I).Current_A);
                        Bind_Opt_Float (H.Stmt_MPPT, 6, S.MPPT_Strings (I).Power_W);
                        Bind (H.Stmt_MPPT, 7, S.MPPT_Strings (I).State);
                        Dummy := Step (H.Stmt_MPPT);
                     end if;
                  end loop;
               end;
            end if;
         end loop;

         for K of KSEM_Batch loop
            if K.Valid then
               Reset (H.Stmt_KSEM);
               Clear_Bindings (H.Stmt_KSEM);
               Bind (H.Stmt_KSEM, 1, K.Ts_Ms);
               Bind_Opt_Float (H.Stmt_KSEM, 2, K.Total_Power_W);
               Bind_Opt_Float (H.Stmt_KSEM, 3, K.Voltage_LN_V);
               Bind_Opt_Float (H.Stmt_KSEM, 4, K.Voltage_LL_V);
               Bind_Opt_Float (H.Stmt_KSEM, 5, K.Total_Current_A);
               Bind_Opt_Float (H.Stmt_KSEM, 6, K.Frequency_Hz);
               Bind_Opt_Float (H.Stmt_KSEM, 7, K.Total_VA);
               Bind_Opt_Float (H.Stmt_KSEM, 8, K.Total_VAR);
               Bind_Opt_Float (H.Stmt_KSEM, 9, K.Total_PF);
               Bind_Opt_Float (H.Stmt_KSEM, 10, K.Total_Exp_Wh);
               Bind_Opt_Float (H.Stmt_KSEM, 11, K.Total_Imp_Wh);
               Bind_Opt_Float (H.Stmt_KSEM, 12, K.L1.Power_W);
               Bind_Opt_Float (H.Stmt_KSEM, 13, K.L2.Power_W);
               Bind_Opt_Float (H.Stmt_KSEM, 14, K.L3.Power_W);
               Bind_Opt_Float (H.Stmt_KSEM, 15, K.L1.Voltage_V);
               Bind_Opt_Float (H.Stmt_KSEM, 16, K.L2.Voltage_V);
               Bind_Opt_Float (H.Stmt_KSEM, 17, K.L3.Voltage_V);
               Bind_Opt_Float (H.Stmt_KSEM, 18, K.L1.Current_A);
               Bind_Opt_Float (H.Stmt_KSEM, 19, K.L2.Current_A);
               Bind_Opt_Float (H.Stmt_KSEM, 20, K.L3.Current_A);
               Bind_Opt_Float (H.Stmt_KSEM, 21, K.L1.PF);
               Bind_Opt_Float (H.Stmt_KSEM, 22, K.L2.PF);
               Bind_Opt_Float (H.Stmt_KSEM, 23, K.L3.PF);
               Bind_Opt_Float (H.Stmt_KSEM, 24, K.RTT_Ms);
               Dummy := Step (H.Stmt_KSEM);
               KSEM_Add := KSEM_Add + 1;
            end if;
         end loop;

         Exec (H.DB, "COMMIT;");
         H.Inv_Rows  := H.Inv_Rows + Inv_Add;
         H.KSEM_Rows := H.KSEM_Rows + KSEM_Add;
      exception
         when others =>
            Try_Rollback (H.DB);
            raise;
      end;
   end Flush_Batch;

   -------------------
   -- Upsert_Events --
   -------------------

   procedure Upsert_Events
     (H     : in out Writer_Handle;
      Batch : Event_Record_Array)
   is
      Dummy : Integer;
      pragma Unreferenced (Dummy);
   begin
      if Batch'Length = 0 then
         return;
      end if;

      Exec (H.DB, "BEGIN IMMEDIATE;");
      begin
         for Ev of Batch loop
            Reset (H.Stmt_Event);
            Clear_Bindings (H.Stmt_Event);
            Bind (H.Stmt_Event, 1, Ev.Event_UID);
            Bind (H.Stmt_Event, 2, Ev.Start_Ts_Ms);
            if Ev.End_Ts_Ms > 0 then
               Bind (H.Stmt_Event, 3, Ev.End_Ts_Ms);
            else
               Bind_Null (H.Stmt_Event, 3);
            end if;
            Bind (H.Stmt_Event, 4, Ev.Duration_Ms);
            Bind (H.Stmt_Event, 5, Ev.Source);
            Bind (H.Stmt_Event, 6, Ev.Event_Type);
            Bind (H.Stmt_Event, 7, Ev.Channel);
            Bind (H.Stmt_Event, 8, Ev.Severity);
            Bind_Opt_Float (H.Stmt_Event, 9, Ev.Threshold);
            Bind_Opt_Float (H.Stmt_Event, 10, Ev.Trigger_Value);
            Bind_Opt_Float (H.Stmt_Event, 11, Ev.Peak_Value);
            if Ev.Peak_Ts_Ms > 0 then
               Bind (H.Stmt_Event, 12, Ev.Peak_Ts_Ms);
            else
               Bind_Null (H.Stmt_Event, 12);
            end if;
            Bind (H.Stmt_Event, 13, Ev.Unit);
            Bind (H.Stmt_Event, 14, Ev.Active);
            if Length (Ev.Trace_JSON) > 0 then
               Bind (H.Stmt_Event, 15, Ev.Trace_JSON);
            else
               Bind_Null (H.Stmt_Event, 15);
            end if;
            Dummy := Step (H.Stmt_Event);
         end loop;
         Exec (H.DB, "COMMIT;");
         H.Event_Rows := Count_Table (H.DB, "SELECT COUNT(*) FROM events;");
      exception
         when others =>
            Try_Rollback (H.DB);
            raise;
      end;
   end Upsert_Events;

   ------------------------
   -- Enforce_Max_Events --
   ------------------------

   procedure Enforce_Max_Events
     (H          : in out Writer_Handle;
      Max_Events : Natural)
   is
      Limit  : constant Unsigned_64 := Unsigned_64 (Max_Events);
      Actual : Unsigned_64;
      Excess : Unsigned_64;
      Cutoff : Integer_64 := 0;
      Have_C : Boolean := False;
      Stmt   : Sql_Statement := null;
      Dummy  : Integer;
      pragma Unreferenced (Dummy);
   begin
      if Max_Events = 0 or else H.Event_Rows <= Limit then
         return;
      end if;

      Actual := Count_Table (H.DB, "SELECT COUNT(*) FROM events;");
      if Actual <= Limit then
         H.Event_Rows := Actual;
         return;
      end if;

      Excess := Actual - Limit;
      Prepare (H.DB, "SELECT id FROM events ORDER BY id ASC LIMIT 1 OFFSET ?;", Stmt);
      Bind (Stmt, 1, Integer_64 (Excess - 1));
      if Step (Stmt) = SQLITE_ROW then
         Cutoff := Col_I64 (Stmt, 0);
         Have_C := True;
      end if;
      Finalize (Stmt);

      if Have_C then
         Prepare (H.DB, "DELETE FROM events WHERE id <= ?;", Stmt);
         Bind (Stmt, 1, Cutoff);
         Dummy := Step (Stmt);
         Finalize (Stmt);
         H.Event_Rows := Limit;
      else
         H.Event_Rows := Actual;
      end if;
   exception
      when others =>
         Finalize (Stmt);
         raise;
   end Enforce_Max_Events;

   --------------------
   -- Prune_Old_Data --
   --------------------

   procedure Prune_Old_Data
     (H         : in out Writer_Handle;
      Cutoff_Ms : Monitor.Time.Timestamp_Ms)
   is
      Stmt  : Sql_Statement := null;
      Dummy : Integer;
      pragma Unreferenced (Dummy);
   begin
      Prepare (H.DB, "DELETE FROM mppt_samples WHERE ts_ms < ?;", Stmt);
      Bind (Stmt, 1, Cutoff_Ms);
      Dummy := Step (Stmt);
      Finalize (Stmt);

      Prepare (H.DB, "DELETE FROM inverter_samples WHERE ts_ms < ?;", Stmt);
      Bind (Stmt, 1, Cutoff_Ms);
      Dummy := Step (Stmt);
      Finalize (Stmt);

      Prepare (H.DB, "DELETE FROM ksem_samples WHERE ts_ms < ?;", Stmt);
      Bind (Stmt, 1, Cutoff_Ms);
      Dummy := Step (Stmt);
      Finalize (Stmt);

      Prepare (H.DB, "DELETE FROM events WHERE start_ts_ms < ? AND active = 0;", Stmt);
      Bind (Stmt, 1, Cutoff_Ms);
      Dummy := Step (Stmt);
      Finalize (Stmt);

      H.Inv_Rows   := Count_Table (H.DB, "SELECT COUNT(*) FROM inverter_samples;");
      H.KSEM_Rows  := Count_Table (H.DB, "SELECT COUNT(*) FROM ksem_samples;");
      H.Event_Rows := Count_Table (H.DB, "SELECT COUNT(*) FROM events;");
   exception
      when others =>
         Finalize (Stmt);
         raise;
   end Prune_Old_Data;

   -------------------------
   -- Enforce_Max_Samples --
   -------------------------

   procedure Enforce_Max_Samples
     (H           : in out Writer_Handle;
      Max_Samples : Natural)
   is
      Limit : constant Unsigned_64 := Unsigned_64 (Max_Samples);

      procedure Trim_Table
        (Count_SQL  : String;
         Cutoff_SQL : String;
         Del_SQL_1  : String;
         Del_SQL_2  : String;
         Cached     : in out Unsigned_64)
      is
         Actual : Unsigned_64;
         Excess : Unsigned_64;
         Cutoff : Integer_64 := 0;
         Have_C : Boolean := False;
         Stmt   : Sql_Statement := null;
         Dummy  : Integer;
         pragma Unreferenced (Dummy);
      begin
         if Cached <= Limit then
            return;
         end if;

         Actual := Count_Table (H.DB, Count_SQL);
         if Actual <= Limit then
            Cached := Actual;
            return;
         end if;

         Excess := Actual - Limit;
         Prepare (H.DB, Cutoff_SQL, Stmt);
         Bind (Stmt, 1, Integer_64 (Excess - 1));
         if Step (Stmt) = SQLITE_ROW then
            Cutoff := Col_I64 (Stmt, 0);
            Have_C := True;
         end if;
         Finalize (Stmt);

         if not Have_C then
            Cached := Actual;
            return;
         end if;

         Exec (H.DB, "BEGIN IMMEDIATE;");
         begin
            if Del_SQL_1'Length > 0 then
               Prepare (H.DB, Del_SQL_1, Stmt);
               Bind (Stmt, 1, Cutoff);
               Dummy := Step (Stmt);
               Finalize (Stmt);
            end if;

            Prepare (H.DB, Del_SQL_2, Stmt);
            Bind (Stmt, 1, Cutoff);
            Dummy := Step (Stmt);
            Finalize (Stmt);

            Exec (H.DB, "COMMIT;");
            Cached := Limit;
         exception
            when others =>
               Finalize (Stmt);
               Try_Rollback (H.DB);
               raise;
         end;
      exception
         when others =>
            Finalize (Stmt);
            raise;
      end Trim_Table;
   begin
      if Max_Samples = 0 then
         return;
      end if;

      Trim_Table
        (Count_SQL  => "SELECT COUNT(*) FROM inverter_samples;",
         Cutoff_SQL => "SELECT id FROM inverter_samples ORDER BY id ASC LIMIT 1 OFFSET ?;",
         Del_SQL_1  => "DELETE FROM mppt_samples WHERE sample_id <= ?;",
         Del_SQL_2  => "DELETE FROM inverter_samples WHERE id <= ?;",
         Cached     => H.Inv_Rows);

      Trim_Table
        (Count_SQL  => "SELECT COUNT(*) FROM ksem_samples;",
         Cutoff_SQL => "SELECT id FROM ksem_samples ORDER BY id ASC LIMIT 1 OFFSET ?;",
         Del_SQL_1  => "",
         Del_SQL_2  => "DELETE FROM ksem_samples WHERE id <= ?;",
         Cached     => H.KSEM_Rows);
   end Enforce_Max_Samples;

   ------------------------
   -- Query_History_JSON --
   ------------------------

   function Query_History_JSON
     (DB_Path     : String;
      From_Ms     : Monitor.Time.Timestamp_Ms;
      To_Ms       : Monitor.Time.Timestamp_Ms;
      Max_Buckets : Positive := 400) return Unbounded_String
   is
      type Inv_Bucket is record
         Ts_Ms       : Integer_64 := 0;
         AC_W        : IEEE_Float_64 := 0.0;
         DC_W        : IEEE_Float_64 := 0.0;
         DC_Min_W    : IEEE_Float_64 := 0.0;
         DC_Max_W    : IEEE_Float_64 := 0.0;
         Bat_W       : IEEE_Float_64 := 0.0;
         Bat_SOC     : IEEE_Float_64 := 0.0;
         Has_Bat     : Boolean := False;
         Temp_C      : IEEE_Float_64 := 0.0;
         Freq_Hz     : IEEE_Float_64 := 0.0;
      end record;

      type KSEM_Bucket is record
         Ts_Ms      : Integer_64 := 0;
         Grid_W     : IEEE_Float_64 := 0.0;
         Grid_Min_W : IEEE_Float_64 := 0.0;
         Grid_Max_W : IEEE_Float_64 := 0.0;
         Freq_Hz    : IEEE_Float_64 := 0.0;
      end record;

      package Inv_Vec is new Ada.Containers.Vectors (Positive, Inv_Bucket);
      package KSEM_Vec is new Ada.Containers.Vectors (Positive, KSEM_Bucket);

      DB        : DB_Descriptor := null;
      Stmt      : Sql_Statement := null;
      Span_Ms   : constant Integer_64 := Integer_64'Max (1, To_Ms - From_Ms);
      Bucket_Ms : Integer_64 := Integer_64'Max (1, Span_Ms / Integer_64 (Max_Buckets));
      Inv_List  : Inv_Vec.Vector;
      KSEM_List : KSEM_Vec.Vector;
      Out_S     : Unbounded_String;
   begin
      Open_Read_Only (DB, DB_Path);

      --  Use raw sub-second resolution for short windows with modest row counts
      if Span_Ms <= 300_000 then
         declare
            Inv_Cnt  : Integer_64 := 0;
            KSEM_Cnt : Integer_64 := 0;
         begin
            Prepare (DB, "SELECT COUNT(*) FROM inverter_samples WHERE ts_ms BETWEEN ? AND ?;", Stmt);
            Bind (Stmt, 1, From_Ms);
            Bind (Stmt, 2, To_Ms);
            if Step (Stmt) = SQLITE_ROW then
               Inv_Cnt := Col_I64 (Stmt, 0);
            end if;
            Finalize (Stmt);

            Prepare (DB, "SELECT COUNT(*) FROM ksem_samples WHERE ts_ms BETWEEN ? AND ?;", Stmt);
            Bind (Stmt, 1, From_Ms);
            Bind (Stmt, 2, To_Ms);
            if Step (Stmt) = SQLITE_ROW then
               KSEM_Cnt := Col_I64 (Stmt, 0);
            end if;
            Finalize (Stmt);

            if Inv_Cnt <= Integer_64 (Max_Buckets) * 2
              and then KSEM_Cnt <= Integer_64 (Max_Buckets) * 2
            then
               Bucket_Ms := 1;
            end if;
         end;
      end if;

      Prepare
        (DB,
         "SELECT (ts_ms / ?) * ? AS b_ts, " &
         "AVG(ac_power_w), AVG(dc_power_w), MIN(dc_power_w), MAX(dc_power_w), " &
         "AVG(bat_power_w), AVG(bat_soc_pct), AVG(cabinet_temp_c), AVG(ac_freq_hz) " &
         "FROM inverter_samples WHERE ts_ms BETWEEN ? AND ? " &
         "GROUP BY b_ts ORDER BY b_ts ASC;",
         Stmt);
      Bind (Stmt, 1, Bucket_Ms);
      Bind (Stmt, 2, Bucket_Ms);
      Bind (Stmt, 3, From_Ms);
      Bind (Stmt, 4, To_Ms);
      while Step (Stmt) = SQLITE_ROW loop
         Inv_List.Append
           (Inv_Bucket'
              (Ts_Ms    => Col_I64 (Stmt, 0),
               AC_W     => Col_Double (Stmt, 1),
               DC_W     => Col_Double (Stmt, 2),
               DC_Min_W => Col_Double (Stmt, 3),
               DC_Max_W => Col_Double (Stmt, 4),
               Bat_W    => Col_Double (Stmt, 5),
               Bat_SOC  => Col_Double (Stmt, 6),
               Has_Bat  => not Is_Null (Stmt, 6),
               Temp_C   => Col_Double (Stmt, 7),
               Freq_Hz  => Col_Double (Stmt, 8)));
      end loop;
      Finalize (Stmt);

      Prepare
        (DB,
         "SELECT (ts_ms / ?) * ? AS b_ts, " &
         "AVG(total_power_w), MIN(total_power_w), MAX(total_power_w), AVG(freq_hz) " &
         "FROM ksem_samples WHERE ts_ms BETWEEN ? AND ? " &
         "GROUP BY b_ts ORDER BY b_ts ASC;",
         Stmt);
      Bind (Stmt, 1, Bucket_Ms);
      Bind (Stmt, 2, Bucket_Ms);
      Bind (Stmt, 3, From_Ms);
      Bind (Stmt, 4, To_Ms);
      while Step (Stmt) = SQLITE_ROW loop
         KSEM_List.Append
           (KSEM_Bucket'
              (Ts_Ms      => Col_I64 (Stmt, 0),
               Grid_W     => Col_Double (Stmt, 1),
               Grid_Min_W => Col_Double (Stmt, 2),
               Grid_Max_W => Col_Double (Stmt, 3),
               Freq_Hz    => Col_Double (Stmt, 4)));
      end loop;
      Finalize (Stmt);
      Close (DB);

      --  Merge ordered streams into JSON using Ada_JSON
      declare
         Root   : constant Ada_JSON.JSON_Value := Ada_JSON.Create_Object;
         Points : Ada_JSON.JSON_Array := Ada_JSON.Empty_Array;
         I         : Positive := 1;
         K         : Positive := 1;
         Last_AC   : IEEE_Float_64 := 0.0;
         Last_Grid : IEEE_Float_64 := 0.0;
         Have_Inv  : Boolean := False;
         Have_KSEM : Boolean := False;
      begin
         Ada_JSON.Set_Field (Root, "from_ms", Ada_JSON.Int_64 (From_Ms));
         Ada_JSON.Set_Field (Root, "to_ms", Ada_JSON.Int_64 (To_Ms));
         Ada_JSON.Set_Field (Root, "bucket_ms", Ada_JSON.Int_64 (Bucket_Ms));

         while I <= Inv_List.Last_Index or else K <= KSEM_List.Last_Index loop
            declare
               Take_I  : Boolean := False;
               Take_K  : Boolean := False;
               Ts      : Integer_64 := 0;
               Inv_B   : Inv_Bucket;
               KSEM_B  : KSEM_Bucket;
               Home_W  : IEEE_Float_64;
               Freq    : IEEE_Float_64;
               Pt      : constant Ada_JSON.JSON_Value := Ada_JSON.Create_Object;
            begin
               if I <= Inv_List.Last_Index and then K <= KSEM_List.Last_Index then
                  if Inv_List (I).Ts_Ms = KSEM_List (K).Ts_Ms then
                     Take_I := True;
                     Take_K := True;
                  elsif Inv_List (I).Ts_Ms < KSEM_List (K).Ts_Ms then
                     Take_I := True;
                  else
                     Take_K := True;
                  end if;
               elsif I <= Inv_List.Last_Index then
                  Take_I := True;
               else
                  Take_K := True;
               end if;

               if Take_I then
                  Inv_B    := Inv_List (I);
                  Ts       := Inv_B.Ts_Ms;
                  Last_AC  := Inv_B.AC_W;
                  Have_Inv := True;
                  I        := I + 1;
               end if;

               if Take_K then
                  KSEM_B    := KSEM_List (K);
                  Ts        := KSEM_B.Ts_Ms;
                  Last_Grid := KSEM_B.Grid_W;
                  Have_KSEM := True;
                  K         := K + 1;
               end if;

               Home_W := IEEE_Float_64'Max (0.0,
                 (if Have_Inv then Last_AC else 0.0) +
                 (if Have_KSEM then Last_Grid else 0.0));
               Freq := (if Take_K and then KSEM_B.Freq_Hz > 0.0 then KSEM_B.Freq_Hz
                        elsif Take_I then Inv_B.Freq_Hz
                        else 0.0);

               Ada_JSON.Set_Field (Pt, "ts_ms", Ada_JSON.Int_64 (Ts));
               if Take_I then
                  Monitor.JSON.Set_Safe_Double (Pt, "pv_w", Inv_B.DC_W, 1);
                  Monitor.JSON.Set_Safe_Double (Pt, "ac_w", Inv_B.AC_W, 1);
                  Monitor.JSON.Set_Safe_Double (Pt, "pv_min_w", Inv_B.DC_Min_W, 1);
                  Monitor.JSON.Set_Safe_Double (Pt, "pv_max_w", Inv_B.DC_Max_W, 1);
                  if Inv_B.Has_Bat then
                     Monitor.JSON.Set_Safe_Double (Pt, "bat_w", Inv_B.Bat_W, 1);
                     Monitor.JSON.Set_Safe_Double (Pt, "bat_soc", Inv_B.Bat_SOC, 1);
                  else
                     Ada_JSON.Set_Field (Pt, "bat_w", Ada_JSON.JSON_Null);
                     Ada_JSON.Set_Field (Pt, "bat_soc", Ada_JSON.JSON_Null);
                  end if;
                  Monitor.JSON.Set_Safe_Double (Pt, "temp_c", Inv_B.Temp_C, 1);
               else
                  Ada_JSON.Set_Field (Pt, "pv_w", Ada_JSON.JSON_Null);
                  Ada_JSON.Set_Field (Pt, "ac_w", Ada_JSON.JSON_Null);
                  Ada_JSON.Set_Field (Pt, "pv_min_w", Ada_JSON.JSON_Null);
                  Ada_JSON.Set_Field (Pt, "pv_max_w", Ada_JSON.JSON_Null);
                  Ada_JSON.Set_Field (Pt, "bat_w", Ada_JSON.JSON_Null);
                  Ada_JSON.Set_Field (Pt, "bat_soc", Ada_JSON.JSON_Null);
                  Ada_JSON.Set_Field (Pt, "temp_c", Ada_JSON.JSON_Null);
               end if;

               if Take_K then
                  Monitor.JSON.Set_Safe_Double (Pt, "grid_w", KSEM_B.Grid_W, 1);
                  Monitor.JSON.Set_Safe_Double (Pt, "grid_min_w", KSEM_B.Grid_Min_W, 1);
                  Monitor.JSON.Set_Safe_Double (Pt, "grid_max_w", KSEM_B.Grid_Max_W, 1);
               else
                  Ada_JSON.Set_Field (Pt, "grid_w", Ada_JSON.JSON_Null);
                  Ada_JSON.Set_Field (Pt, "grid_min_w", Ada_JSON.JSON_Null);
                  Ada_JSON.Set_Field (Pt, "grid_max_w", Ada_JSON.JSON_Null);
               end if;

               Monitor.JSON.Set_Safe_Double (Pt, "home_w", Home_W, 1);
               if Freq > 0.0 then
                  Monitor.JSON.Set_Safe_Double (Pt, "freq_hz", Freq, 3);
               else
                  Ada_JSON.Set_Field (Pt, "freq_hz", Ada_JSON.JSON_Null);
               end if;

               Ada_JSON.Append (Points, Pt);
            end;
         end loop;

         Ada_JSON.Set_Field (Root, "points", Points);
         Out_S := Ada_JSON.Write (Root, Compact => True);
      end;

      return Out_S;
   exception
      when others =>
         Finalize (Stmt);
         Close (DB);
         raise;
   end Query_History_JSON;

   -----------------------------
   -- Query_MPPT_History_JSON --
   -----------------------------

   function Query_MPPT_History_JSON
     (DB_Path     : String;
      From_Ms     : Monitor.Time.Timestamp_Ms;
      To_Ms       : Monitor.Time.Timestamp_Ms;
      Max_Buckets : Positive := 300) return Unbounded_String
   is
      DB          : DB_Descriptor := null;
      Stmt        : Sql_Statement := null;
      Span_Ms     : constant Integer_64 := Integer_64'Max (1, To_Ms - From_Ms);
      Bucket_Ms   : constant Integer_64 := Integer_64'Max (1, Span_Ms / Integer_64 (Max_Buckets));
      Root        : constant Ada_JSON.JSON_Value := Ada_JSON.Create_Object;
      Strings_Obj : constant Ada_JSON.JSON_Value := Ada_JSON.Create_Object;
      Cur_Arr     : Ada_JSON.JSON_Array := Ada_JSON.Empty_Array;
      Cur_ID      : Integer := -1;
      Has_Cur     : Boolean := False;
   begin
      Open_Read_Only (DB, DB_Path);
      Prepare
        (DB,
         "SELECT string_id, (ts_ms / ?) * ? AS b_ts, " &
         "AVG(voltage_v), AVG(current_a), AVG(power_w) " &
         "FROM mppt_samples WHERE ts_ms BETWEEN ? AND ? " &
         "GROUP BY string_id, b_ts ORDER BY string_id ASC, b_ts ASC;",
         Stmt);
      Bind (Stmt, 1, Bucket_Ms);
      Bind (Stmt, 2, Bucket_Ms);
      Bind (Stmt, 3, From_Ms);
      Bind (Stmt, 4, To_Ms);

      Ada_JSON.Set_Field (Root, "from_ms", Ada_JSON.Int_64 (From_Ms));
      Ada_JSON.Set_Field (Root, "to_ms", Ada_JSON.Int_64 (To_Ms));
      Ada_JSON.Set_Field (Root, "bucket_ms", Ada_JSON.Int_64 (Bucket_Ms));

      while Step (Stmt) = SQLITE_ROW loop
         declare
            SID : constant Integer := Column (Stmt, 0);
            Pt  : constant Ada_JSON.JSON_Value := Ada_JSON.Create_Object;
         begin
            if SID /= Cur_ID then
               if Has_Cur then
                  Ada_JSON.Set_Field
                    (Strings_Obj,
                     Ada.Strings.Fixed.Trim (Cur_ID'Image, Ada.Strings.Both),
                     Cur_Arr);
               end if;
               Cur_ID  := SID;
               Has_Cur := True;
               Cur_Arr := Ada_JSON.Empty_Array;
            end if;
            Ada_JSON.Set_Field (Pt, "ts_ms", Ada_JSON.Int_64 (Col_I64 (Stmt, 1)));
            Set_Opt_Col (Pt, "voltage_v", Stmt, 2, 1);
            Set_Opt_Col (Pt, "current_a", Stmt, 3, 2);
            Set_Opt_Col (Pt, "power_w", Stmt, 4, 1);
            Ada_JSON.Append (Cur_Arr, Pt);
         end;
      end loop;

      if Has_Cur then
         Ada_JSON.Set_Field
           (Strings_Obj,
            Ada.Strings.Fixed.Trim (Cur_ID'Image, Ada.Strings.Both),
            Cur_Arr);
      end if;
      Ada_JSON.Set_Field (Root, "strings", Strings_Obj);

      Finalize (Stmt);
      Close (DB);
      return Ada_JSON.Write (Root, Compact => True);
   exception
      when others =>
         Finalize (Stmt);
         Close (DB);
         raise;
   end Query_MPPT_History_JSON;

   -----------------------------
   -- Query_KSEM_Phases_JSON --
   -----------------------------

   function Query_KSEM_Phases_JSON
     (DB_Path     : String;
      From_Ms     : Monitor.Time.Timestamp_Ms;
      To_Ms       : Monitor.Time.Timestamp_Ms;
      Max_Buckets : Positive := 300) return Unbounded_String
   is
      DB        : DB_Descriptor := null;
      Stmt      : Sql_Statement := null;
      Span_Ms   : constant Integer_64 := Integer_64'Max (1, To_Ms - From_Ms);
      Bucket_Ms : constant Integer_64 := Integer_64'Max (1, Span_Ms / Integer_64 (Max_Buckets));
      Root      : constant Ada_JSON.JSON_Value := Ada_JSON.Create_Object;
      Points    : Ada_JSON.JSON_Array := Ada_JSON.Empty_Array;
   begin
      Open_Read_Only (DB, DB_Path);
      Prepare
        (DB,
         "SELECT (ts_ms / ?) * ? AS b_ts, " &
         "AVG(total_power_w), AVG(l1_power_w), AVG(l2_power_w), AVG(l3_power_w), " &
         "AVG(l1_voltage_v), AVG(l2_voltage_v), AVG(l3_voltage_v), " &
         "AVG(l1_current_a), AVG(l2_current_a), AVG(l3_current_a), " &
         "AVG(freq_hz), AVG(total_va), AVG(total_var), AVG(total_pf) " &
         "FROM ksem_samples WHERE ts_ms BETWEEN ? AND ? " &
         "GROUP BY b_ts ORDER BY b_ts ASC;",
         Stmt);
      Bind (Stmt, 1, Bucket_Ms);
      Bind (Stmt, 2, Bucket_Ms);
      Bind (Stmt, 3, From_Ms);
      Bind (Stmt, 4, To_Ms);

      Ada_JSON.Set_Field (Root, "from_ms", Ada_JSON.Int_64 (From_Ms));
      Ada_JSON.Set_Field (Root, "to_ms", Ada_JSON.Int_64 (To_Ms));
      Ada_JSON.Set_Field (Root, "bucket_ms", Ada_JSON.Int_64 (Bucket_Ms));

      while Step (Stmt) = SQLITE_ROW loop
         declare
            Pt : constant Ada_JSON.JSON_Value := Ada_JSON.Create_Object;
         begin
            Ada_JSON.Set_Field (Pt, "ts_ms", Ada_JSON.Int_64 (Col_I64 (Stmt, 0)));
            Set_Opt_Col (Pt, "total_w", Stmt, 1, 1);
            Set_Opt_Col (Pt, "l1_w", Stmt, 2, 1);
            Set_Opt_Col (Pt, "l2_w", Stmt, 3, 1);
            Set_Opt_Col (Pt, "l3_w", Stmt, 4, 1);
            Set_Opt_Col (Pt, "l1_v", Stmt, 5, 1);
            Set_Opt_Col (Pt, "l2_v", Stmt, 6, 1);
            Set_Opt_Col (Pt, "l3_v", Stmt, 7, 1);
            Set_Opt_Col (Pt, "l1_a", Stmt, 8, 2);
            Set_Opt_Col (Pt, "l2_a", Stmt, 9, 2);
            Set_Opt_Col (Pt, "l3_a", Stmt, 10, 2);
            Set_Opt_Col (Pt, "freq_hz", Stmt, 11, 3);
            Set_Opt_Col (Pt, "va", Stmt, 12, 1);
            Set_Opt_Col (Pt, "var", Stmt, 13, 1);
            Set_Opt_Col (Pt, "pf", Stmt, 14, 3);
            Ada_JSON.Append (Points, Pt);
         end;
      end loop;

      Ada_JSON.Set_Field (Root, "points", Points);
      Finalize (Stmt);
      Close (DB);
      return Ada_JSON.Write (Root, Compact => True);
   exception
      when others =>
         Finalize (Stmt);
         Close (DB);
         raise;
   end Query_KSEM_Phases_JSON;

   ---------------------------------
   -- Query_Energy_Summary_JSON --
   ---------------------------------

   function Query_Energy_Summary_JSON
     (DB_Path : String;
      Days    : Positive := 30) return Unbounded_String
   is
      type Day_Row is record
         Date       : Unbounded_String;
         Yield_KWh  : IEEE_Float_64 := 0.0;
         Import_KWh : IEEE_Float_64 := 0.0;
         Export_KWh : IEEE_Float_64 := 0.0;
      end record;

      package Day_Vec is new Ada.Containers.Vectors (Positive, Day_Row);

      DB        : DB_Descriptor := null;
      Stmt      : Sql_Statement := null;
      Cutoff_Ms : constant Integer_64 :=
        Monitor.Time.Now_Ms - Integer_64 (Days) * 86_400_000;
      Rows      : Day_Vec.Vector;

      procedure Upsert_Day
        (Day_Str : String;
         Kind    : Character;
         Val1    : IEEE_Float_64;
         Val2    : IEEE_Float_64 := 0.0)
      is
      begin
         for R of Rows loop
            if To_String (R.Date) = Day_Str then
               if Kind = 'Y' then
                  R.Yield_KWh := Val1;
               else
                  R.Import_KWh := Val1;
                  R.Export_KWh := Val2;
               end if;
               return;
            end if;
         end loop;
         declare
            N : Day_Row;
         begin
            N.Date := To_Unbounded_String (Day_Str);
            if Kind = 'Y' then
               N.Yield_KWh := Val1;
            else
               N.Import_KWh := Val1;
               N.Export_KWh := Val2;
            end if;
            Rows.Append (N);
         end;
      end Upsert_Day;

      Total_Yield  : IEEE_Float_64 := 0.0;
      Total_Import : IEEE_Float_64 := 0.0;
      Total_Export : IEEE_Float_64 := 0.0;
      Today_Str    : Unbounded_String;
   begin
      Open_Read_Only (DB, DB_Path);

      Prepare
        (DB,
         "SELECT strftime('%Y-%m-%d', ? / 1000, 'unixepoch', 'localtime');",
         Stmt);
      Bind (Stmt, 1, Monitor.Time.Now_Ms);
      if Step (Stmt) = SQLITE_ROW and then not Is_Null (Stmt, 0) then
         Today_Str := To_Unbounded_String (String'(Column (Stmt, 0)));
      end if;
      Finalize (Stmt);

      Prepare
        (DB,
         "SELECT strftime('%Y-%m-%d', ts_ms / 1000, 'unixepoch', 'localtime') AS d, " &
         "MAX(ac_energy_wh) - MIN(ac_energy_wh) " &
         "FROM inverter_samples " &
         "WHERE ts_ms >= ? AND ac_energy_wh > 0 " &
         "GROUP BY d ORDER BY d ASC;",
         Stmt);
      Bind (Stmt, 1, Cutoff_Ms);
      while Step (Stmt) = SQLITE_ROW loop
         declare
            D_Str : constant String := Column (Stmt, 0);
            Wh    : constant IEEE_Float_64 := IEEE_Float_64'Max (0.0, Col_Double (Stmt, 1));
         begin
            Upsert_Day (D_Str, 'Y', Wh / 1000.0);
         end;
      end loop;
      Finalize (Stmt);

      Prepare
        (DB,
         "SELECT strftime('%Y-%m-%d', ts_ms / 1000, 'unixepoch', 'localtime') AS d, " &
         "MAX(total_imp_wh) - MIN(total_imp_wh), " &
         "MAX(total_exp_wh) - MIN(total_exp_wh) " &
         "FROM ksem_samples " &
         "WHERE ts_ms >= ? AND (total_imp_wh > 0 OR total_exp_wh > 0) " &
         "GROUP BY d ORDER BY d ASC;",
         Stmt);
      Bind (Stmt, 1, Cutoff_Ms);
      while Step (Stmt) = SQLITE_ROW loop
         declare
            D_Str  : constant String := Column (Stmt, 0);
            Imp_Wh : constant IEEE_Float_64 := IEEE_Float_64'Max (0.0, Col_Double (Stmt, 1));
            Exp_Wh : constant IEEE_Float_64 := IEEE_Float_64'Max (0.0, Col_Double (Stmt, 2));
         begin
            Upsert_Day (D_Str, 'K', Imp_Wh / 1000.0, Exp_Wh / 1000.0);
         end;
      end loop;
      Finalize (Stmt);

      Prepare (DB, "SELECT MAX(ac_energy_wh) FROM inverter_samples;", Stmt);
      if Step (Stmt) = SQLITE_ROW then
         Total_Yield := Col_Double (Stmt, 0) / 1000.0;
      end if;
      Finalize (Stmt);

      Prepare (DB, "SELECT MAX(total_imp_wh), MAX(total_exp_wh) FROM ksem_samples;", Stmt);
      if Step (Stmt) = SQLITE_ROW then
         Total_Import := Col_Double (Stmt, 0) / 1000.0;
         Total_Export := Col_Double (Stmt, 1) / 1000.0;
      end if;
      Finalize (Stmt);
      Close (DB);

      --  Sort rows lexicographically by YYYY-MM-DD (simple insertion sort)
      if Natural (Rows.Length) > 1 then
         for I in 2 .. Rows.Last_Index loop
            declare
               Key : constant Day_Row := Rows (I);
               J   : Integer := I - 1;
            begin
               while J >= 1 and then To_String (Rows (J).Date) > To_String (Key.Date) loop
                  Rows (J + 1) := Rows (J);
                  J := J - 1;
               end loop;
               Rows (J + 1) := Key;
            end;
         end loop;
      end if;

      declare
         Root   : constant Ada_JSON.JSON_Value := Ada_JSON.Create_Object;
         Totals : constant Ada_JSON.JSON_Value := Ada_JSON.Create_Object;
         Days_A : Ada_JSON.JSON_Array := Ada_JSON.Empty_Array;
      begin
         Ada_JSON.Set_Field (Root, "today", Today_Str);
         Monitor.JSON.Set_Safe_Double (Totals, "yield_kwh", Total_Yield, 2);
         Monitor.JSON.Set_Safe_Double (Totals, "import_kwh", Total_Import, 2);
         Monitor.JSON.Set_Safe_Double (Totals, "export_kwh", Total_Export, 2);
         Ada_JSON.Set_Field (Root, "totals", Totals);

         for I in 1 .. Rows.Last_Index loop
            declare
               D_Obj : constant Ada_JSON.JSON_Value := Ada_JSON.Create_Object;
            begin
               Ada_JSON.Set_Field (D_Obj, "date", Rows (I).Date);
               Monitor.JSON.Set_Safe_Double (D_Obj, "yield_kwh", Rows (I).Yield_KWh, 3);
               Monitor.JSON.Set_Safe_Double (D_Obj, "import_kwh", Rows (I).Import_KWh, 3);
               Monitor.JSON.Set_Safe_Double (D_Obj, "export_kwh", Rows (I).Export_KWh, 3);
               Ada_JSON.Append (Days_A, D_Obj);
            end;
         end loop;

         Ada_JSON.Set_Field (Root, "days", Days_A);
         return Ada_JSON.Write (Root, Compact => True);
      end;
   exception
      when others =>
         Finalize (Stmt);
         Close (DB);
         raise;
   end Query_Energy_Summary_JSON;

   -----------------------
   -- Query_Events_JSON --
   -----------------------

   function Query_Events_JSON
     (DB_Path         : String;
      From_Ms         : Monitor.Time.Timestamp_Ms;
      To_Ms           : Monitor.Time.Timestamp_Ms;
      Limit           : Positive := 200;
      Severity_Filter : String := "";
      Source_Filter   : String := "") return Unbounded_String
   is
      DB        : DB_Descriptor := null;
      Stmt      : Sql_Statement := null;
      Root      : constant Ada_JSON.JSON_Value := Ada_JSON.Create_Object;
      Sum_Obj   : constant Ada_JSON.JSON_Value := Ada_JSON.Create_Object;
      Arr       : Ada_JSON.JSON_Array := Ada_JSON.Empty_Array;
      Total_Cnt : Integer_64 := 0;
      Act_Cnt   : Integer_64 := 0;
      Warn_Cnt  : Integer_64 := 0;
      Crit_Cnt  : Integer_64 := 0;
   begin
      Open_Read_Only (DB, DB_Path);

      Prepare
        (DB,
         "SELECT COUNT(*), " &
         "COALESCE(SUM(CASE WHEN active = 1 THEN 1 ELSE 0 END), 0), " &
         "COALESCE(SUM(CASE WHEN severity = 'warning' THEN 1 ELSE 0 END), 0), " &
         "COALESCE(SUM(CASE WHEN severity = 'critical' THEN 1 ELSE 0 END), 0) " &
         "FROM events WHERE start_ts_ms BETWEEN ? AND ?;",
         Stmt);
      Bind (Stmt, 1, From_Ms);
      Bind (Stmt, 2, To_Ms);
      if Step (Stmt) = SQLITE_ROW then
         Total_Cnt := Col_I64 (Stmt, 0);
         Act_Cnt   := Col_I64 (Stmt, 1);
         Warn_Cnt  := Col_I64 (Stmt, 2);
         Crit_Cnt  := Col_I64 (Stmt, 3);
      end if;
      Finalize (Stmt);

      Prepare
        (DB,
         "SELECT id,event_uid,start_ts_ms,end_ts_ms,duration_ms,source,event_type," &
         "channel,severity,threshold,trigger_value,peak_value,peak_ts_ms,unit,active," &
         "CASE WHEN trace_json IS NOT NULL AND length(trace_json) > 2 THEN 1 ELSE 0 END " &
         "FROM events WHERE start_ts_ms BETWEEN ? AND ? " &
         "AND (? = '' OR severity = ?) AND (? = '' OR source = ?) " &
         "ORDER BY id DESC LIMIT ?;",
         Stmt);
      Bind (Stmt, 1, From_Ms);
      Bind (Stmt, 2, To_Ms);
      Bind (Stmt, 3, Severity_Filter);
      Bind (Stmt, 4, Severity_Filter);
      Bind (Stmt, 5, Source_Filter);
      Bind (Stmt, 6, Source_Filter);
      Bind (Stmt, 7, Integer (Limit));

      while Step (Stmt) = SQLITE_ROW loop
         declare
            Obj : constant Ada_JSON.JSON_Value := Ada_JSON.Create_Object;
         begin
            Ada_JSON.Set_Field (Obj, "id", Ada_JSON.Int_64 (Col_I64 (Stmt, 0)));
            Ada_JSON.Set_Field (Obj, "event_uid", String'(Column (Stmt, 1)));
            Ada_JSON.Set_Field (Obj, "start_ts_ms", Ada_JSON.Int_64 (Col_I64 (Stmt, 2)));
            if Is_Null (Stmt, 3) then
               Ada_JSON.Set_Field (Obj, "end_ts_ms", Ada_JSON.JSON_Null);
            else
               Ada_JSON.Set_Field (Obj, "end_ts_ms", Ada_JSON.Int_64 (Col_I64 (Stmt, 3)));
            end if;
            Ada_JSON.Set_Field (Obj, "duration_ms", Ada_JSON.Int_64 (Col_I64 (Stmt, 4)));
            Ada_JSON.Set_Field (Obj, "source", String'(Column (Stmt, 5)));
            Ada_JSON.Set_Field (Obj, "event_type", String'(Column (Stmt, 6)));
            Ada_JSON.Set_Field (Obj, "channel", String'(Column (Stmt, 7)));
            Ada_JSON.Set_Field (Obj, "severity", String'(Column (Stmt, 8)));
            Set_Opt_Col (Obj, "threshold", Stmt, 9, 3);
            Set_Opt_Col (Obj, "trigger_value", Stmt, 10, 3);
            Set_Opt_Col (Obj, "peak_value", Stmt, 11, 3);
            if Is_Null (Stmt, 12) then
               Ada_JSON.Set_Field (Obj, "peak_ts_ms", Ada_JSON.JSON_Null);
            else
               Ada_JSON.Set_Field (Obj, "peak_ts_ms", Ada_JSON.Int_64 (Col_I64 (Stmt, 12)));
            end if;
            Ada_JSON.Set_Field (Obj, "unit", String'(Column (Stmt, 13)));
            Ada_JSON.Set_Field (Obj, "active", Col_I64 (Stmt, 14) /= 0);
            Ada_JSON.Set_Field (Obj, "has_trace", Col_I64 (Stmt, 15) /= 0);
            Ada_JSON.Append (Arr, Obj);
         end;
      end loop;
      Finalize (Stmt);
      Close (DB);

      Ada_JSON.Set_Field (Root, "from_ms", Ada_JSON.Int_64 (From_Ms));
      Ada_JSON.Set_Field (Root, "to_ms", Ada_JSON.Int_64 (To_Ms));
      Ada_JSON.Set_Field (Sum_Obj, "total", Ada_JSON.Int_64 (Total_Cnt));
      Ada_JSON.Set_Field (Sum_Obj, "active", Ada_JSON.Int_64 (Act_Cnt));
      Ada_JSON.Set_Field (Sum_Obj, "warning", Ada_JSON.Int_64 (Warn_Cnt));
      Ada_JSON.Set_Field (Sum_Obj, "critical", Ada_JSON.Int_64 (Crit_Cnt));
      Ada_JSON.Set_Field (Root, "summary", Sum_Obj);
      Ada_JSON.Set_Field (Root, "events", Arr);
      return Ada_JSON.Write (Root, Compact => True);
   exception
      when others =>
         Finalize (Stmt);
         Close (DB);
         raise;
   end Query_Events_JSON;

   ----------------------------
   -- Query_Event_Trace_JSON --
   ----------------------------

   function Query_Event_Trace_JSON
     (DB_Path  : String;
      Event_Id : Interfaces.Integer_64) return Unbounded_String
   is
      DB   : DB_Descriptor := null;
      Stmt : Sql_Statement := null;
      Root : constant Ada_JSON.JSON_Value := Ada_JSON.Create_Object;
   begin
      Open_Read_Only (DB, DB_Path);
      Prepare
        (DB,
         "SELECT id,event_uid,start_ts_ms,end_ts_ms,duration_ms,source,event_type," &
         "channel,severity,threshold,trigger_value,peak_value,peak_ts_ms,unit,active,trace_json " &
         "FROM events WHERE id = ? LIMIT 1;",
         Stmt);
      Bind (Stmt, 1, Event_Id);

      if Step (Stmt) /= SQLITE_ROW then
         Finalize (Stmt);
         Close (DB);
         return Monitor.JSON.Error_JSON ("Event not found");
      end if;

      Ada_JSON.Set_Field (Root, "id", Ada_JSON.Int_64 (Col_I64 (Stmt, 0)));
      Ada_JSON.Set_Field (Root, "event_uid", String'(Column (Stmt, 1)));
      Ada_JSON.Set_Field (Root, "start_ts_ms", Ada_JSON.Int_64 (Col_I64 (Stmt, 2)));
      if Is_Null (Stmt, 3) then
         Ada_JSON.Set_Field (Root, "end_ts_ms", Ada_JSON.JSON_Null);
      else
         Ada_JSON.Set_Field (Root, "end_ts_ms", Ada_JSON.Int_64 (Col_I64 (Stmt, 3)));
      end if;
      Ada_JSON.Set_Field (Root, "duration_ms", Ada_JSON.Int_64 (Col_I64 (Stmt, 4)));
      Ada_JSON.Set_Field (Root, "source", String'(Column (Stmt, 5)));
      Ada_JSON.Set_Field (Root, "event_type", String'(Column (Stmt, 6)));
      Ada_JSON.Set_Field (Root, "channel", String'(Column (Stmt, 7)));
      Ada_JSON.Set_Field (Root, "severity", String'(Column (Stmt, 8)));
      Set_Opt_Col (Root, "threshold", Stmt, 9, 3);
      Set_Opt_Col (Root, "trigger_value", Stmt, 10, 3);
      Set_Opt_Col (Root, "peak_value", Stmt, 11, 3);
      if Is_Null (Stmt, 12) then
         Ada_JSON.Set_Field (Root, "peak_ts_ms", Ada_JSON.JSON_Null);
      else
         Ada_JSON.Set_Field (Root, "peak_ts_ms", Ada_JSON.Int_64 (Col_I64 (Stmt, 12)));
      end if;
      Ada_JSON.Set_Field (Root, "unit", String'(Column (Stmt, 13)));
      Ada_JSON.Set_Field (Root, "active", Col_I64 (Stmt, 14) /= 0);

      declare
         Trace_Out : Ada_JSON.JSON_Array := Ada_JSON.Empty_Array;
      begin
         if not Is_Null (Stmt, 15) then
            declare
               Raw_T : constant String := Column (Stmt, 15);
               Res   : constant Ada_JSON.Read_Result := Ada_JSON.Read (Raw_T);
            begin
               if Res.Success and then Ada_JSON.Kind (Res.Value) = Ada_JSON.JSON_Array_Type then
                  declare
                     Pairs : constant Ada_JSON.JSON_Array := Ada_JSON.Get (Res.Value);
                  begin
                     for I in 1 .. Ada_JSON.Length (Pairs) loop
                        declare
                           P_Val : constant Ada_JSON.JSON_Value := Ada_JSON.Get (Pairs, I);
                        begin
                           if Ada_JSON.Kind (P_Val) = Ada_JSON.JSON_Array_Type
                             and then Ada_JSON.Length (Ada_JSON.JSON_Array'(Ada_JSON.Get (P_Val))) >= 2
                           then
                              declare
                                 P_Arr : constant Ada_JSON.JSON_Array := Ada_JSON.Get (P_Val);
                                 Pt    : constant Ada_JSON.JSON_Value := Ada_JSON.Create_Object;
                                 T_V   : constant Ada_JSON.JSON_Value := Ada_JSON.Get (P_Arr, 1);
                                 Y_V   : constant Ada_JSON.JSON_Value := Ada_JSON.Get (P_Arr, 2);
                              begin
                                 Ada_JSON.Set_Field (Pt, "ts_ms", Ada_JSON.Int_64'(Ada_JSON.Get (T_V)));
                                 Ada_JSON.Set_Field (Pt, "value", Long_Float'(Ada_JSON.Get (Y_V)));
                                 Ada_JSON.Append (Trace_Out, Pt);
                              end;
                           end if;
                        end;
                     end loop;
                  end;
               end if;
            end;
         end if;
         Ada_JSON.Set_Field (Root, "trace", Trace_Out);
      end;

      Finalize (Stmt);
      Close (DB);
      return Ada_JSON.Write (Root, Compact => True);
   exception
      when others =>
         Finalize (Stmt);
         Close (DB);
         raise;
   end Query_Event_Trace_JSON;

   procedure Prepare_CSV_Query
     (DB             : DB_Descriptor;
      Table          : Export_Table;
      From_Ms        : Monitor.Time.Timestamp_Ms;
      To_Ms          : Monitor.Time.Timestamp_Ms;
      Limit_Plus_One : Positive;
      Stmt           : out Sql_Statement)
   is
   begin
      case Table is
         when Table_Inverter =>
            Prepare
              (DB,
               "SELECT ts_ms,ac_power_w,ac_voltage_l1,ac_voltage_l2,ac_voltage_l3," &
               "ac_current_a,ac_freq_hz,ac_va,ac_var,ac_pf,ac_energy_wh," &
               "dc_power_w,dc_voltage_v,dc_current_a,cabinet_temp_c,heatsink_temp_c," &
               "op_state,bat_soc_pct,bat_power_w,bat_voltage_v,bat_current_a," &
               "bat_soh_pct,bat_cycles,bat_cell_v_min,bat_cell_v_max,bat_status,bat_alarm,rtt_ms " &
               "FROM inverter_samples WHERE ts_ms BETWEEN ? AND ? ORDER BY ts_ms ASC, id ASC LIMIT ?;",
               Stmt);
         when Table_KSEM =>
            Prepare
              (DB,
               "SELECT ts_ms,total_power_w,voltage_ln_v,voltage_ll_v,total_current_a," &
               "freq_hz,total_va,total_var,total_pf,total_exp_wh,total_imp_wh," &
               "l1_power_w,l2_power_w,l3_power_w,l1_voltage_v,l2_voltage_v,l3_voltage_v," &
               "l1_current_a,l2_current_a,l3_current_a,l1_pf,l2_pf,l3_pf,rtt_ms " &
               "FROM ksem_samples WHERE ts_ms BETWEEN ? AND ? ORDER BY ts_ms ASC, id ASC LIMIT ?;",
               Stmt);
         when Table_MPPT =>
            Prepare
              (DB,
               "SELECT ts_ms,string_id,voltage_v,current_a,power_w,state " &
               "FROM mppt_samples WHERE ts_ms BETWEEN ? AND ? ORDER BY ts_ms ASC, sample_id ASC, string_id ASC LIMIT ?;",
               Stmt);
         when Table_Events =>
            Prepare
              (DB,
               "SELECT id,start_ts_ms,end_ts_ms,duration_ms,source,event_type,channel," &
               "severity,threshold,trigger_value,peak_value,peak_ts_ms,unit,active " &
               "FROM events WHERE start_ts_ms BETWEEN ? AND ? ORDER BY id ASC LIMIT ?;",
               Stmt);
      end case;

      Bind (Stmt, 1, From_Ms);
      Bind (Stmt, 2, To_Ms);
      Bind (Stmt, 3, Integer_64 (Limit_Plus_One));
   end Prepare_CSV_Query;

   function Format_CSV_Header (Stmt : Sql_Statement; Cols : Natural) return String is
      Line : Unbounded_String;
   begin
      for C in 0 .. Cols - 1 loop
         if C > 0 then
            Append (Line, ",");
         end if;
         Append (Line, Column_Name (Stmt, C));
      end loop;
      return To_String (Line);
   end Format_CSV_Header;

   function Format_CSV_Row (Stmt : Sql_Statement; Cols : Natural) return String is
      Line : Unbounded_String;
   begin
      for C in 0 .. Cols - 1 loop
         if C > 0 then
            Append (Line, ",");
         end if;
         if not Is_Null (Stmt, C) then
            case Column_Type (Stmt, C) is
               when SQLITE_INTEGER =>
                  Append (Line, Fmt_CSV_I64 (Column (Stmt, C)));
               when SQLITE_FLOAT =>
                  Append (Line, Fmt_CSV_Double (Column (Stmt, C), 3));
               when SQLITE_TEXT =>
                  Append (Line, String'(Column (Stmt, C)));
               when others =>
                  null;
            end case;
         end if;
      end loop;
      return To_String (Line);
   end Format_CSV_Row;

   ----------------
   -- Export_CSV --
   ----------------

   function Export_CSV
     (DB_Path  : String;
      Table    : Export_Table;
      From_Ms  : Monitor.Time.Timestamp_Ms;
      To_Ms    : Monitor.Time.Timestamp_Ms;
      Max_Rows : Positive := Default_CSV_Max_Rows) return Unbounded_String
   is
      DB    : DB_Descriptor := null;
      Stmt  : Sql_Statement := null;
      Out_S : Unbounded_String;
      Cols  : Natural;
      Rows  : Natural := 0;
   begin
      Open_Read_Only (DB, DB_Path);
      Prepare_CSV_Query (DB, Table, From_Ms, To_Ms, Max_Rows, Stmt);

      Cols := Column_Count (Stmt);
      Append (Out_S, Format_CSV_Header (Stmt, Cols));
      Append (Out_S, ASCII.LF);

      while Rows < Max_Rows and then Step (Stmt) = SQLITE_ROW loop
         Append (Out_S, Format_CSV_Row (Stmt, Cols));
         Append (Out_S, ASCII.LF);
         Rows := Rows + 1;
      end loop;

      Finalize (Stmt);
      Close (DB);
      return Out_S;
   exception
      when others =>
         Finalize (Stmt);
         Close (DB);
         raise;
   end Export_CSV;

   ------------------------
   -- Export_CSV_To_File --
   ------------------------

   procedure Export_CSV_To_File
     (DB_Path   : String;
      Table     : Export_Table;
      From_Ms   : Monitor.Time.Timestamp_Ms;
      To_Ms     : Monitor.Time.Timestamp_Ms;
      File_Path : String;
      Row_Count : out Natural;
      Truncated : out Boolean;
      Max_Rows  : Positive := Default_CSV_Max_Rows)
   is
      DB    : DB_Descriptor := null;
      Stmt  : Sql_Statement := null;
      File  : Ada.Text_IO.File_Type;
      Cols  : Natural;
      Limit : constant Positive :=
        (if Max_Rows < Positive'Last then Max_Rows + 1 else Max_Rows);
   begin
      Row_Count := 0;
      Truncated := False;

      Open_Read_Only (DB, DB_Path);
      Prepare_CSV_Query (DB, Table, From_Ms, To_Ms, Limit, Stmt);
      Ada.Text_IO.Create (File, Ada.Text_IO.Out_File, File_Path);

      Cols := Column_Count (Stmt);
      Ada.Text_IO.Put_Line (File, Format_CSV_Header (Stmt, Cols));

      while Step (Stmt) = SQLITE_ROW loop
         if Row_Count >= Max_Rows then
            Truncated := True;
            exit;
         end if;
         Ada.Text_IO.Put_Line (File, Format_CSV_Row (Stmt, Cols));
         Row_Count := Row_Count + 1;
      end loop;

      Ada.Text_IO.Close (File);
      Finalize (Stmt);
      Close (DB);
   exception
      when others =>
         if Ada.Text_IO.Is_Open (File) then
            Ada.Text_IO.Close (File);
         end if;
         if Ada.Directories.Exists (File_Path) then
            Ada.Directories.Delete_File (File_Path);
         end if;
         Finalize (Stmt);
         Close (DB);
         raise;
   end Export_CSV_To_File;

   ------------------
   -- Get_DB_Stats --
   ------------------

   function Get_DB_Stats (DB_Path : String) return DB_Stats is
      DB    : DB_Descriptor := null;
      Stmt  : Sql_Statement := null;
      Stats : DB_Stats;
      E1, E2, L1, L2 : Integer_64 := 0;
   begin
      Stats.File_Bytes := Safe_File_Size (DB_Path);
      Stats.WAL_Bytes  := Safe_File_Size (DB_Path & "-wal");

      Open_Read_Only (DB, DB_Path);

      Prepare (DB, "SELECT COUNT(*), MIN(ts_ms), MAX(ts_ms) FROM inverter_samples;", Stmt);
      if Step (Stmt) = SQLITE_ROW then
         Stats.Inverter_Rows := Unsigned_64 (Integer_64'Max (0, Col_I64 (Stmt, 0)));
         E1 := Col_I64 (Stmt, 1);
         L1 := Col_I64 (Stmt, 2);
      end if;
      Finalize (Stmt);

      Prepare (DB, "SELECT COUNT(*), MIN(ts_ms), MAX(ts_ms) FROM ksem_samples;", Stmt);
      if Step (Stmt) = SQLITE_ROW then
         Stats.KSEM_Rows := Unsigned_64 (Integer_64'Max (0, Col_I64 (Stmt, 0)));
         E2 := Col_I64 (Stmt, 1);
         L2 := Col_I64 (Stmt, 2);
      end if;
      Finalize (Stmt);

      Prepare (DB, "SELECT COUNT(*) FROM mppt_samples;", Stmt);
      if Step (Stmt) = SQLITE_ROW then
         Stats.MPPT_Rows := Unsigned_64 (Integer_64'Max (0, Col_I64 (Stmt, 0)));
      end if;
      Finalize (Stmt);

      Prepare (DB, "SELECT COUNT(*) FROM events;", Stmt);
      if Step (Stmt) = SQLITE_ROW then
         Stats.Event_Rows := Unsigned_64 (Integer_64'Max (0, Col_I64 (Stmt, 0)));
      end if;
      Finalize (Stmt);
      Close (DB);

      if E1 > 0 and then E2 > 0 then
         Stats.Earliest_Ms := Integer_64'Min (E1, E2);
      elsif E1 > 0 then
         Stats.Earliest_Ms := E1;
      else
         Stats.Earliest_Ms := E2;
      end if;

      Stats.Latest_Ms := Integer_64'Max (L1, L2);
      return Stats;
   exception
      when others =>
         Finalize (Stmt);
         Close (DB);
         return Stats;
   end Get_DB_Stats;

end Monitor.Database;
