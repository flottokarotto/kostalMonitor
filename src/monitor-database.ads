--  Monitor.Database - High-throughput WAL SQLite storage via ada-sqlite-thin
--  Copyright (c) 2026 Florian Fischer
--  SPDX-License-Identifier: MIT

with Ada.Strings.Unbounded; use Ada.Strings.Unbounded;
with Ada_Sqlite_Thin;
with Interfaces;
with Monitor.Time;
with Monitor.Types; use Monitor.Types;

package Monitor.Database is

   type Export_Table is
     (Table_Inverter, Table_KSEM, Table_MPPT, Table_Events, Table_Hourly, Table_Daily);

   type Writer_Handle is limited private;

   --  Create/migrate schema and enable WAL mode
   procedure Initialize_Schema (DB_Path : String);

   --  Dedicated writer connection with pre-prepared statements
   procedure Open_Writer (H : out Writer_Handle; DB_Path : String);
   procedure Close_Writer (H : in out Writer_Handle);

   procedure Upsert_Device (H : Writer_Handle; Meta : Device_Metadata);

   procedure Flush_Batch
     (H          : in out Writer_Handle;
      Inv_Batch  : Inverter_Sample_Array;
      KSEM_Batch : KSEM_Sample_Array);

   procedure Upsert_Events
     (H     : in out Writer_Handle;
      Batch : Event_Record_Array);

   procedure Enforce_Max_Events
     (H          : in out Writer_Handle;
      Max_Events : Natural);

   procedure Prune_Old_Data
     (H         : in out Writer_Handle;
      Cutoff_Ms : Monitor.Time.Timestamp_Ms);

   --  FIFO ring-buffer overflow eviction: keeps at most Max_Samples rows per table
   --  ordered by surrogate id (plus matching mppt_samples by sample_id). 0 = unlimited.
   procedure Enforce_Max_Samples
     (H           : in out Writer_Handle;
      Max_Samples : Natural);

   --  Lock-free read-only queries for the Ada AWS web server
   function Query_History_JSON
     (DB_Path     : String;
      From_Ms     : Monitor.Time.Timestamp_Ms;
      To_Ms       : Monitor.Time.Timestamp_Ms;
      Max_Buckets : Positive := 400) return Unbounded_String;

   function Query_MPPT_History_JSON
     (DB_Path     : String;
      From_Ms     : Monitor.Time.Timestamp_Ms;
      To_Ms       : Monitor.Time.Timestamp_Ms;
      Max_Buckets : Positive := 300) return Unbounded_String;

   function Query_KSEM_Phases_JSON
     (DB_Path     : String;
      From_Ms     : Monitor.Time.Timestamp_Ms;
      To_Ms       : Monitor.Time.Timestamp_Ms;
      Max_Buckets : Positive := 300) return Unbounded_String;

   --  EN 50160 power-quality statistics (10-min RMS voltages/unbalance, 10-s frequency),
   --  automatic load-step grid impedance estimation (R_L, R_L+N, R_N), and per-phase
   --  load asymmetry computed directly from ksem_samples.
   function Query_Grid_Quality_JSON
     (DB_Path : String;
      From_Ms : Monitor.Time.Timestamp_Ms;
      To_Ms   : Monitor.Time.Timestamp_Ms) return Unbounded_String;

   function Query_Energy_Summary_JSON
     (DB_Path     : String;
      Days        : Positive := 30;
      Granularity : String   := "day") return Unbounded_String;

   function Query_Events_JSON
     (DB_Path         : String;
      From_Ms         : Monitor.Time.Timestamp_Ms;
      To_Ms           : Monitor.Time.Timestamp_Ms;
      Limit           : Positive := 200;
      Severity_Filter : String := "";
      Source_Filter   : String := "") return Unbounded_String;

   function Query_Event_Trace_JSON
     (DB_Path  : String;
      Event_Id : Interfaces.Integer_64) return Unbounded_String;

   Default_CSV_Max_Rows : constant Positive := 100_000;
   Max_CSV_Rows         : constant Positive := 250_000;

   function Export_CSV
     (DB_Path  : String;
      Table    : Export_Table;
      From_Ms  : Monitor.Time.Timestamp_Ms;
      To_Ms    : Monitor.Time.Timestamp_Ms;
      Max_Rows : Positive := Default_CSV_Max_Rows) return Unbounded_String;

   procedure Export_CSV_To_File
     (DB_Path   : String;
      Table     : Export_Table;
      From_Ms   : Monitor.Time.Timestamp_Ms;
      To_Ms     : Monitor.Time.Timestamp_Ms;
      File_Path : String;
      Row_Count : out Natural;
      Truncated : out Boolean;
      Max_Rows  : Positive := Default_CSV_Max_Rows);

   function Get_DB_Stats (DB_Path : String) return DB_Stats;

   --  Consistent online SQLite backup via VACUUM INTO on a separate WAL-safe connection
   procedure Backup_Database (DB_Path : String; Dest_Path : String);

   function Make_Backup_Path
     (Backup_Dir : String;
      Ts_Ms      : Monitor.Time.Timestamp_Ms) return String;

   procedure Rotate_Backups
     (Backup_Dir : String;
      Keep_Count : Natural;
      Prefix     : String := "kostal_monitor_backup_";
      Suffix     : String := ".db");

   function Has_Recent_Backup
     (Backup_Dir      : String;
      Max_Age_Seconds : Positive;
      Prefix          : String := "kostal_monitor_backup_";
      Suffix          : String := ".db") return Boolean;

private

   type Writer_Handle is limited record
      DB         : Ada_Sqlite_Thin.DB_Descriptor := null;
      Stmt_Inv   : Ada_Sqlite_Thin.Sql_Statement := null;
      Stmt_MPPT  : Ada_Sqlite_Thin.Sql_Statement := null;
      Stmt_KSEM  : Ada_Sqlite_Thin.Sql_Statement := null;
      Stmt_Dev   : Ada_Sqlite_Thin.Sql_Statement := null;
      Stmt_Event      : Ada_Sqlite_Thin.Sql_Statement := null;
      Stmt_Hour_Inv   : Ada_Sqlite_Thin.Sql_Statement := null;
      Stmt_Hour_KSEM  : Ada_Sqlite_Thin.Sql_Statement := null;
      Stmt_Day_Inv    : Ada_Sqlite_Thin.Sql_Statement := null;
      Stmt_Day_KSEM   : Ada_Sqlite_Thin.Sql_Statement := null;
      Last_Inv_AC_W   : Float := 0.0;
      Last_Inv_Ts_Ms  : Monitor.Time.Timestamp_Ms := 0;
      Last_KSEM_W     : Float := 0.0;
      Last_KSEM_Ts_Ms : Monitor.Time.Timestamp_Ms := 0;
      Inv_Rows        : Interfaces.Unsigned_64 := 0;
      KSEM_Rows  : Interfaces.Unsigned_64 := 0;
      Event_Rows : Interfaces.Unsigned_64 := 0;
   end record;

end Monitor.Database;
