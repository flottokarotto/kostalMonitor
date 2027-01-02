--  Monitor.Database - Implementation using Ada_Sqlite_Thin
--  Copyright (c) 2026 Florian Fischer
--  SPDX-License-Identifier: MIT

with Ada.Calendar;
with Ada.Calendar.Arithmetic;
with Ada.Calendar.Formatting;
with Ada.Containers.Indefinite_Vectors;
with Ada.Containers.Vectors;
with Ada.Directories;
with Ada.Exceptions;
with Ada.Long_Float_Text_IO;
with Ada.Numerics.Long_Elementary_Functions;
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

   function Merge_Min_Expr (Old_C, New_C : String) return String is
     ("CASE WHEN " & Old_C & " IS NULL THEN " & New_C &
      " WHEN " & New_C & " IS NULL THEN " & Old_C &
      " ELSE MIN(" & Old_C & "," & New_C & ") END");

   function Merge_Max_Expr (Old_C, New_C : String) return String is
     ("CASE WHEN " & Old_C & " IS NULL THEN " & New_C &
      " WHEN " & New_C & " IS NULL THEN " & Old_C &
      " ELSE MAX(" & Old_C & "," & New_C & ") END");

   function Make_Inv_Rollup_SQL
     (Table_Name   : String;
      Key_Col      : String;
      Ts_Col       : String;
      Strftime_Fmt : String) return String
   is
      T : constant String := Table_Name;
      Inv_Min_M : constant String :=
        Merge_Min_Expr (T & ".inv_energy_min_wh", "excluded.inv_energy_min_wh");
      Inv_Max_M : constant String :=
        Merge_Max_Expr (T & ".inv_energy_max_wh", "excluded.inv_energy_max_wh");
   begin
      return
        "INSERT INTO " & T & " (" &
        Key_Col & "," & Ts_Col & ",yield_wh,inv_energy_min_wh,inv_energy_max_wh," &
        "peak_pv_w,peak_load_w,voltage_min_v,voltage_max_v,freq_min_hz,freq_max_hz,inv_samples" &
        ") VALUES (" &
        "strftime('" & Strftime_Fmt & "', ?1 / 1000, 'unixepoch', 'localtime')," &
        "?1,0.0,?2,?2,?3,?4,?5,?6,?7,?8,1" &
        ") ON CONFLICT(" & Key_Col & ") DO UPDATE SET " &
        Ts_Col & " = MIN(" & T & "." & Ts_Col & ", excluded." & Ts_Col & ")," &
        "inv_energy_min_wh = " & Inv_Min_M & "," &
        "inv_energy_max_wh = " & Inv_Max_M & "," &
        "yield_wh = MAX(0.0, COALESCE((" & Inv_Max_M & ") - (" & Inv_Min_M & "), 0.0))," &
        "peak_pv_w = " & Merge_Max_Expr (T & ".peak_pv_w", "excluded.peak_pv_w") & "," &
        "peak_load_w = " & Merge_Max_Expr (T & ".peak_load_w", "excluded.peak_load_w") & "," &
        "voltage_min_v = " & Merge_Min_Expr (T & ".voltage_min_v", "excluded.voltage_min_v") & "," &
        "voltage_max_v = " & Merge_Max_Expr (T & ".voltage_max_v", "excluded.voltage_max_v") & "," &
        "freq_min_hz = " & Merge_Min_Expr (T & ".freq_min_hz", "excluded.freq_min_hz") & "," &
        "freq_max_hz = " & Merge_Max_Expr (T & ".freq_max_hz", "excluded.freq_max_hz") & "," &
        "inv_samples = " & T & ".inv_samples + 1;";
   end Make_Inv_Rollup_SQL;

   function Make_KSEM_Rollup_SQL
     (Table_Name   : String;
      Key_Col      : String;
      Ts_Col       : String;
      Strftime_Fmt : String) return String
   is
      T : constant String := Table_Name;
      Imp_Min_M : constant String :=
        Merge_Min_Expr (T & ".imp_energy_min_wh", "excluded.imp_energy_min_wh");
      Imp_Max_M : constant String :=
        Merge_Max_Expr (T & ".imp_energy_max_wh", "excluded.imp_energy_max_wh");
      Exp_Min_M : constant String :=
        Merge_Min_Expr (T & ".exp_energy_min_wh", "excluded.exp_energy_min_wh");
      Exp_Max_M : constant String :=
        Merge_Max_Expr (T & ".exp_energy_max_wh", "excluded.exp_energy_max_wh");
   begin
      return
        "INSERT INTO " & T & " (" &
        Key_Col & "," & Ts_Col & ",import_wh,export_wh," &
        "imp_energy_min_wh,imp_energy_max_wh,exp_energy_min_wh,exp_energy_max_wh," &
        "peak_import_w,peak_export_w,peak_load_w," &
        "voltage_min_v,voltage_max_v,freq_min_hz,freq_max_hz,ksem_samples" &
        ") VALUES (" &
        "strftime('" & Strftime_Fmt & "', ?1 / 1000, 'unixepoch', 'localtime')," &
        "?1,0.0,0.0,?2,?2,?3,?3,?4,?5,?6,?7,?8,?9,?10,1" &
        ") ON CONFLICT(" & Key_Col & ") DO UPDATE SET " &
        Ts_Col & " = MIN(" & T & "." & Ts_Col & ", excluded." & Ts_Col & ")," &
        "imp_energy_min_wh = " & Imp_Min_M & "," &
        "imp_energy_max_wh = " & Imp_Max_M & "," &
        "import_wh = MAX(0.0, COALESCE((" & Imp_Max_M & ") - (" & Imp_Min_M & "), 0.0))," &
        "exp_energy_min_wh = " & Exp_Min_M & "," &
        "exp_energy_max_wh = " & Exp_Max_M & "," &
        "export_wh = MAX(0.0, COALESCE((" & Exp_Max_M & ") - (" & Exp_Min_M & "), 0.0))," &
        "peak_import_w = " & Merge_Max_Expr (T & ".peak_import_w", "excluded.peak_import_w") & "," &
        "peak_export_w = " & Merge_Max_Expr (T & ".peak_export_w", "excluded.peak_export_w") & "," &
        "peak_load_w = " & Merge_Max_Expr (T & ".peak_load_w", "excluded.peak_load_w") & "," &
        "voltage_min_v = " & Merge_Min_Expr (T & ".voltage_min_v", "excluded.voltage_min_v") & "," &
        "voltage_max_v = " & Merge_Max_Expr (T & ".voltage_max_v", "excluded.voltage_max_v") & "," &
        "freq_min_hz = " & Merge_Min_Expr (T & ".freq_min_hz", "excluded.freq_min_hz") & "," &
        "freq_max_hz = " & Merge_Max_Expr (T & ".freq_max_hz", "excluded.freq_max_hz") & "," &
        "ksem_samples = " & T & ".ksem_samples + 1;";
   end Make_KSEM_Rollup_SQL;

   procedure Phase_Voltage_Bounds
     (V1, V2, V3 : Float;
      Has_Min    : out Boolean;
      V_Min      : out Float;
      Has_Max    : out Boolean;
      V_Max      : out Float)
   is
      Vs : constant array (1 .. 3) of Float := [V1, V2, V3];
   begin
      Has_Min := False;
      Has_Max := False;
      V_Min   := 0.0;
      V_Max   := 0.0;
      for V of Vs loop
         if V'Valid and then V > 50.0 and then V <= 1000.0 then
            if not Has_Min or else V < V_Min then
               V_Min   := V;
               Has_Min := True;
            end if;
            if not Has_Max or else V > V_Max then
               V_Max   := V;
               Has_Max := True;
            end if;
         end if;
      end loop;
   end Phase_Voltage_Bounds;

   procedure Upsert_Inv_Rollup
     (Stmt    : Sql_Statement;
      S       : Inverter_Sample;
      PV_W    : Float;
      Has_Ld  : Boolean;
      Load_W  : Float;
      Has_VLo : Boolean;
      V_Lo    : Float;
      Has_VHi : Boolean;
      V_Hi    : Float;
      Has_FLo : Boolean;
      F_Lo    : Float;
      Has_FHi : Boolean;
      F_Hi    : Float)
   is
      Dummy : Integer;
      pragma Unreferenced (Dummy);
   begin
      Reset (Stmt);
      Clear_Bindings (Stmt);
      Bind (Stmt, 1, S.Ts_Ms);
      if S.AC_Energy_Wh'Valid and then S.AC_Energy_Wh > 0.0 then
         Bind_Opt_Float (Stmt, 2, S.AC_Energy_Wh);
      else
         Bind_Null (Stmt, 2);
      end if;
      Bind_Opt_Float (Stmt, 3, PV_W);
      if Has_Ld then
         Bind_Opt_Float (Stmt, 4, Load_W);
      else
         Bind_Null (Stmt, 4);
      end if;
      if Has_VLo then
         Bind_Opt_Float (Stmt, 5, V_Lo);
      else
         Bind_Null (Stmt, 5);
      end if;
      if Has_VHi then
         Bind_Opt_Float (Stmt, 6, V_Hi);
      else
         Bind_Null (Stmt, 6);
      end if;
      if Has_FLo then
         Bind_Opt_Float (Stmt, 7, F_Lo);
      else
         Bind_Null (Stmt, 7);
      end if;
      if Has_FHi then
         Bind_Opt_Float (Stmt, 8, F_Hi);
      else
         Bind_Null (Stmt, 8);
      end if;
      Dummy := Step (Stmt);
      Reset (Stmt);
   end Upsert_Inv_Rollup;

   procedure Upsert_KSEM_Rollup
     (Stmt    : Sql_Statement;
      K       : KSEM_Sample;
      Imp_W   : Float;
      Exp_W   : Float;
      Load_W  : Float;
      Has_VLo : Boolean;
      V_Lo    : Float;
      Has_VHi : Boolean;
      V_Hi    : Float;
      Has_FLo : Boolean;
      F_Lo    : Float;
      Has_FHi : Boolean;
      F_Hi    : Float)
   is
      Dummy : Integer;
      pragma Unreferenced (Dummy);
   begin
      Reset (Stmt);
      Clear_Bindings (Stmt);
      Bind (Stmt, 1, K.Ts_Ms);
      if K.Total_Imp_Wh'Valid and then K.Total_Imp_Wh > 0.0 then
         Bind_Opt_Float (Stmt, 2, K.Total_Imp_Wh);
      else
         Bind_Null (Stmt, 2);
      end if;
      if K.Total_Exp_Wh'Valid and then K.Total_Exp_Wh > 0.0 then
         Bind_Opt_Float (Stmt, 3, K.Total_Exp_Wh);
      else
         Bind_Null (Stmt, 3);
      end if;
      Bind_Opt_Float (Stmt, 4, Imp_W);
      Bind_Opt_Float (Stmt, 5, Exp_W);
      Bind_Opt_Float (Stmt, 6, Load_W);
      if Has_VLo then
         Bind_Opt_Float (Stmt, 7, V_Lo);
      else
         Bind_Null (Stmt, 7);
      end if;
      if Has_VHi then
         Bind_Opt_Float (Stmt, 8, V_Hi);
      else
         Bind_Null (Stmt, 8);
      end if;
      if Has_FLo then
         Bind_Opt_Float (Stmt, 9, F_Lo);
      else
         Bind_Null (Stmt, 9);
      end if;
      if Has_FHi then
         Bind_Opt_Float (Stmt, 10, F_Hi);
      else
         Bind_Null (Stmt, 10);
      end if;
      Dummy := Step (Stmt);
      Reset (Stmt);
   end Upsert_KSEM_Rollup;

   -----------------------
   -- Initialize_Schema --
   -----------------------

   procedure Initialize_Schema (DB_Path : String) is
      DB       : DB_Descriptor := null;
      Prev_Ver : Unbounded_String;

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

      Prev_Ver := To_Unbounded_String (Get_Schema_User_Version (DB));

      if To_String (Prev_Ver) = "1" then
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
      --  Schema v4: Permanent hourly & daily rollup summary tables (never evicted)
      declare
         Summary_Cols_Tail : constant String :=
           "  yield_wh REAL NOT NULL DEFAULT 0," &
           "  import_wh REAL NOT NULL DEFAULT 0," &
           "  export_wh REAL NOT NULL DEFAULT 0," &
           "  inv_energy_min_wh REAL," &
           "  inv_energy_max_wh REAL," &
           "  imp_energy_min_wh REAL," &
           "  imp_energy_max_wh REAL," &
           "  exp_energy_min_wh REAL," &
           "  exp_energy_max_wh REAL," &
           "  peak_pv_w REAL," &
           "  peak_load_w REAL," &
           "  peak_import_w REAL," &
           "  peak_export_w REAL," &
           "  voltage_min_v REAL," &
           "  voltage_max_v REAL," &
           "  freq_min_hz REAL," &
           "  freq_max_hz REAL," &
           "  inv_samples INTEGER NOT NULL DEFAULT 0," &
           "  ksem_samples INTEGER NOT NULL DEFAULT 0";
      begin
         Exec (DB,
           "CREATE TABLE IF NOT EXISTS hourly_summary (" &
           "  hour_key TEXT PRIMARY KEY," &
           "  hour_ts_ms INTEGER NOT NULL," &
           Summary_Cols_Tail &
           ") WITHOUT ROWID;");
         Exec (DB, "CREATE INDEX IF NOT EXISTS idx_hourly_ts ON hourly_summary (hour_ts_ms);");

         Exec (DB,
           "CREATE TABLE IF NOT EXISTS daily_summary (" &
           "  day_key TEXT PRIMARY KEY," &
           "  day_ts_ms INTEGER NOT NULL," &
           Summary_Cols_Tail &
           ") WITHOUT ROWID;");
         Exec (DB, "CREATE INDEX IF NOT EXISTS idx_daily_ts ON daily_summary (day_ts_ms);");
      end;

      if To_String (Prev_Ver) /= "4"
        and then Count_Table (DB, "SELECT COUNT(*) FROM daily_summary;") = 0
        and then (Count_Table (DB, "SELECT COUNT(*) FROM inverter_samples;") > 0
                  or else Count_Table (DB, "SELECT COUNT(*) FROM ksem_samples;") > 0)
      then
         Exec (DB, "BEGIN IMMEDIATE;");
         begin
            Exec (DB,
              "INSERT OR REPLACE INTO hourly_summary (" &
              "hour_key,hour_ts_ms,yield_wh,inv_energy_min_wh,inv_energy_max_wh," &
              "peak_pv_w,voltage_min_v,voltage_max_v,freq_min_hz,freq_max_hz,inv_samples) " &
              "SELECT " &
              "strftime('%Y-%m-%d %H', ts_ms / 1000, 'unixepoch', 'localtime') AS hk," &
              "MIN(ts_ms)," &
              "MAX(0.0, COALESCE(MAX(CASE WHEN ac_energy_wh > 0 THEN ac_energy_wh END) - " &
              "MIN(CASE WHEN ac_energy_wh > 0 THEN ac_energy_wh END), 0.0))," &
              "MIN(CASE WHEN ac_energy_wh > 0 THEN ac_energy_wh END)," &
              "MAX(CASE WHEN ac_energy_wh > 0 THEN ac_energy_wh END)," &
              "MAX(CASE WHEN dc_power_w >= 0 THEN dc_power_w ELSE 0.0 END)," &
              "MIN(NULLIF(MIN(" &
              "  COALESCE(CASE WHEN ac_voltage_l1 > 50 THEN ac_voltage_l1 END, 999999.0)," &
              "  COALESCE(CASE WHEN ac_voltage_l2 > 50 THEN ac_voltage_l2 END, 999999.0)," &
              "  COALESCE(CASE WHEN ac_voltage_l3 > 50 THEN ac_voltage_l3 END, 999999.0)" &
              "), 999999.0))," &
              "MAX(NULLIF(MAX(" &
              "  COALESCE(CASE WHEN ac_voltage_l1 > 50 THEN ac_voltage_l1 END, 0.0)," &
              "  COALESCE(CASE WHEN ac_voltage_l2 > 50 THEN ac_voltage_l2 END, 0.0)," &
              "  COALESCE(CASE WHEN ac_voltage_l3 > 50 THEN ac_voltage_l3 END, 0.0)" &
              "), 0.0))," &
              "MIN(CASE WHEN ac_freq_hz > 1 THEN ac_freq_hz END)," &
              "MAX(CASE WHEN ac_freq_hz > 1 THEN ac_freq_hz END)," &
              "COUNT(*) " &
              "FROM inverter_samples GROUP BY hk;");

            Exec (DB,
              "INSERT INTO hourly_summary (" &
              "hour_key,hour_ts_ms,import_wh,export_wh," &
              "imp_energy_min_wh,imp_energy_max_wh,exp_energy_min_wh,exp_energy_max_wh," &
              "peak_import_w,peak_export_w,peak_load_w," &
              "voltage_min_v,voltage_max_v,freq_min_hz,freq_max_hz,ksem_samples) " &
              "SELECT " &
              "strftime('%Y-%m-%d %H', ts_ms / 1000, 'unixepoch', 'localtime') AS hk," &
              "MIN(ts_ms)," &
              "MAX(0.0, COALESCE(MAX(CASE WHEN total_imp_wh > 0 THEN total_imp_wh END) - " &
              "MIN(CASE WHEN total_imp_wh > 0 THEN total_imp_wh END), 0.0))," &
              "MAX(0.0, COALESCE(MAX(CASE WHEN total_exp_wh > 0 THEN total_exp_wh END) - " &
              "MIN(CASE WHEN total_exp_wh > 0 THEN total_exp_wh END), 0.0))," &
              "MIN(CASE WHEN total_imp_wh > 0 THEN total_imp_wh END)," &
              "MAX(CASE WHEN total_imp_wh > 0 THEN total_imp_wh END)," &
              "MIN(CASE WHEN total_exp_wh > 0 THEN total_exp_wh END)," &
              "MAX(CASE WHEN total_exp_wh > 0 THEN total_exp_wh END)," &
              "MAX(CASE WHEN total_power_w > 0 THEN total_power_w ELSE 0.0 END)," &
              "MAX(CASE WHEN total_power_w < 0 THEN -total_power_w ELSE 0.0 END)," &
              "MAX(CASE WHEN total_power_w > 0 THEN total_power_w ELSE 0.0 END)," &
              "MIN(NULLIF(MIN(" &
              "  COALESCE(CASE WHEN l1_voltage_v > 50 THEN l1_voltage_v END, 999999.0)," &
              "  COALESCE(CASE WHEN l2_voltage_v > 50 THEN l2_voltage_v END, 999999.0)," &
              "  COALESCE(CASE WHEN l3_voltage_v > 50 THEN l3_voltage_v END, 999999.0)" &
              "), 999999.0))," &
              "MAX(NULLIF(MAX(" &
              "  COALESCE(CASE WHEN l1_voltage_v > 50 THEN l1_voltage_v END, 0.0)," &
              "  COALESCE(CASE WHEN l2_voltage_v > 50 THEN l2_voltage_v END, 0.0)," &
              "  COALESCE(CASE WHEN l3_voltage_v > 50 THEN l3_voltage_v END, 0.0)" &
              "), 0.0))," &
              "MIN(CASE WHEN freq_hz > 1 THEN freq_hz END)," &
              "MAX(CASE WHEN freq_hz > 1 THEN freq_hz END)," &
              "COUNT(*) " &
              "FROM ksem_samples GROUP BY hk " &
              "ON CONFLICT(hour_key) DO UPDATE SET " &
              "hour_ts_ms = MIN(hourly_summary.hour_ts_ms, excluded.hour_ts_ms)," &
              "import_wh = excluded.import_wh," &
              "export_wh = excluded.export_wh," &
              "imp_energy_min_wh = excluded.imp_energy_min_wh," &
              "imp_energy_max_wh = excluded.imp_energy_max_wh," &
              "exp_energy_min_wh = excluded.exp_energy_min_wh," &
              "exp_energy_max_wh = excluded.exp_energy_max_wh," &
              "peak_import_w = excluded.peak_import_w," &
              "peak_export_w = excluded.peak_export_w," &
              "peak_load_w = excluded.peak_load_w," &
              "voltage_min_v = " & Merge_Min_Expr ("hourly_summary.voltage_min_v", "excluded.voltage_min_v") & "," &
              "voltage_max_v = " & Merge_Max_Expr ("hourly_summary.voltage_max_v", "excluded.voltage_max_v") & "," &
              "freq_min_hz = " & Merge_Min_Expr ("hourly_summary.freq_min_hz", "excluded.freq_min_hz") & "," &
              "freq_max_hz = " & Merge_Max_Expr ("hourly_summary.freq_max_hz", "excluded.freq_max_hz") & "," &
              "ksem_samples = excluded.ksem_samples;");

            Exec (DB,
              "WITH inv_m AS (" &
              "  SELECT (ts_ms / 60000) AS m, AVG(ac_power_w) AS ac_w, MIN(ts_ms) AS ts0 " &
              "  FROM inverter_samples GROUP BY m" &
              "), ksem_m AS (" &
              "  SELECT (ts_ms / 60000) AS m, AVG(total_power_w) AS grid_w, MIN(ts_ms) AS ts0 " &
              "  FROM ksem_samples GROUP BY m" &
              "), peaks AS (" &
              "  SELECT strftime('%Y-%m-%d %H', COALESCE(k.ts0, i.ts0) / 1000, 'unixepoch', 'localtime') AS hk," &
              "         MAX(MAX(0.0, COALESCE(i.ac_w, 0.0) + COALESCE(k.grid_w, 0.0))) AS p_load " &
              "  FROM ksem_m k LEFT JOIN inv_m i ON i.m = k.m " &
              "  GROUP BY hk" &
              ") " &
              "UPDATE hourly_summary " &
              "SET peak_load_w = MAX(COALESCE(peak_load_w, 0.0), " &
              "  COALESCE((SELECT p_load FROM peaks WHERE peaks.hk = hourly_summary.hour_key), 0.0)) " &
              "WHERE EXISTS (SELECT 1 FROM peaks WHERE peaks.hk = hourly_summary.hour_key);");

            Exec (DB,
              "INSERT OR REPLACE INTO daily_summary (" &
              "day_key,day_ts_ms,yield_wh,import_wh,export_wh," &
              "inv_energy_min_wh,inv_energy_max_wh,imp_energy_min_wh,imp_energy_max_wh," &
              "exp_energy_min_wh,exp_energy_max_wh," &
              "peak_pv_w,peak_load_w,peak_import_w,peak_export_w," &
              "voltage_min_v,voltage_max_v,freq_min_hz,freq_max_hz,inv_samples,ksem_samples) " &
              "SELECT " &
              "substr(hour_key, 1, 10) AS dk," &
              "MIN(hour_ts_ms)," &
              "MAX(0.0, COALESCE(MAX(inv_energy_max_wh) - MIN(inv_energy_min_wh), 0.0))," &
              "MAX(0.0, COALESCE(MAX(imp_energy_max_wh) - MIN(imp_energy_min_wh), 0.0))," &
              "MAX(0.0, COALESCE(MAX(exp_energy_max_wh) - MIN(exp_energy_min_wh), 0.0))," &
              "MIN(inv_energy_min_wh), MAX(inv_energy_max_wh)," &
              "MIN(imp_energy_min_wh), MAX(imp_energy_max_wh)," &
              "MIN(exp_energy_min_wh), MAX(exp_energy_max_wh)," &
              "MAX(peak_pv_w), MAX(peak_load_w), MAX(peak_import_w), MAX(peak_export_w)," &
              "MIN(voltage_min_v), MAX(voltage_max_v)," &
              "MIN(freq_min_hz), MAX(freq_max_hz)," &
              "SUM(inv_samples), SUM(ksem_samples) " &
              "FROM hourly_summary GROUP BY dk;");

            Exec (DB, "COMMIT;");
         exception
            when others =>
               Try_Rollback (DB);
               raise;
         end;
      end if;

      Exec (DB, "PRAGMA user_version = 4;");

      Close (DB);
   exception
      when others =>
         Close (DB);
         raise;
   end Initialize_Schema;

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

      Prepare
        (H.DB,
         Make_Inv_Rollup_SQL ("hourly_summary", "hour_key", "hour_ts_ms", "%Y-%m-%d %H"),
         H.Stmt_Hour_Inv);
      Prepare
        (H.DB,
         Make_Inv_Rollup_SQL ("daily_summary", "day_key", "day_ts_ms", "%Y-%m-%d"),
         H.Stmt_Day_Inv);
      Prepare
        (H.DB,
         Make_KSEM_Rollup_SQL ("hourly_summary", "hour_key", "hour_ts_ms", "%Y-%m-%d %H"),
         H.Stmt_Hour_KSEM);
      Prepare
        (H.DB,
         Make_KSEM_Rollup_SQL ("daily_summary", "day_key", "day_ts_ms", "%Y-%m-%d"),
         H.Stmt_Day_KSEM);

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
      Finalize (H.Stmt_Hour_Inv);
      Finalize (H.Stmt_Hour_KSEM);
      Finalize (H.Stmt_Day_Inv);
      Finalize (H.Stmt_Day_KSEM);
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

               --  Update permanent hourly & daily rollups (preferring raw pre-PT1 extrema)
               declare
                  Has_VLo, Has_VHi : Boolean := False;
                  V_Lo, V_Hi       : Float := 0.0;
                  Has_FLo, Has_FHi : Boolean := False;
                  F_Lo, F_Hi       : Float := 0.0;
                  Has_Ld           : Boolean := False;
                  Load_W           : Float := 0.0;
                  AC_W             : constant Float :=
                    (if S.AC_Power_W'Valid then S.AC_Power_W else 0.0);
                  DC_W             : constant Float :=
                    Float'Max (0.0, (if S.DC_Power_W'Valid then S.DC_Power_W else 0.0));
                  PV_Peak          : constant Float :=
                    (if S.Has_Raw_Extrema then Float'Max (S.Raw_Peak_PV_W, DC_W) else DC_W);
                  AC_Peak          : constant Float :=
                    (if S.Has_Raw_Extrema then Float'Max (S.Raw_Peak_AC_W, Float'Max (0.0, AC_W))
                     else Float'Max (0.0, AC_W));
               begin
                  if S.Ts_Ms >= H.Last_Inv_Ts_Ms then
                     H.Last_Inv_AC_W  := AC_W;
                     H.Last_Inv_Ts_Ms := S.Ts_Ms;
                  end if;
                  if H.Last_KSEM_Ts_Ms > 0
                    and then abs (S.Ts_Ms - H.Last_KSEM_Ts_Ms) <= 30_000
                  then
                     Has_Ld := True;
                     Load_W := Float'Max (0.0, AC_Peak + H.Last_KSEM_W);
                  end if;
                  if S.Has_Grid_Metrics then
                     if S.Has_Raw_Extrema and then S.Raw_V_Min_V > 50.0 and then S.Raw_V_Max_V > 50.0 then
                        Has_VLo := True; V_Lo := S.Raw_V_Min_V;
                        Has_VHi := True; V_Hi := S.Raw_V_Max_V;
                     else
                        Phase_Voltage_Bounds
                          (S.AC_Voltage_L1_V, S.AC_Voltage_L2_V, S.AC_Voltage_L3_V,
                           Has_VLo, V_Lo, Has_VHi, V_Hi);
                     end if;
                     if S.Has_Raw_Extrema and then S.Raw_F_Min_Hz > 1.0 and then S.Raw_F_Max_Hz > 1.0 then
                        Has_FLo := True; F_Lo := S.Raw_F_Min_Hz;
                        Has_FHi := True; F_Hi := S.Raw_F_Max_Hz;
                     elsif S.AC_Frequency_Hz'Valid and then S.AC_Frequency_Hz > 1.0 then
                        Has_FLo := True; F_Lo := S.AC_Frequency_Hz;
                        Has_FHi := True; F_Hi := S.AC_Frequency_Hz;
                     end if;
                  end if;
                  Upsert_Inv_Rollup
                    (H.Stmt_Hour_Inv, S, PV_Peak, Has_Ld, Load_W,
                     Has_VLo, V_Lo, Has_VHi, V_Hi, Has_FLo, F_Lo, Has_FHi, F_Hi);
                  Upsert_Inv_Rollup
                    (H.Stmt_Day_Inv, S, PV_Peak, Has_Ld, Load_W,
                     Has_VLo, V_Lo, Has_VHi, V_Hi, Has_FLo, F_Lo, Has_FHi, F_Hi);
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

               --  Update permanent hourly & daily rollups (preferring raw pre-PT1 extrema)
               declare
                  Has_VLo, Has_VHi : Boolean := False;
                  V_Lo, V_Hi       : Float := 0.0;
                  Has_FLo, Has_FHi : Boolean := False;
                  F_Lo, F_Hi       : Float := 0.0;
                  Grid_W           : constant Float :=
                    (if K.Total_Power_W'Valid then K.Total_Power_W else 0.0);
                  Max_Grid_W       : constant Float :=
                    (if K.Has_Raw_Extrema then Float'Max (K.Raw_Max_Grid_W, Grid_W) else Grid_W);
                  Min_Grid_W       : constant Float :=
                    (if K.Has_Raw_Extrema then Float'Min (K.Raw_Min_Grid_W, Grid_W) else Grid_W);
                  Imp_Peak_W       : constant Float := Float'Max (0.0, Max_Grid_W);
                  Exp_Peak_W       : constant Float := Float'Max (0.0, -Min_Grid_W);
                  Inv_W            : Float := 0.0;
                  Load_W           : Float;
               begin
                  if K.Ts_Ms >= H.Last_KSEM_Ts_Ms then
                     H.Last_KSEM_W     := Grid_W;
                     H.Last_KSEM_Ts_Ms := K.Ts_Ms;
                  end if;
                  if H.Last_Inv_Ts_Ms > 0
                    and then abs (K.Ts_Ms - H.Last_Inv_Ts_Ms) <= 30_000
                  then
                     Inv_W := H.Last_Inv_AC_W;
                  end if;
                  Load_W := Float'Max (0.0, Inv_W + Max_Grid_W);
                  if K.Has_Raw_Extrema and then K.Raw_V_Min_V > 50.0 and then K.Raw_V_Max_V > 50.0 then
                     Has_VLo := True; V_Lo := K.Raw_V_Min_V;
                     Has_VHi := True; V_Hi := K.Raw_V_Max_V;
                  else
                     Phase_Voltage_Bounds
                       (K.L1.Voltage_V, K.L2.Voltage_V, K.L3.Voltage_V,
                        Has_VLo, V_Lo, Has_VHi, V_Hi);
                  end if;
                  if K.Has_Raw_Extrema and then K.Raw_F_Min_Hz > 1.0 and then K.Raw_F_Max_Hz > 1.0 then
                     Has_FLo := True; F_Lo := K.Raw_F_Min_Hz;
                     Has_FHi := True; F_Hi := K.Raw_F_Max_Hz;
                  elsif K.Frequency_Hz'Valid and then K.Frequency_Hz > 1.0 then
                     Has_FLo := True; F_Lo := K.Frequency_Hz;
                     Has_FHi := True; F_Hi := K.Frequency_Hz;
                  end if;
                  Upsert_KSEM_Rollup
                    (H.Stmt_Hour_KSEM, K, Imp_Peak_W, Exp_Peak_W, Load_W,
                     Has_VLo, V_Lo, Has_VHi, V_Hi, Has_FLo, F_Lo, Has_FHi, F_Hi);
                  Upsert_KSEM_Rollup
                    (H.Stmt_Day_KSEM, K, Imp_Peak_W, Exp_Peak_W, Load_W,
                     Has_VLo, V_Lo, Has_VHi, V_Hi, Has_FLo, F_Lo, Has_FHi, F_Hi);
               end;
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

   -----------------------------
   -- Query_Grid_Quality_JSON --
   -----------------------------

   function Query_Grid_Quality_JSON
     (DB_Path : String;
      From_Ms : Monitor.Time.Timestamp_Ms;
      To_Ms   : Monitor.Time.Timestamp_Ms) return Unbounded_String
   is
      package Dbl_Vecs is new Ada.Containers.Vectors (Positive, IEEE_Float_64);
      package Dbl_Sort is new Dbl_Vecs.Generic_Sorting;

      type Phase_Triple is array (1 .. 3) of IEEE_Float_64;
      type Phase_Vecs   is array (1 .. 3) of Dbl_Vecs.Vector;

      type Bucket_10m is record
         Ts_Ms  : Integer_64 := 0;
         V      : Phase_Triple := [0.0, 0.0, 0.0];
         Unb    : IEEE_Float_64 := 0.0;
         P      : Phase_Triple := [0.0, 0.0, 0.0];
      end record;
      package B10m_Vecs is new Ada.Containers.Vectors (Positive, Bucket_10m);

      type Bucket_10s is record
         Ts_Ms : Integer_64 := 0;
         V     : Phase_Triple := [0.0, 0.0, 0.0];
         I_Sgn : Phase_Triple := [0.0, 0.0, 0.0];
      end record;
      package B10s_Vecs is new Ada.Containers.Vectors (Positive, Bucket_10s);

      type Step_Record is record
         Ts_Ms   : Integer_64 := 0;
         Is_3P   : Boolean := False;
         Channel : Unbounded_String;
         Delta_I : IEEE_Float_64 := 0.0;
         Delta_V : IEEE_Float_64 := 0.0;
         R_mOhm  : IEEE_Float_64 := 0.0;
      end record;
      package Step_Vecs is new Ada.Containers.Vectors (Positive, Step_Record);

      function Safe_Sqrt (X : IEEE_Float_64) return IEEE_Float_64 is
      begin
         if not X'Valid or else X <= 0.0 then
            return 0.0;
         end if;
         return IEEE_Float_64 (Ada.Numerics.Long_Elementary_Functions.Sqrt (Long_Float (X)));
      end Safe_Sqrt;

      function Percentile (Sorted : Dbl_Vecs.Vector; P : Long_Float) return IEEE_Float_64 is
         N : constant Natural := Natural (Sorted.Length);
      begin
         if N = 0 then
            return 0.0;
         elsif N = 1 then
            return Sorted (1);
         end if;
         declare
            Pos  : constant Long_Float := Long_Float'Max (0.0, Long_Float'Min (1.0, P))
                   * Long_Float (N - 1);
            Lo   : constant Positive := Positive (Integer (Long_Float'Floor (Pos)) + 1);
            Hi   : constant Positive := Positive'Min (N, Lo + 1);
            Frac : constant Long_Float := Pos - Long_Float (Lo - 1);
         begin
            return IEEE_Float_64
              (Long_Float (Sorted.Element (Lo))
               + Frac * (Long_Float (Sorted.Element (Hi)) - Long_Float (Sorted.Element (Lo))));
         end;
      end Percentile;

      function Mean_Vec (V : Dbl_Vecs.Vector) return IEEE_Float_64 is
         Sum : Long_Float := 0.0;
      begin
         if V.Is_Empty then
            return 0.0;
         end if;
         for X of V loop
            Sum := Sum + Long_Float (X);
         end loop;
         return IEEE_Float_64 (Sum / Long_Float (V.Length));
      end Mean_Vec;

      function In_Band_Pct
        (V : Dbl_Vecs.Vector; Low_Val, High_Val : IEEE_Float_64) return IEEE_Float_64
      is
         Hits : Natural := 0;
      begin
         if V.Is_Empty then
            return 0.0;
         end if;
         for X of V loop
            if X >= Low_Val and then X <= High_Val then
               Hits := Hits + 1;
            end if;
         end loop;
         return IEEE_Float_64 (100.0 * Long_Float (Hits) / Long_Float (V.Length));
      end In_Band_Pct;

      function Build_Phase_Voltage_Obj
        (V : in out Dbl_Vecs.Vector; OK : out Boolean) return Ada_JSON.JSON_Value
      is
         Obj  : constant Ada_JSON.JSON_Value := Ada_JSON.Create_Object;
         N    : constant Natural := Natural (V.Length);
         MinV : IEEE_Float_64 := 0.0;
         MaxV : IEEE_Float_64 := 0.0;
         InB  : IEEE_Float_64 := 0.0;
      begin
         Dbl_Sort.Sort (V);
         if N > 0 then
            MinV := V (1);
            MaxV := V (N);
            InB  := In_Band_Pct (V, 207.0, 253.0);
         end if;
         OK := N > 0 and then InB >= 95.0 and then MinV >= 195.5 and then MaxV <= 253.0;
         Monitor.JSON.Set_Safe_Double (Obj, "min_v", MinV, 2);
         Monitor.JSON.Set_Safe_Double (Obj, "p05_v", Percentile (V, 0.05), 2);
         Monitor.JSON.Set_Safe_Double (Obj, "avg_v", Mean_Vec (V), 2);
         Monitor.JSON.Set_Safe_Double (Obj, "p95_v", Percentile (V, 0.95), 2);
         Monitor.JSON.Set_Safe_Double (Obj, "max_v", MaxV, 2);
         Monitor.JSON.Set_Safe_Double (Obj, "in_band_pct", InB, 2);
         Ada_JSON.Set_Field (Obj, "compliant", OK);
         return Obj;
      end Build_Phase_Voltage_Obj;

      procedure Set_Opt_Median
        (Obj : Ada_JSON.JSON_Value; Name : String; V : in out Dbl_Vecs.Vector)
      is
      begin
         if V.Is_Empty then
            Ada_JSON.Set_Field (Obj, Name, Ada_JSON.JSON_Null);
         else
            Dbl_Sort.Sort (V);
            Monitor.JSON.Set_Safe_Double (Obj, Name, Percentile (V, 0.5), 1);
         end if;
      end Set_Opt_Median;

      DB   : DB_Descriptor := null;
      Stmt : Sql_Statement := null;
      Root : constant Ada_JSON.JSON_Value := Ada_JSON.Create_Object;

      Sample_Count : Integer_64 := 0;
      L_Avg_W      : Phase_Triple := [0.0, 0.0, 0.0];
      L_Max_W      : Phase_Triple := [0.0, 0.0, 0.0];
      L_Avg_A      : Phase_Triple := [0.0, 0.0, 0.0];
      L_Max_A      : Phase_Triple := [0.0, 0.0, 0.0];
      L_Sum_Abs_W  : Phase_Triple := [0.0, 0.0, 0.0];
      Max_Spread_W : IEEE_Float_64 := 0.0;
      Max_Spread_A : IEEE_Float_64 := 0.0;

      V_Vecs       : Phase_Vecs;
      Unb_Vec      : Dbl_Vecs.Vector;
      B10m         : B10m_Vecs.Vector;

      Freq_Vec     : Dbl_Vecs.Vector;
      B10s         : B10s_Vecs.Vector;
      Sym_R        : Phase_Vecs;
      Asym_R       : Phase_Vecs;
      All_Sym_R    : Dbl_Vecs.Vector;
      All_Asym_R   : Dbl_Vecs.Vector;
      Steps        : Step_Vecs.Vector;
      Freq_From_Ms : constant Integer_64 := Integer_64'Max (From_Ms, To_Ms - 7 * 86_400_000);
   begin
      Ada_JSON.Set_Field (Root, "from_ms", Ada_JSON.Int_64 (From_Ms));
      Ada_JSON.Set_Field (Root, "to_ms", Ada_JSON.Int_64 (To_Ms));

      Open_Read_Only (DB, DB_Path);

      --  1. Overall phase asymmetry & sample count
      Prepare
        (DB,
         "SELECT COUNT(*), " &
         "AVG(l1_power_w), AVG(l2_power_w), AVG(l3_power_w), " &
         "MAX(ABS(l1_power_w)), MAX(ABS(l2_power_w)), MAX(ABS(l3_power_w)), " &
         "AVG(l1_current_a), AVG(l2_current_a), AVG(l3_current_a), " &
         "MAX(l1_current_a), MAX(l2_current_a), MAX(l3_current_a), " &
         "SUM(ABS(l1_power_w)), SUM(ABS(l2_power_w)), SUM(ABS(l3_power_w)), " &
         "MAX(MAX(l1_power_w, l2_power_w, l3_power_w) - MIN(l1_power_w, l2_power_w, l3_power_w)), " &
         "MAX(MAX(l1_current_a, l2_current_a, l3_current_a) - MIN(l1_current_a, l2_current_a, l3_current_a)) " &
         "FROM ksem_samples WHERE ts_ms BETWEEN ? AND ?;",
         Stmt);
      Bind (Stmt, 1, From_Ms);
      Bind (Stmt, 2, To_Ms);
      if Step (Stmt) = SQLITE_ROW then
         Sample_Count := Col_I64 (Stmt, 0);
         for P in 1 .. 3 loop
            L_Avg_W (P)     := Col_Double (Stmt, P);
            L_Max_W (P)     := Col_Double (Stmt, 3 + P);
            L_Avg_A (P)     := Col_Double (Stmt, 6 + P);
            L_Max_A (P)     := Col_Double (Stmt, 9 + P);
            L_Sum_Abs_W (P) := Col_Double (Stmt, 12 + P);
         end loop;
         Max_Spread_W := Col_Double (Stmt, 16);
         Max_Spread_A := Col_Double (Stmt, 17);
      end if;
      Finalize (Stmt);
      Ada_JSON.Set_Field (Root, "sample_count", Ada_JSON.Int_64 (Sample_Count));

      --  2. EN 50160 10-minute RMS voltage, unbalance, and phase-share timeline
      Prepare
        (DB,
         "SELECT (ts_ms / 600000) * 600000 AS b, " &
         "AVG(l1_voltage_v * l1_voltage_v), " &
         "AVG(l2_voltage_v * l2_voltage_v), " &
         "AVG(l3_voltage_v * l3_voltage_v), " &
         "AVG(l1_power_w), AVG(l2_power_w), AVG(l3_power_w) " &
         "FROM ksem_samples " &
         "WHERE ts_ms BETWEEN ? AND ? " &
         "AND l1_voltage_v > 100 AND l2_voltage_v > 100 AND l3_voltage_v > 100 " &
         "GROUP BY b ORDER BY b ASC;",
         Stmt);
      Bind (Stmt, 1, From_Ms);
      Bind (Stmt, 2, To_Ms);
      while Step (Stmt) = SQLITE_ROW loop
         declare
            Rec    : Bucket_10m;
            V_Min  : IEEE_Float_64;
            V_Max  : IEEE_Float_64;
            V_Mean : IEEE_Float_64;
         begin
            Rec.Ts_Ms := Col_I64 (Stmt, 0);
            for P in 1 .. 3 loop
               Rec.V (P) := Safe_Sqrt (Col_Double (Stmt, P));
               Rec.P (P) := Col_Double (Stmt, 3 + P);
               V_Vecs (P).Append (Rec.V (P));
            end loop;
            V_Min  := IEEE_Float_64'Min (Rec.V (1), IEEE_Float_64'Min (Rec.V (2), Rec.V (3)));
            V_Max  := IEEE_Float_64'Max (Rec.V (1), IEEE_Float_64'Max (Rec.V (2), Rec.V (3)));
            V_Mean := (Rec.V (1) + Rec.V (2) + Rec.V (3)) / 3.0;
            if V_Mean > 1.0 then
               Rec.Unb := 100.0 * (V_Max - V_Min) / V_Mean;
               Unb_Vec.Append (Rec.Unb);
            end if;
            B10m.Append (Rec);
         end;
      end loop;
      Finalize (Stmt);

      --  3. EN 50160 10-second frequency & load-step grid impedance (capped to last 7 days)
      Prepare
        (DB,
         "SELECT (ts_ms / 10000) * 10000 AS b, " &
         "AVG(freq_hz), " &
         "AVG(l1_voltage_v), AVG(l2_voltage_v), AVG(l3_voltage_v), " &
         "AVG(CASE WHEN l1_power_w >= 0 THEN l1_current_a ELSE -l1_current_a END), " &
         "AVG(CASE WHEN l2_power_w >= 0 THEN l2_current_a ELSE -l2_current_a END), " &
         "AVG(CASE WHEN l3_power_w >= 0 THEN l3_current_a ELSE -l3_current_a END) " &
         "FROM ksem_samples " &
         "WHERE ts_ms BETWEEN ? AND ? " &
         "AND l1_voltage_v > 100 AND l2_voltage_v > 100 AND l3_voltage_v > 100 " &
         "GROUP BY b ORDER BY b ASC;",
         Stmt);
      Bind (Stmt, 1, Freq_From_Ms);
      Bind (Stmt, 2, To_Ms);
      while Step (Stmt) = SQLITE_ROW loop
         declare
            F   : constant IEEE_Float_64 := Col_Double (Stmt, 1);
            Rec : Bucket_10s;
         begin
            Rec.Ts_Ms := Col_I64 (Stmt, 0);
            if F > 40.0 and then F < 70.0 then
               Freq_Vec.Append (F);
            end if;
            for P in 1 .. 3 loop
               Rec.V (P)     := Col_Double (Stmt, 1 + P);
               Rec.I_Sgn (P) := Col_Double (Stmt, 4 + P);
            end loop;
            B10s.Append (Rec);
         end;
      end loop;
      Finalize (Stmt);
      Close (DB);

      --  Detect clean steady-state load steps (3P balanced -> R_L, 1P -> R_L+N)
      declare
         Len          : constant Natural := Natural (B10s.Length);
         Last_Step_Ts : Integer_64 := 0;
         Steps_3P     : Natural := 0;
         Steps_1P     : Natural := 0;
      begin
         if Len >= 6 then
            for I in 2 .. Len - 3 loop
               declare
                  A_Prev  : constant Bucket_10s := B10s (I - 1);
                  A       : constant Bucket_10s := B10s (I);
                  B_After : constant Bucket_10s := B10s (I + 2);
                  B_Next  : constant Bucket_10s := B10s (I + 3);
                  Contig  : constant Boolean :=
                    B_After.Ts_Ms - A.Ts_Ms <= 30_000
                    and then A.Ts_Ms - A_Prev.Ts_Ms <= 20_000
                    and then B_Next.Ts_Ms - B_After.Ts_Ms <= 20_000
                    and then B_After.Ts_Ms >= Last_Step_Ts + 30_000;
                  Pre_OK  : Boolean := True;
                  Post_OK : Boolean := True;
                  DI      : Phase_Triple := [0.0, 0.0, 0.0];
                  DV      : Phase_Triple := [0.0, 0.0, 0.0];
               begin
                  if Contig then
                     for P in 1 .. 3 loop
                        if abs (A.I_Sgn (P) - A_Prev.I_Sgn (P)) >= 1.0 then
                           Pre_OK := False;
                        end if;
                        if abs (B_Next.I_Sgn (P) - B_After.I_Sgn (P)) >= 1.0 then
                           Post_OK := False;
                        end if;
                        DI (P) := B_After.I_Sgn (P) - A.I_Sgn (P);
                        DV (P) := B_After.V (P) - A.V (P);
                     end loop;

                     if Pre_OK and then Post_OK then
                        declare
                           All_Big   : constant Boolean :=
                             abs (DI (1)) >= 4.0 and then abs (DI (2)) >= 4.0 and then abs (DI (3)) >= 4.0;
                           Same_Sign : constant Boolean :=
                             (DI (1) > 0.0 and then DI (2) > 0.0 and then DI (3) > 0.0)
                             or else (DI (1) < 0.0 and then DI (2) < 0.0 and then DI (3) < 0.0);
                        begin
                           if All_Big and then Same_Sign then
                              declare
                                 Cnt_R  : Natural := 0;
                                 Sum_R  : IEEE_Float_64 := 0.0;
                                 Sum_DI : IEEE_Float_64 := 0.0;
                                 Sum_DV : IEEE_Float_64 := 0.0;
                              begin
                                 for P in 1 .. 3 loop
                                    declare
                                       R : constant IEEE_Float_64 := (-DV (P) / DI (P)) * 1000.0;
                                    begin
                                       if R >= 10.0 and then R <= 1500.0 then
                                          Sym_R (P).Append (R);
                                          All_Sym_R.Append (R);
                                          Sum_R  := Sum_R + R;
                                          Sum_DI := Sum_DI + DI (P);
                                          Sum_DV := Sum_DV + DV (P);
                                          Cnt_R  := Cnt_R + 1;
                                       end if;
                                    end;
                                 end loop;
                                 if Cnt_R > 0 then
                                    Steps_3P     := Steps_3P + 1;
                                    Last_Step_Ts := B_After.Ts_Ms;
                                    Steps.Append
                                      (Step_Record'
                                         (Ts_Ms   => B_After.Ts_Ms,
                                          Is_3P   => True,
                                          Channel => To_Unbounded_String ("L1-L3"),
                                          Delta_I => Sum_DI / IEEE_Float_64 (Cnt_R),
                                          Delta_V => Sum_DV / IEEE_Float_64 (Cnt_R),
                                          R_mOhm  => Sum_R / IEEE_Float_64 (Cnt_R)));
                                 end if;
                              end;
                           else
                              declare
                                 Big_Cnt : Natural := 0;
                                 Big_P   : Positive := 1;
                                 Others_Quiet : Boolean := True;
                              begin
                                 for P in 1 .. 3 loop
                                    if abs (DI (P)) >= 4.0 then
                                       Big_Cnt := Big_Cnt + 1;
                                       Big_P   := P;
                                    elsif abs (DI (P)) >= 1.5 then
                                       Others_Quiet := False;
                                    end if;
                                 end loop;
                                 if Big_Cnt = 1 and then Others_Quiet then
                                    declare
                                       R : constant IEEE_Float_64 := (-DV (Big_P) / DI (Big_P)) * 1000.0;
                                       Ch : constant String :=
                                         (if Big_P = 1 then "L1" elsif Big_P = 2 then "L2" else "L3");
                                    begin
                                       if R >= 10.0 and then R <= 1500.0 then
                                          Asym_R (Big_P).Append (R);
                                          All_Asym_R.Append (R);
                                          Steps_1P     := Steps_1P + 1;
                                          Last_Step_Ts := B_After.Ts_Ms;
                                          Steps.Append
                                            (Step_Record'
                                               (Ts_Ms   => B_After.Ts_Ms,
                                                Is_3P   => False,
                                                Channel => To_Unbounded_String (Ch),
                                                Delta_I => DI (Big_P),
                                                Delta_V => DV (Big_P),
                                                R_mOhm  => R));
                                       end if;
                                    end;
                                 end if;
                              end;
                           end if;
                        end;
                     end if;
                  end if;
               end;
            end loop;
         end if;

         --  Assemble EN 50160 summary object
         declare
            EN_Obj   : constant Ada_JSON.JSON_Value := Ada_JSON.Create_Object;
            Volt_Obj : constant Ada_JSON.JSON_Value := Ada_JSON.Create_Object;
            Unb_Obj  : constant Ada_JSON.JSON_Value := Ada_JSON.Create_Object;
            Freq_Obj : constant Ada_JSON.JSON_Value := Ada_JSON.Create_Object;
            L1_OK    : Boolean := False;
            L2_OK    : Boolean := False;
            L3_OK    : Boolean := False;
            Unb_OK   : Boolean := False;
            Freq_OK  : Boolean := False;
            Unb_N    : constant Natural := Natural (Unb_Vec.Length);
            Unb_Max  : IEEE_Float_64 := 0.0;
            Unb_InB  : IEEE_Float_64 := 0.0;
            Freq_N   : constant Natural := Natural (Freq_Vec.Length);
            F_Min    : IEEE_Float_64 := 0.0;
            F_Max    : IEEE_Float_64 := 0.0;
            F_InB    : IEEE_Float_64 := 0.0;
            F_Tight  : IEEE_Float_64 := 0.0;
         begin
            Ada_JSON.Set_Field (Volt_Obj, "l1", Build_Phase_Voltage_Obj (V_Vecs (1), L1_OK));
            Ada_JSON.Set_Field (Volt_Obj, "l2", Build_Phase_Voltage_Obj (V_Vecs (2), L2_OK));
            Ada_JSON.Set_Field (Volt_Obj, "l3", Build_Phase_Voltage_Obj (V_Vecs (3), L3_OK));
            Ada_JSON.Set_Field (EN_Obj, "voltages", Volt_Obj);

            Dbl_Sort.Sort (Unb_Vec);
            if Unb_N > 0 then
               Unb_Max := Unb_Vec (Unb_N);
               Unb_InB := In_Band_Pct (Unb_Vec, 0.0, 2.0);
            end if;
            Unb_OK := Unb_N > 0 and then Unb_InB >= 95.0;
            Monitor.JSON.Set_Safe_Double (Unb_Obj, "avg_pct", Mean_Vec (Unb_Vec), 2);
            Monitor.JSON.Set_Safe_Double (Unb_Obj, "p95_pct", Percentile (Unb_Vec, 0.95), 2);
            Monitor.JSON.Set_Safe_Double (Unb_Obj, "max_pct", Unb_Max, 2);
            Monitor.JSON.Set_Safe_Double (Unb_Obj, "in_band_pct", Unb_InB, 2);
            Ada_JSON.Set_Field (Unb_Obj, "compliant", Unb_OK);
            Ada_JSON.Set_Field (EN_Obj, "unbalance", Unb_Obj);

            Dbl_Sort.Sort (Freq_Vec);
            if Freq_N > 0 then
               F_Min   := Freq_Vec (1);
               F_Max   := Freq_Vec (Freq_N);
               F_InB   := In_Band_Pct (Freq_Vec, 49.5, 50.5);
               F_Tight := In_Band_Pct (Freq_Vec, 49.9, 50.1);
            end if;
            Freq_OK := Freq_N > 0 and then F_InB >= 99.5 and then F_Min >= 47.0 and then F_Max <= 52.0;
            Monitor.JSON.Set_Safe_Double (Freq_Obj, "min_hz", F_Min, 3);
            Monitor.JSON.Set_Safe_Double (Freq_Obj, "p005_hz", Percentile (Freq_Vec, 0.005), 3);
            Monitor.JSON.Set_Safe_Double (Freq_Obj, "avg_hz", Mean_Vec (Freq_Vec), 4);
            Monitor.JSON.Set_Safe_Double (Freq_Obj, "p995_hz", Percentile (Freq_Vec, 0.995), 3);
            Monitor.JSON.Set_Safe_Double (Freq_Obj, "max_hz", F_Max, 3);
            Monitor.JSON.Set_Safe_Double (Freq_Obj, "in_band_pct", F_InB, 2);
            Monitor.JSON.Set_Safe_Double (Freq_Obj, "in_tight_pct", F_Tight, 2);
            Ada_JSON.Set_Field (Freq_Obj, "compliant", Freq_OK);
            Ada_JSON.Set_Field (EN_Obj, "frequency", Freq_Obj);

            Ada_JSON.Set_Field (EN_Obj, "buckets_10m_count", Ada_JSON.Int_64 (Integer_64 (B10m.Length)));
            Ada_JSON.Set_Field (EN_Obj, "buckets_10s_count", Ada_JSON.Int_64 (Integer_64 (B10s.Length)));
            Ada_JSON.Set_Field
              (EN_Obj, "compliant",
               (not B10m.Is_Empty) and then L1_OK and then L2_OK and then L3_OK
               and then Unb_OK and then Freq_OK);
            Ada_JSON.Set_Field (Root, "en50160", EN_Obj);
         end;

         --  Assemble grid impedance object
         declare
            Imp_Obj   : constant Ada_JSON.JSON_Value := Ada_JSON.Create_Object;
            Ph_Obj    : constant Ada_JSON.JSON_Value := Ada_JSON.Create_Object;
            Steps_Arr : Ada_JSON.JSON_Array := Ada_JSON.Empty_Array;
         begin
            Set_Opt_Median (Imp_Obj, "r_l_mohm", All_Sym_R);
            Set_Opt_Median (Imp_Obj, "r_ln_mohm", All_Asym_R);
            if (not All_Sym_R.Is_Empty) and then (not All_Asym_R.Is_Empty) then
               Monitor.JSON.Set_Safe_Double
                 (Imp_Obj, "r_n_mohm",
                  IEEE_Float_64'Max (0.0, Percentile (All_Asym_R, 0.5) - Percentile (All_Sym_R, 0.5)),
                  1);
            else
               Ada_JSON.Set_Field (Imp_Obj, "r_n_mohm", Ada_JSON.JSON_Null);
            end if;
            Ada_JSON.Set_Field (Imp_Obj, "steps_3p", Integer (Steps_3P));
            Ada_JSON.Set_Field (Imp_Obj, "steps_1p", Integer (Steps_1P));

            for P in 1 .. 3 loop
               declare
                  PO  : constant Ada_JSON.JSON_Value := Ada_JSON.Create_Object;
                  Key : constant String :=
                    (if P = 1 then "l1" elsif P = 2 then "l2" else "l3");
               begin
                  Set_Opt_Median (PO, "r_l_mohm", Sym_R (P));
                  Set_Opt_Median (PO, "r_ln_mohm", Asym_R (P));
                  Ada_JSON.Set_Field (PO, "steps_3p", Integer (Sym_R (P).Length));
                  Ada_JSON.Set_Field (PO, "steps_1p", Integer (Asym_R (P).Length));
                  Ada_JSON.Set_Field (Ph_Obj, Key, PO);
               end;
            end loop;
            Ada_JSON.Set_Field (Imp_Obj, "phases", Ph_Obj);

            declare
               Total_S : constant Natural := Natural (Steps.Length);
               Stop_At : constant Natural := (if Total_S > 10 then Total_S - 9 else 1);
            begin
               if Total_S > 0 then
                  for Idx in reverse Stop_At .. Total_S loop
                     declare
                        SR : constant Step_Record := Steps (Idx);
                        SO : constant Ada_JSON.JSON_Value := Ada_JSON.Create_Object;
                     begin
                        Ada_JSON.Set_Field (SO, "ts_ms", Ada_JSON.Int_64 (SR.Ts_Ms));
                        Ada_JSON.Set_Field (SO, "kind", String'(if SR.Is_3P then "3P" else "1P"));
                        Ada_JSON.Set_Field (SO, "channel", To_String (SR.Channel));
                        Monitor.JSON.Set_Safe_Double (SO, "delta_i_a", SR.Delta_I, 2);
                        Monitor.JSON.Set_Safe_Double (SO, "delta_v_v", SR.Delta_V, 2);
                        Monitor.JSON.Set_Safe_Double (SO, "r_mohm", SR.R_mOhm, 1);
                        Ada_JSON.Append (Steps_Arr, SO);
                     end;
                  end loop;
               end if;
            end;
            Ada_JSON.Set_Field (Imp_Obj, "recent_steps", Steps_Arr);
            Ada_JSON.Set_Field (Root, "impedance", Imp_Obj);
         end;
      end;

      --  Assemble phase asymmetry object
      declare
         Asym_Obj : constant Ada_JSON.JSON_Value := Ada_JSON.Create_Object;
         Sum_All  : constant IEEE_Float_64 := L_Sum_Abs_W (1) + L_Sum_Abs_W (2) + L_Sum_Abs_W (3);
      begin
         for P in 1 .. 3 loop
            declare
               Sfx   : constant String := (if P = 1 then "l1" elsif P = 2 then "l2" else "l3");
               Share : constant IEEE_Float_64 :=
                 (if Sum_All > 0.0 then 100.0 * L_Sum_Abs_W (P) / Sum_All else 0.0);
            begin
               Monitor.JSON.Set_Safe_Double (Asym_Obj, Sfx & "_avg_w", L_Avg_W (P), 1);
               Monitor.JSON.Set_Safe_Double (Asym_Obj, Sfx & "_max_w", L_Max_W (P), 1);
               Monitor.JSON.Set_Safe_Double (Asym_Obj, Sfx & "_avg_a", L_Avg_A (P), 2);
               Monitor.JSON.Set_Safe_Double (Asym_Obj, Sfx & "_max_a", L_Max_A (P), 2);
               Monitor.JSON.Set_Safe_Double (Asym_Obj, Sfx & "_share_pct", Share, 1);
            end;
         end loop;
         Monitor.JSON.Set_Safe_Double (Asym_Obj, "max_spread_w", Max_Spread_W, 1);
         Monitor.JSON.Set_Safe_Double (Asym_Obj, "max_spread_a", Max_Spread_A, 2);
         Ada_JSON.Set_Field (Root, "phase_asymmetry", Asym_Obj);
      end;

      --  Assemble downsampled 10-min timeline (<= 240 points)
      declare
         TL_Arr  : Ada_JSON.JSON_Array := Ada_JSON.Empty_Array;
         Total_B : constant Natural := Natural (B10m.Length);
         Step_Sz : constant Positive := (if Total_B > 240 then (Total_B + 239) / 240 else 1);
         Idx     : Positive := 1;
      begin
         while Idx <= Total_B loop
            declare
               Stop_Idx : constant Positive := Positive'Min (Total_B, Idx + Step_Sz - 1);
               Cnt      : constant IEEE_Float_64 := IEEE_Float_64 (Stop_Idx - Idx + 1);
               V_Sum    : Phase_Triple := [0.0, 0.0, 0.0];
               P_Sum    : Phase_Triple := [0.0, 0.0, 0.0];
               Unb_Sum  : IEEE_Float_64 := 0.0;
               Last_Ts  : Integer_64 := 0;
               PO       : constant Ada_JSON.JSON_Value := Ada_JSON.Create_Object;
            begin
               for J in Idx .. Stop_Idx loop
                  Last_Ts := B10m (J).Ts_Ms;
                  Unb_Sum := Unb_Sum + B10m (J).Unb;
                  for K in 1 .. 3 loop
                     V_Sum (K) := V_Sum (K) + B10m (J).V (K);
                     P_Sum (K) := P_Sum (K) + B10m (J).P (K);
                  end loop;
               end loop;

               declare
                  P_Avg   : constant Phase_Triple :=
                    [P_Sum (1) / Cnt, P_Sum (2) / Cnt, P_Sum (3) / Cnt];
                  Abs_Tot : constant IEEE_Float_64 :=
                    abs (P_Avg (1)) + abs (P_Avg (2)) + abs (P_Avg (3));
               begin
                  Ada_JSON.Set_Field (PO, "ts_ms", Ada_JSON.Int_64 (Last_Ts));
                  Monitor.JSON.Set_Safe_Double (PO, "l1_v", V_Sum (1) / Cnt, 2);
                  Monitor.JSON.Set_Safe_Double (PO, "l2_v", V_Sum (2) / Cnt, 2);
                  Monitor.JSON.Set_Safe_Double (PO, "l3_v", V_Sum (3) / Cnt, 2);
                  Monitor.JSON.Set_Safe_Double (PO, "unbalance_pct", Unb_Sum / Cnt, 2);
                  Monitor.JSON.Set_Safe_Double (PO, "l1_w", P_Avg (1), 1);
                  Monitor.JSON.Set_Safe_Double (PO, "l2_w", P_Avg (2), 1);
                  Monitor.JSON.Set_Safe_Double (PO, "l3_w", P_Avg (3), 1);
                  if Abs_Tot > 0.0 then
                     Monitor.JSON.Set_Safe_Double (PO, "l1_share_pct", 100.0 * abs (P_Avg (1)) / Abs_Tot, 1);
                     Monitor.JSON.Set_Safe_Double (PO, "l2_share_pct", 100.0 * abs (P_Avg (2)) / Abs_Tot, 1);
                     Monitor.JSON.Set_Safe_Double (PO, "l3_share_pct", 100.0 * abs (P_Avg (3)) / Abs_Tot, 1);
                  else
                     Monitor.JSON.Set_Safe_Double (PO, "l1_share_pct", 0.0, 1);
                     Monitor.JSON.Set_Safe_Double (PO, "l2_share_pct", 0.0, 1);
                     Monitor.JSON.Set_Safe_Double (PO, "l3_share_pct", 0.0, 1);
                  end if;
               end;

               Ada_JSON.Append (TL_Arr, PO);
               exit when Stop_Idx = Total_B;
               Idx := Stop_Idx + 1;
            end;
         end loop;
         Ada_JSON.Set_Field (Root, "timeline", TL_Arr);
      end;

      return Ada_JSON.Write (Root, Compact => True);
   exception
      when others =>
         Finalize (Stmt);
         Close (DB);
         raise;
   end Query_Grid_Quality_JSON;

   ---------------------------------
   -- Query_Energy_Summary_JSON --
   ---------------------------------

   function Query_Energy_Summary_JSON
     (DB_Path     : String;
      Days        : Positive := 30;
      Granularity : String   := "day") return Unbounded_String
   is
      Gran : constant String :=
        (if Granularity = "hour" or else Granularity = "month" or else Granularity = "year"
         then Granularity
         else "day");

      Query_SQL : constant String :=
        (if Gran = "hour" then
           "SELECT k,yw,iw,ew,ppv,pld,vmin,vmax,fmin,fmax FROM (" &
           "  SELECT hour_key AS k, yield_wh AS yw, import_wh AS iw, export_wh AS ew," &
           "         peak_pv_w AS ppv, peak_load_w AS pld," &
           "         voltage_min_v AS vmin, voltage_max_v AS vmax," &
           "         freq_min_hz AS fmin, freq_max_hz AS fmax " &
           "  FROM hourly_summary ORDER BY hour_key DESC LIMIT ?" &
           ") ORDER BY k ASC;"
         elsif Gran = "month" then
           "SELECT k,yw,iw,ew,ppv,pld,vmin,vmax,fmin,fmax FROM (" &
           "  SELECT substr(day_key, 1, 7) AS k, SUM(yield_wh) AS yw, SUM(import_wh) AS iw," &
           "         SUM(export_wh) AS ew, MAX(peak_pv_w) AS ppv, MAX(peak_load_w) AS pld," &
           "         MIN(voltage_min_v) AS vmin, MAX(voltage_max_v) AS vmax," &
           "         MIN(freq_min_hz) AS fmin, MAX(freq_max_hz) AS fmax " &
           "  FROM daily_summary GROUP BY k ORDER BY k DESC LIMIT ?" &
           ") ORDER BY k ASC;"
         elsif Gran = "year" then
           "SELECT k,yw,iw,ew,ppv,pld,vmin,vmax,fmin,fmax FROM (" &
           "  SELECT substr(day_key, 1, 4) AS k, SUM(yield_wh) AS yw, SUM(import_wh) AS iw," &
           "         SUM(export_wh) AS ew, MAX(peak_pv_w) AS ppv, MAX(peak_load_w) AS pld," &
           "         MIN(voltage_min_v) AS vmin, MAX(voltage_max_v) AS vmax," &
           "         MIN(freq_min_hz) AS fmin, MAX(freq_max_hz) AS fmax " &
           "  FROM daily_summary GROUP BY k ORDER BY k DESC LIMIT ?" &
           ") ORDER BY k ASC;"
         else
           "SELECT k,yw,iw,ew,ppv,pld,vmin,vmax,fmin,fmax FROM (" &
           "  SELECT day_key AS k, yield_wh AS yw, import_wh AS iw, export_wh AS ew," &
           "         peak_pv_w AS ppv, peak_load_w AS pld," &
           "         voltage_min_v AS vmin, voltage_max_v AS vmax," &
           "         freq_min_hz AS fmin, freq_max_hz AS fmax " &
           "  FROM daily_summary ORDER BY day_key DESC LIMIT ?" &
           ") ORDER BY k ASC;");

      DB           : DB_Descriptor := null;
      Stmt         : Sql_Statement := null;
      Today_Str    : Unbounded_String;
      Total_Yield  : IEEE_Float_64 := 0.0;
      Total_Import : IEEE_Float_64 := 0.0;
      Total_Export : IEEE_Float_64 := 0.0;
      Have_TY      : Boolean := False;
      Have_TI      : Boolean := False;
      Have_TE      : Boolean := False;

      P_Yield  : IEEE_Float_64 := 0.0;
      P_Import : IEEE_Float_64 := 0.0;
      P_Export : IEEE_Float_64 := 0.0;
      P_PeakPV : IEEE_Float_64 := 0.0;
      P_PeakLd : IEEE_Float_64 := 0.0;
      P_VMin   : IEEE_Float_64 := 0.0;
      P_VMax   : IEEE_Float_64 := 0.0;
      P_FMin   : IEEE_Float_64 := 0.0;
      P_FMax   : IEEE_Float_64 := 0.0;
      Has_PPV  : Boolean := False;
      Has_PLD  : Boolean := False;
      Has_VMn  : Boolean := False;
      Has_VMx  : Boolean := False;
      Has_FMn  : Boolean := False;
      Has_FMx  : Boolean := False;

      Root   : constant Ada_JSON.JSON_Value := Ada_JSON.Create_Object;
      Totals : constant Ada_JSON.JSON_Value := Ada_JSON.Create_Object;
      PTot   : constant Ada_JSON.JSON_Value := Ada_JSON.Create_Object;
      Days_A : Ada_JSON.JSON_Array := Ada_JSON.Empty_Array;

      function Clamp_Pct (V : IEEE_Float_64) return IEEE_Float_64 is
        (IEEE_Float_64'Max (0.0, IEEE_Float_64'Min (100.0, V)));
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

      --  Lifetime totals from permanent daily_summary (survive ring-buffer rotation)
      Prepare
        (DB,
         "SELECT MAX(inv_energy_max_wh), MAX(imp_energy_max_wh), MAX(exp_energy_max_wh) " &
         "FROM daily_summary;",
         Stmt);
      if Step (Stmt) = SQLITE_ROW then
         if not Is_Null (Stmt, 0) then
            Total_Yield := Col_Double (Stmt, 0) / 1000.0;
            Have_TY := True;
         end if;
         if not Is_Null (Stmt, 1) then
            Total_Import := Col_Double (Stmt, 1) / 1000.0;
            Have_TI := True;
         end if;
         if not Is_Null (Stmt, 2) then
            Total_Export := Col_Double (Stmt, 2) / 1000.0;
            Have_TE := True;
         end if;
      end if;
      Finalize (Stmt);

      if not Have_TY then
         Prepare (DB, "SELECT MAX(ac_energy_wh) FROM inverter_samples;", Stmt);
         if Step (Stmt) = SQLITE_ROW then
            Total_Yield := Col_Double (Stmt, 0) / 1000.0;
         end if;
         Finalize (Stmt);
      end if;
      if not (Have_TI and then Have_TE) then
         Prepare (DB, "SELECT MAX(total_imp_wh), MAX(total_exp_wh) FROM ksem_samples;", Stmt);
         if Step (Stmt) = SQLITE_ROW then
            if not Have_TI then
               Total_Import := Col_Double (Stmt, 0) / 1000.0;
            end if;
            if not Have_TE then
               Total_Export := Col_Double (Stmt, 1) / 1000.0;
            end if;
         end if;
         Finalize (Stmt);
      end if;

      Prepare (DB, Query_SQL, Stmt);
      Bind (Stmt, 1, Integer (Days));
      while Step (Stmt) = SQLITE_ROW loop
         declare
            D_Str  : constant String := Column (Stmt, 0);
            Y_KWh  : constant IEEE_Float_64 := IEEE_Float_64'Max (0.0, Col_Double (Stmt, 1)) / 1000.0;
            I_KWh  : constant IEEE_Float_64 := IEEE_Float_64'Max (0.0, Col_Double (Stmt, 2)) / 1000.0;
            E_KWh  : constant IEEE_Float_64 := IEEE_Float_64'Max (0.0, Col_Double (Stmt, 3)) / 1000.0;
            Self_U : constant IEEE_Float_64 := IEEE_Float_64'Max (0.0, Y_KWh - E_KWh);
            Cons   : constant IEEE_Float_64 := IEEE_Float_64'Max (0.0, Self_U + I_KWh);
            D_Obj  : constant Ada_JSON.JSON_Value := Ada_JSON.Create_Object;
         begin
            P_Yield  := P_Yield + Y_KWh;
            P_Import := P_Import + I_KWh;
            P_Export := P_Export + E_KWh;

            Ada_JSON.Set_Field (D_Obj, "date", D_Str);
            Monitor.JSON.Set_Safe_Double (D_Obj, "yield_kwh", Y_KWh, 3);
            Monitor.JSON.Set_Safe_Double (D_Obj, "import_kwh", I_KWh, 3);
            Monitor.JSON.Set_Safe_Double (D_Obj, "export_kwh", E_KWh, 3);
            Monitor.JSON.Set_Safe_Double (D_Obj, "consumption_kwh", Cons, 3);
            if Cons > 0.0001 then
               Monitor.JSON.Set_Safe_Double (D_Obj, "autarky_pct", Clamp_Pct (100.0 * Self_U / Cons), 1);
            else
               Ada_JSON.Set_Field (D_Obj, "autarky_pct", Ada_JSON.JSON_Null);
            end if;
            if Y_KWh > 0.0001 then
               Monitor.JSON.Set_Safe_Double
                 (D_Obj, "self_consumption_pct", Clamp_Pct (100.0 * Self_U / Y_KWh), 1);
            else
               Ada_JSON.Set_Field (D_Obj, "self_consumption_pct", Ada_JSON.JSON_Null);
            end if;

            Set_Opt_Col (D_Obj, "peak_pv_w", Stmt, 4, 1);
            Set_Opt_Col (D_Obj, "peak_load_w", Stmt, 5, 1);
            Set_Opt_Col (D_Obj, "voltage_min_v", Stmt, 6, 1);
            Set_Opt_Col (D_Obj, "voltage_max_v", Stmt, 7, 1);
            Set_Opt_Col (D_Obj, "freq_min_hz", Stmt, 8, 3);
            Set_Opt_Col (D_Obj, "freq_max_hz", Stmt, 9, 3);

            if not Is_Null (Stmt, 4) then
               declare
                  V : constant IEEE_Float_64 := Col_Double (Stmt, 4);
               begin
                  if not Has_PPV or else V > P_PeakPV then
                     P_PeakPV := V;
                     Has_PPV  := True;
                  end if;
               end;
            end if;
            if not Is_Null (Stmt, 5) then
               declare
                  V : constant IEEE_Float_64 := Col_Double (Stmt, 5);
               begin
                  if not Has_PLD or else V > P_PeakLd then
                     P_PeakLd := V;
                     Has_PLD  := True;
                  end if;
               end;
            end if;
            if not Is_Null (Stmt, 6) then
               declare
                  V : constant IEEE_Float_64 := Col_Double (Stmt, 6);
               begin
                  if not Has_VMn or else V < P_VMin then
                     P_VMin  := V;
                     Has_VMn := True;
                  end if;
               end;
            end if;
            if not Is_Null (Stmt, 7) then
               declare
                  V : constant IEEE_Float_64 := Col_Double (Stmt, 7);
               begin
                  if not Has_VMx or else V > P_VMax then
                     P_VMax  := V;
                     Has_VMx := True;
                  end if;
               end;
            end if;
            if not Is_Null (Stmt, 8) then
               declare
                  V : constant IEEE_Float_64 := Col_Double (Stmt, 8);
               begin
                  if not Has_FMn or else V < P_FMin then
                     P_FMin  := V;
                     Has_FMn := True;
                  end if;
               end;
            end if;
            if not Is_Null (Stmt, 9) then
               declare
                  V : constant IEEE_Float_64 := Col_Double (Stmt, 9);
               begin
                  if not Has_FMx or else V > P_FMax then
                     P_FMax  := V;
                     Has_FMx := True;
                  end if;
               end;
            end if;

            Ada_JSON.Append (Days_A, D_Obj);
         end;
      end loop;
      Finalize (Stmt);
      Close (DB);

      Ada_JSON.Set_Field (Root, "granularity", Gran);
      Ada_JSON.Set_Field (Root, "today", Today_Str);

      Monitor.JSON.Set_Safe_Double (Totals, "yield_kwh", Total_Yield, 2);
      Monitor.JSON.Set_Safe_Double (Totals, "import_kwh", Total_Import, 2);
      Monitor.JSON.Set_Safe_Double (Totals, "export_kwh", Total_Export, 2);
      Ada_JSON.Set_Field (Root, "totals", Totals);

      declare
         P_Self : constant IEEE_Float_64 := IEEE_Float_64'Max (0.0, P_Yield - P_Export);
         P_Cons : constant IEEE_Float_64 := IEEE_Float_64'Max (0.0, P_Self + P_Import);
      begin
         Monitor.JSON.Set_Safe_Double (PTot, "yield_kwh", P_Yield, 3);
         Monitor.JSON.Set_Safe_Double (PTot, "import_kwh", P_Import, 3);
         Monitor.JSON.Set_Safe_Double (PTot, "export_kwh", P_Export, 3);
         Monitor.JSON.Set_Safe_Double (PTot, "consumption_kwh", P_Cons, 3);
         if P_Cons > 0.0001 then
            Monitor.JSON.Set_Safe_Double (PTot, "autarky_pct", Clamp_Pct (100.0 * P_Self / P_Cons), 1);
         else
            Ada_JSON.Set_Field (PTot, "autarky_pct", Ada_JSON.JSON_Null);
         end if;
         if P_Yield > 0.0001 then
            Monitor.JSON.Set_Safe_Double
              (PTot, "self_consumption_pct", Clamp_Pct (100.0 * P_Self / P_Yield), 1);
         else
            Ada_JSON.Set_Field (PTot, "self_consumption_pct", Ada_JSON.JSON_Null);
         end if;
         if Has_PPV then
            Monitor.JSON.Set_Safe_Double (PTot, "peak_pv_w", P_PeakPV, 1);
         else
            Ada_JSON.Set_Field (PTot, "peak_pv_w", Ada_JSON.JSON_Null);
         end if;
         if Has_PLD then
            Monitor.JSON.Set_Safe_Double (PTot, "peak_load_w", P_PeakLd, 1);
         else
            Ada_JSON.Set_Field (PTot, "peak_load_w", Ada_JSON.JSON_Null);
         end if;
         if Has_VMn then
            Monitor.JSON.Set_Safe_Double (PTot, "voltage_min_v", P_VMin, 1);
         else
            Ada_JSON.Set_Field (PTot, "voltage_min_v", Ada_JSON.JSON_Null);
         end if;
         if Has_VMx then
            Monitor.JSON.Set_Safe_Double (PTot, "voltage_max_v", P_VMax, 1);
         else
            Ada_JSON.Set_Field (PTot, "voltage_max_v", Ada_JSON.JSON_Null);
         end if;
         if Has_FMn then
            Monitor.JSON.Set_Safe_Double (PTot, "freq_min_hz", P_FMin, 3);
         else
            Ada_JSON.Set_Field (PTot, "freq_min_hz", Ada_JSON.JSON_Null);
         end if;
         if Has_FMx then
            Monitor.JSON.Set_Safe_Double (PTot, "freq_max_hz", P_FMax, 3);
         else
            Ada_JSON.Set_Field (PTot, "freq_max_hz", Ada_JSON.JSON_Null);
         end if;
      end;
      Ada_JSON.Set_Field (Root, "period_totals", PTot);
      Ada_JSON.Set_Field (Root, "days", Days_A);

      return Ada_JSON.Write (Root, Compact => True);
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
         when Table_Hourly =>
            Prepare
              (DB,
               "SELECT hour_key,hour_ts_ms,yield_wh,import_wh,export_wh," &
               "peak_pv_w,peak_load_w,peak_import_w,peak_export_w," &
               "voltage_min_v,voltage_max_v,freq_min_hz,freq_max_hz,inv_samples,ksem_samples " &
               "FROM hourly_summary WHERE hour_ts_ms BETWEEN ? AND ? ORDER BY hour_key ASC LIMIT ?;",
               Stmt);
         when Table_Daily =>
            Prepare
              (DB,
               "SELECT day_key,day_ts_ms,yield_wh,import_wh,export_wh," &
               "peak_pv_w,peak_load_w,peak_import_w,peak_export_w," &
               "voltage_min_v,voltage_max_v,freq_min_hz,freq_max_hz,inv_samples,ksem_samples " &
               "FROM daily_summary WHERE day_ts_ms BETWEEN ? AND ? ORDER BY day_key ASC LIMIT ?;",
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

      Prepare (DB, "SELECT COUNT(*) FROM hourly_summary;", Stmt);
      if Step (Stmt) = SQLITE_ROW then
         Stats.Hourly_Rows := Unsigned_64 (Integer_64'Max (0, Col_I64 (Stmt, 0)));
      end if;
      Finalize (Stmt);

      Prepare (DB, "SELECT COUNT(*) FROM daily_summary;", Stmt);
      if Step (Stmt) = SQLITE_ROW then
         Stats.Daily_Rows := Unsigned_64 (Integer_64'Max (0, Col_I64 (Stmt, 0)));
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

   function Matches_Backup_Name
     (Name   : String;
      Prefix : String;
      Suffix : String) return Boolean
   is
   begin
      return Name'Length > Prefix'Length + Suffix'Length
        and then Name (Name'First .. Name'First + Prefix'Length - 1) = Prefix
        and then Name (Name'Last - Suffix'Length + 1 .. Name'Last) = Suffix;
   end Matches_Backup_Name;

   function Trim_Trailing_Slash (Dir : String) return String is
      Last : Natural := Dir'Last;
   begin
      while Last > Dir'First and then Dir (Last) = '/' loop
         Last := Last - 1;
      end loop;
      return Dir (Dir'First .. Last);
   end Trim_Trailing_Slash;

   function Two_Digits (Val : Natural) return String is
      D1 : constant Character := Character'Val (Character'Pos ('0') + (Val / 10) mod 10);
      D2 : constant Character := Character'Val (Character'Pos ('0') + Val mod 10);
   begin
      return [1 => D1, 2 => D2];
   end Two_Digits;

   function Four_Digits (Val : Natural) return String is
      Img : constant String := Ada.Strings.Fixed.Trim (Val'Image, Ada.Strings.Both);
   begin
      if Img'Length >= 4 then
         return Img;
      end if;
      return (1 .. 4 - Img'Length => '0') & Img;
   end Four_Digits;

   ---------------------
   -- Backup_Database --
   ---------------------

   procedure Backup_Database (DB_Path : String; Dest_Path : String) is
      use type Ada.Directories.File_Kind;
      Tmp_Path : constant String := Dest_Path & ".tmp";
      Dir_Path : constant String := Ada.Directories.Containing_Directory (Dest_Path);
      DB       : DB_Descriptor := null;
      Stmt     : Sql_Statement := null;
      RC       : Integer;
   begin
      if Dir_Path'Length > 0 and then not Ada.Directories.Exists (Dir_Path) then
         Ada.Directories.Create_Path (Dir_Path);
      end if;

      if Ada.Directories.Exists (Tmp_Path)
        and then Ada.Directories.Kind (Tmp_Path) = Ada.Directories.Ordinary_File
      then
         Ada.Directories.Delete_File (Tmp_Path);
      end if;

      Open_Read_Only (DB, DB_Path);
      Prepare (DB, "VACUUM INTO ?;", Stmt);
      Bind (Stmt, 1, Tmp_Path);
      RC := Step (Stmt);
      if RC /= SQLITE_DONE then
         raise Program_Error with "VACUUM INTO returned SQLite code" & RC'Image;
      end if;
      Finalize (Stmt);
      Stmt := null;
      Close (DB);
      DB := null;

      if Ada.Directories.Exists (Dest_Path)
        and then Ada.Directories.Kind (Dest_Path) = Ada.Directories.Ordinary_File
      then
         Ada.Directories.Delete_File (Dest_Path);
      end if;
      Ada.Directories.Rename (Old_Name => Tmp_Path, New_Name => Dest_Path);
   exception
      when others =>
         if Stmt /= null then
            Finalize (Stmt);
         end if;
         if DB /= null then
            Close (DB);
         end if;
         if Ada.Directories.Exists (Tmp_Path) then
            begin
               Ada.Directories.Delete_File (Tmp_Path);
            exception
               when E : others =>
                  Ada.Text_IO.Put_Line
                    (Ada.Text_IO.Standard_Error,
                     "[backup] failed to remove temp file " & Tmp_Path & ": "
                     & Ada.Exceptions.Exception_Message (E));
            end;
         end if;
         raise;
   end Backup_Database;

   ----------------------
   -- Make_Backup_Path --
   ----------------------

   function Make_Backup_Path
     (Backup_Dir : String;
      Ts_Ms      : Monitor.Time.Timestamp_Ms) return String
   is
      use type Ada.Calendar.Time;
      Unix_Epoch : constant Ada.Calendar.Time :=
        Ada.Calendar.Formatting.Time_Of
          (Year      => 1970,
           Month     => 1,
           Day       => 1,
           Time_Zone => 0);
      Days   : constant Ada.Calendar.Arithmetic.Day_Count :=
        Ada.Calendar.Arithmetic.Day_Count (Ts_Ms / 86_400_000);
      Rem_Ms : constant Integer_64 := Ts_Ms mod 86_400_000;
      T      : constant Ada.Calendar.Time :=
        Ada.Calendar.Arithmetic."+" (Unix_Epoch, Days) + Duration (Rem_Ms / 1_000);
      Year   : Ada.Calendar.Year_Number;
      Month  : Ada.Calendar.Month_Number;
      Day    : Ada.Calendar.Day_Number;
      Hour   : Ada.Calendar.Formatting.Hour_Number;
      Minute : Ada.Calendar.Formatting.Minute_Number;
      Second : Ada.Calendar.Formatting.Second_Number;
      Sub    : Ada.Calendar.Formatting.Second_Duration;
      Dir    : constant String := Trim_Trailing_Slash (Backup_Dir);
      Stamp  : String (1 .. 15);
   begin
      Ada.Calendar.Formatting.Split
        (Date       => T,
         Year       => Year,
         Month      => Month,
         Day        => Day,
         Hour       => Hour,
         Minute     => Minute,
         Second     => Second,
         Sub_Second => Sub,  --  adalang-analyzer: ignore Dead_Store -- rationale: out parameter required by Ada.Calendar.Formatting.Split; backup timestamps use 1-second resolution
         Time_Zone  => 0);
      pragma Unreferenced (Sub);
      Stamp :=
        Four_Digits (Natural (Year))
        & Two_Digits (Natural (Month))
        & Two_Digits (Natural (Day))
        & "_"
        & Two_Digits (Natural (Hour))
        & Two_Digits (Natural (Minute))
        & Two_Digits (Natural (Second));
      return
        (if Dir = "/" then "/kostal_monitor_backup_" & Stamp & ".db"
         else Dir & "/kostal_monitor_backup_" & Stamp & ".db");
   end Make_Backup_Path;

   --------------------
   -- Rotate_Backups --
   --------------------

   procedure Rotate_Backups
     (Backup_Dir : String;
      Keep_Count : Natural;
      Prefix     : String := "kostal_monitor_backup_";
      Suffix     : String := ".db")
   is
      package String_Vectors is new Ada.Containers.Indefinite_Vectors
        (Index_Type   => Positive,
         Element_Type => String);
      package String_Sorting is new String_Vectors.Generic_Sorting;

      Search : Ada.Directories.Search_Type;
      Item   : Ada.Directories.Directory_Entry_Type;
      Files  : String_Vectors.Vector;
      Dir    : constant String := Trim_Trailing_Slash (Backup_Dir);
   begin
      if Keep_Count = 0 or else not Ada.Directories.Exists (Backup_Dir) then
         return;
      end if;

      Ada.Directories.Start_Search
        (Search    => Search,
         Directory => Backup_Dir,
         Pattern   => Prefix & "*" & Suffix,
         Filter    => [Ada.Directories.Ordinary_File => True, others => False]);
      while Ada.Directories.More_Entries (Search) loop
         Ada.Directories.Get_Next_Entry (Search, Item);
         declare
            Name : constant String := Ada.Directories.Simple_Name (Item);
         begin
            if Matches_Backup_Name (Name, Prefix, Suffix) then
               Files.Append (Name);
            end if;
         end;
      end loop;
      Ada.Directories.End_Search (Search);

      String_Sorting.Sort (Files);

      declare
         Total : constant Natural := Natural (Files.Length);
      begin
         if Total > Keep_Count then
            for I in 1 .. Total - Keep_Count loop
               declare
                  Full : constant String :=
                    (if Dir = "/" then "/" & Files.Element (I)
                     else Dir & "/" & Files.Element (I));
               begin
                  Ada.Directories.Delete_File (Full);
               exception
                  when E : others =>
                     Ada.Text_IO.Put_Line
                       (Ada.Text_IO.Standard_Error,
                        "[backup] failed to delete old backup " & Full & ": "
                        & Ada.Exceptions.Exception_Message (E));
               end;
            end loop;
         end if;
      end;
   end Rotate_Backups;

   -----------------------
   -- Has_Recent_Backup --
   -----------------------

   function Has_Recent_Backup
     (Backup_Dir      : String;
      Max_Age_Seconds : Positive;
      Prefix          : String := "kostal_monitor_backup_";
      Suffix          : String := ".db") return Boolean
   is
      use type Ada.Calendar.Time;
      Search : Ada.Directories.Search_Type;
      Item   : Ada.Directories.Directory_Entry_Type;
      Now_T  : constant Ada.Calendar.Time := Ada.Calendar.Clock;
      Max_D  : constant Duration := Duration (Max_Age_Seconds);
      Found  : Boolean := False;
   begin
      if not Ada.Directories.Exists (Backup_Dir) then
         return False;
      end if;

      Ada.Directories.Start_Search
        (Search    => Search,
         Directory => Backup_Dir,
         Pattern   => Prefix & "*" & Suffix,
         Filter    => [Ada.Directories.Ordinary_File => True, others => False]);
      while Ada.Directories.More_Entries (Search) loop
         Ada.Directories.Get_Next_Entry (Search, Item);
         declare
            Name : constant String := Ada.Directories.Simple_Name (Item);
         begin
            if Matches_Backup_Name (Name, Prefix, Suffix) then
               if Now_T - Ada.Directories.Modification_Time (Item) < Max_D then
                  Found := True;
                  exit;
               end if;
            end if;
         end;
      end loop;
      Ada.Directories.End_Search (Search);
      return Found;
   exception
      when others =>
         return False;
   end Has_Recent_Backup;

end Monitor.Database;
