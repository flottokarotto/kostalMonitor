--  Monitor.Config - Implementation
--  Copyright (c) 2026 Florian Fischer
--  SPDX-License-Identifier: MIT

with Ada.Command_Line;
with Ada.Directories;
with Ada.Environment_Variables;
with Ada.Strings;
with Ada.Strings.Fixed;
with Ada.Text_IO;
with Ada_Modbus.Energy.Kostal;
with Ada_Modbus.Energy.KSEM;

package body Monitor.Config is

   Min_Interval_Ms : constant Positive := 100;

   function Trim (S : String) return String is
     (Ada.Strings.Fixed.Trim (S, Ada.Strings.Both));

   function Clamp_Interval (Ms : Integer) return Positive is
   begin
      if Ms < Integer (Min_Interval_Ms) then
         return Min_Interval_Ms;
      end if;
      return Positive (Ms);
   end Clamp_Interval;

   function Parse_Bool (Val : String) return Boolean is
   begin
      return Val = "true" or else Val = "True" or else Val = "TRUE"
        or else Val = "1" or else Val = "yes" or else Val = "on";
   end Parse_Bool;

   function Parse_Natural (Val : String; Name : String) return Natural is
   begin
      return Natural'Value (Val);
   exception
      when Constraint_Error =>
         raise Config_Error with "Invalid numeric value for " & Name & ": " & Val;
   end Parse_Natural;

   function Parse_Positive (Val : String; Name : String) return Positive is
      N : constant Natural := Parse_Natural (Val, Name);
   begin
      if N = 0 then
         raise Config_Error with Name & " must be >= 1";
      end if;
      return Positive (N);
   end Parse_Positive;

   function Parse_Float (Val : String; Name : String) return Float is
      F : Float;
   begin
      F := Float'Value (Val);
      if not F'Valid then
         raise Config_Error with "Invalid floating-point value for " & Name & ": " & Val;
      end if;
      return F;
   exception
      when Constraint_Error =>
         raise Config_Error with "Invalid floating-point value for " & Name & ": " & Val;
   end Parse_Float;

   procedure Apply_Key_Value
     (Cfg : in out App_Config;
      Key : String;
      Val : String)
   is
      K : constant String := Trim (Key);
      V : constant String := Trim (Val);
   begin
      if K = "inverter_host" or else K = "inverter-host" then
         Cfg.Inverter_Host := To_Unbounded_String (V);
      elsif K = "inverter_port" or else K = "inverter-port" then
         Cfg.Inverter_Port := Parse_Positive (V, K);
      elsif K = "inverter_unit" or else K = "inverter-unit" then
         Cfg.Inverter_Unit := Parse_Natural (V, K);
      elsif K = "inverter_interval_ms" or else K = "inverter-interval-ms" then
         Cfg.Inverter_Interval_Ms := Clamp_Interval (Parse_Positive (V, K));
      elsif K = "inverter_db_interval_ms" or else K = "inverter-db-interval-ms" then
         Cfg.Inverter_DB_Interval_Ms := Clamp_Interval (Parse_Positive (V, K));
      elsif K = "inverter_filter_tau_ms" or else K = "inverter-filter-tau-ms" then
         Cfg.Inverter_Filter_Tau_Ms := Parse_Natural (V, K);
      elsif K = "ksem_host" or else K = "ksem-host" then
         Cfg.KSEM_Host := To_Unbounded_String (V);
      elsif K = "ksem_port" or else K = "ksem-port" then
         Cfg.KSEM_Port := Parse_Positive (V, K);
      elsif K = "ksem_unit" or else K = "ksem-unit" then
         Cfg.KSEM_Unit := Parse_Natural (V, K);
      elsif K = "ksem_interval_ms" or else K = "ksem-interval-ms" then
         Cfg.KSEM_Interval_Ms := Clamp_Interval (Parse_Positive (V, K));
      elsif K = "ksem_db_interval_ms" or else K = "ksem-db-interval-ms" then
         Cfg.KSEM_DB_Interval_Ms := Clamp_Interval (Parse_Positive (V, K));
      elsif K = "ksem_filter_tau_ms" or else K = "ksem-filter-tau-ms" then
         Cfg.KSEM_Filter_Tau_Ms := Parse_Natural (V, K);
      elsif K = "db_path" or else K = "db" then
         Cfg.DB_Path := To_Unbounded_String (V);
      elsif K = "flush_interval_ms" or else K = "flush-ms" then
         Cfg.Flush_Interval_Ms := Clamp_Interval (Parse_Positive (V, K));
      elsif K = "retention_days" or else K = "retention-days" then
         Cfg.Retention_Days := Parse_Natural (V, K);
      elsif K = "max_samples" or else K = "max-samples" then
         Cfg.Max_Samples := Parse_Natural (V, K);
      elsif K = "max_events" or else K = "max-events" then
         Cfg.Max_Events := Parse_Natural (V, K);
      elsif K = "backup_dir" or else K = "backup-dir" then
         Cfg.Backup_Dir := To_Unbounded_String (V);
      elsif K = "backup_interval_hours" or else K = "backup-interval-hours" then
         Cfg.Backup_Interval_Hours := Parse_Natural (V, K);
      elsif K = "backup_keep" or else K = "backup-keep" then
         Cfg.Backup_Keep := Parse_Natural (V, K);
      elsif K = "event_v_high" or else K = "event-v-high" then
         Cfg.Events.Voltage_High_V := Parse_Float (V, K);
      elsif K = "event_v_low" or else K = "event-v-low" then
         Cfg.Events.Voltage_Low_V := Parse_Float (V, K);
      elsif K = "event_v_unbalance" or else K = "event-v-unbalance" then
         Cfg.Events.Voltage_Unbalance_Pct := Parse_Float (V, K);
      elsif K = "event_f_high" or else K = "event-f-high" then
         Cfg.Events.Freq_High_Hz := Parse_Float (V, K);
      elsif K = "event_f_low" or else K = "event-f-low" then
         Cfg.Events.Freq_Low_Hz := Parse_Float (V, K);
      elsif K = "event_temp_high" or else K = "event-temp-high" then
         Cfg.Events.Temp_High_C := Parse_Float (V, K);
      elsif K = "http_host" or else K = "http-host" then
         Cfg.HTTP_Host := To_Unbounded_String (V);
      elsif K = "http_port" or else K = "http-port" then
         Cfg.HTTP_Port := Parse_Positive (V, K);
      elsif K = "web_root" or else K = "web-root" then
         Cfg.Web_Root := To_Unbounded_String (V);
      elsif K = "auth_password" or else K = "auth-password" then
         Cfg.Auth_Password := To_Unbounded_String (V);
      elsif K = "simulate" then
         Cfg.Simulate := Parse_Bool (V);
      else
         raise Config_Error with "Unknown config key: " & K;
      end if;
   end Apply_Key_Value;

   procedure Load_File (Cfg : in out App_Config; Path : String) is
      use Ada.Text_IO;
      F : File_Type;
   begin
      if not Ada.Directories.Exists (Path) then
         raise Config_Error with "Config file not found: " & Path;
      end if;

      Open (F, In_File, Path);
      while not End_Of_File (F) loop
         declare
            Line : constant String := Trim (Get_Line (F));
            Eq   : Natural;
         begin
            if Line'Length > 0 and then Line (Line'First) /= '#' and then Line (Line'First) /= ';' then
               Eq := Ada.Strings.Fixed.Index (Line, "=");
               if Eq = 0 then
                  Close (F);
                  raise Config_Error with "Malformed config line: " & Line;
               end if;
               Apply_Key_Value (Cfg, Line (Line'First .. Eq - 1), Line (Eq + 1 .. Line'Last));
            end if;
         end;
      end loop;
      Close (F);
   end Load_File;

   ----------
   -- Load --
   ----------

   function Load return App_Config is
      package CL renames Ada.Command_Line;
      package Env renames Ada.Environment_Variables;

      Cfg : App_Config;
      I   : Positive := 1;

      procedure Advance_Arg (Flag : String) is
      begin
         if I >= CL.Argument_Count then
            raise Config_Error with "Missing value for " & Flag;
         end if;
         I := I + 1;
      end Advance_Arg;
   begin
      --  Library defaults
      Cfg.Inverter_Port := Ada_Modbus.Energy.Kostal.Default_Port;
      Cfg.Inverter_Unit := Natural (Ada_Modbus.Energy.Kostal.Default_Unit);
      Cfg.KSEM_Port     := Ada_Modbus.Energy.KSEM.Default_Port;
      Cfg.KSEM_Unit     := Natural (Ada_Modbus.Energy.KSEM.Default_Unit);

      --  Environment variables
      if Env.Exists ("KOSTAL_INVERTER_HOST") then
         Cfg.Inverter_Host := To_Unbounded_String (Env.Value ("KOSTAL_INVERTER_HOST"));
      end if;
      if Env.Exists ("KOSTAL_KSEM_HOST") then
         Cfg.KSEM_Host := To_Unbounded_String (Env.Value ("KOSTAL_KSEM_HOST"));
      end if;
      if Env.Exists ("KOSTAL_DB_PATH") then
         Cfg.DB_Path := To_Unbounded_String (Env.Value ("KOSTAL_DB_PATH"));
      end if;
      if Env.Exists ("KOSTAL_HTTP_PORT") then
         Cfg.HTTP_Port := Parse_Positive (Env.Value ("KOSTAL_HTTP_PORT"), "KOSTAL_HTTP_PORT");
      end if;
      if Env.Exists ("KOSTAL_MAX_SAMPLES") then
         Cfg.Max_Samples := Parse_Natural (Env.Value ("KOSTAL_MAX_SAMPLES"), "KOSTAL_MAX_SAMPLES");
      end if;
      if Env.Exists ("KOSTAL_BACKUP_DIR") then
         Cfg.Backup_Dir := To_Unbounded_String (Env.Value ("KOSTAL_BACKUP_DIR"));
      end if;
      if Env.Exists ("KOSTAL_BACKUP_INTERVAL_HOURS") then
         Cfg.Backup_Interval_Hours :=
           Parse_Natural (Env.Value ("KOSTAL_BACKUP_INTERVAL_HOURS"), "KOSTAL_BACKUP_INTERVAL_HOURS");
      end if;
      if Env.Exists ("KOSTAL_BACKUP_KEEP") then
         Cfg.Backup_Keep := Parse_Natural (Env.Value ("KOSTAL_BACKUP_KEEP"), "KOSTAL_BACKUP_KEEP");
      end if;
      if Env.Exists ("KOSTAL_AUTH_PASSWORD") then
         Cfg.Auth_Password := To_Unbounded_String (Env.Value ("KOSTAL_AUTH_PASSWORD"));
      end if;

      --  First pass: find --config if provided
      for J in 1 .. CL.Argument_Count loop
         if CL.Argument (J) = "--config" and then J < CL.Argument_Count then
            Cfg.Config_File := To_Unbounded_String (CL.Argument (J + 1));
            Load_File (Cfg, CL.Argument (J + 1));
         end if;
      end loop;

      --  Second pass: CLI flags override config file and env
      while I <= CL.Argument_Count loop
         declare
            Arg : constant String := CL.Argument (I);
         begin
            if Arg = "--help" or else Arg = "-h" then
               Cfg.Show_Help := True;
            elsif Arg = "--version" or else Arg = "-V" then
               Cfg.Show_Version := True;
            elsif Arg = "--config" then
               I := I + 1;  --  already handled
            elsif Arg = "--simulate" then
               Cfg.Simulate := True;
            elsif Arg = "--inverter-host" then
               Advance_Arg (Arg);
               Cfg.Inverter_Host := To_Unbounded_String (CL.Argument (I));
            elsif Arg = "--inverter-port" then
               Advance_Arg (Arg);
               Cfg.Inverter_Port := Parse_Positive (CL.Argument (I), Arg);
            elsif Arg = "--inverter-unit" then
               Advance_Arg (Arg);
               Cfg.Inverter_Unit := Parse_Natural (CL.Argument (I), Arg);
            elsif Arg = "--inverter-interval-ms" then
               Advance_Arg (Arg);
               Cfg.Inverter_Interval_Ms := Clamp_Interval (Parse_Positive (CL.Argument (I), Arg));
            elsif Arg = "--inverter-db-interval-ms" then
               Advance_Arg (Arg);
               Cfg.Inverter_DB_Interval_Ms := Clamp_Interval (Parse_Positive (CL.Argument (I), Arg));
            elsif Arg = "--inverter-filter-tau-ms" then
               Advance_Arg (Arg);
               Cfg.Inverter_Filter_Tau_Ms := Parse_Natural (CL.Argument (I), Arg);
            elsif Arg = "--ksem-host" then
               Advance_Arg (Arg);
               Cfg.KSEM_Host := To_Unbounded_String (CL.Argument (I));
            elsif Arg = "--ksem-port" then
               Advance_Arg (Arg);
               Cfg.KSEM_Port := Parse_Positive (CL.Argument (I), Arg);
            elsif Arg = "--ksem-unit" then
               Advance_Arg (Arg);
               Cfg.KSEM_Unit := Parse_Natural (CL.Argument (I), Arg);
            elsif Arg = "--ksem-interval-ms" then
               Advance_Arg (Arg);
               Cfg.KSEM_Interval_Ms := Clamp_Interval (Parse_Positive (CL.Argument (I), Arg));
            elsif Arg = "--ksem-db-interval-ms" then
               Advance_Arg (Arg);
               Cfg.KSEM_DB_Interval_Ms := Clamp_Interval (Parse_Positive (CL.Argument (I), Arg));
            elsif Arg = "--ksem-filter-tau-ms" then
               Advance_Arg (Arg);
               Cfg.KSEM_Filter_Tau_Ms := Parse_Natural (CL.Argument (I), Arg);
            elsif Arg = "--db" then
               Advance_Arg (Arg);
               Cfg.DB_Path := To_Unbounded_String (CL.Argument (I));
            elsif Arg = "--flush-ms" then
               Advance_Arg (Arg);
               Cfg.Flush_Interval_Ms := Clamp_Interval (Parse_Positive (CL.Argument (I), Arg));
            elsif Arg = "--retention-days" then
               Advance_Arg (Arg);
               Cfg.Retention_Days := Parse_Natural (CL.Argument (I), Arg);
            elsif Arg = "--max-samples" then
               Advance_Arg (Arg);
               Cfg.Max_Samples := Parse_Natural (CL.Argument (I), Arg);
            elsif Arg = "--max-events" then
               Advance_Arg (Arg);
               Cfg.Max_Events := Parse_Natural (CL.Argument (I), Arg);
            elsif Arg = "--backup-dir" then
               Advance_Arg (Arg);
               Cfg.Backup_Dir := To_Unbounded_String (CL.Argument (I));
            elsif Arg = "--backup-interval-hours" then
               Advance_Arg (Arg);
               Cfg.Backup_Interval_Hours := Parse_Natural (CL.Argument (I), Arg);
            elsif Arg = "--backup-keep" then
               Advance_Arg (Arg);
               Cfg.Backup_Keep := Parse_Natural (CL.Argument (I), Arg);
            elsif Arg = "--event-v-high" then
               Advance_Arg (Arg);
               Cfg.Events.Voltage_High_V := Parse_Float (CL.Argument (I), Arg);
            elsif Arg = "--event-v-low" then
               Advance_Arg (Arg);
               Cfg.Events.Voltage_Low_V := Parse_Float (CL.Argument (I), Arg);
            elsif Arg = "--event-v-unbalance" then
               Advance_Arg (Arg);
               Cfg.Events.Voltage_Unbalance_Pct := Parse_Float (CL.Argument (I), Arg);
            elsif Arg = "--event-f-high" then
               Advance_Arg (Arg);
               Cfg.Events.Freq_High_Hz := Parse_Float (CL.Argument (I), Arg);
            elsif Arg = "--event-f-low" then
               Advance_Arg (Arg);
               Cfg.Events.Freq_Low_Hz := Parse_Float (CL.Argument (I), Arg);
            elsif Arg = "--event-temp-high" then
               Advance_Arg (Arg);
               Cfg.Events.Temp_High_C := Parse_Float (CL.Argument (I), Arg);
            elsif Arg = "--http-host" then
               Advance_Arg (Arg);
               Cfg.HTTP_Host := To_Unbounded_String (CL.Argument (I));
            elsif Arg = "--http-port" then
               Advance_Arg (Arg);
               Cfg.HTTP_Port := Parse_Positive (CL.Argument (I), Arg);
            elsif Arg = "--web-root" then
               Advance_Arg (Arg);
               Cfg.Web_Root := To_Unbounded_String (CL.Argument (I));
            elsif Arg = "--auth-password" then
               Advance_Arg (Arg);
               Cfg.Auth_Password := To_Unbounded_String (CL.Argument (I));
            else
               raise Config_Error with "Unknown argument: " & Arg;
            end if;
         end;
         I := I + 1;
      end loop;

      if Cfg.Simulate then
         if Length (Cfg.Inverter_Host) = 0 then
            Cfg.Inverter_Host := To_Unbounded_String (Sim_Inverter_Host);
            Cfg.Inverter_Port := Sim_Inverter_Port;
            Cfg.Inverter_Unit := Sim_Inverter_Unit;
         end if;
         if Length (Cfg.KSEM_Host) = 0 then
            Cfg.KSEM_Host := To_Unbounded_String (Sim_KSEM_Host);
            Cfg.KSEM_Port := Sim_KSEM_Port;
            Cfg.KSEM_Unit := Sim_KSEM_Unit;
         end if;
      end if;

      return Cfg;
   end Load;

   -----------------
   -- Print_Usage --
   -----------------

   procedure Print_Usage is
      use Ada.Text_IO;
   begin
      Put_Line ("kostal_monitor " & Version_String &
                " - High-resolution Kostal inverter & KSEM Modbus monitor");
      New_Line;
      Put_Line ("Usage: kostal_monitor [options]");
      New_Line;
      Put_Line ("Options:");
      Put_Line ("  --config <file>              Load key=value config file");
      Put_Line ("  --inverter-host <ip>         Kostal inverter host/IP (empty = disabled)");
      Put_Line ("  --inverter-port <port>       Modbus TCP port (default: 1502)");
      Put_Line ("  --inverter-unit <id>         SunSpec unit ID (default: 71)");
      Put_Line ("  --inverter-interval-ms <ms>     Poll interval >= 100 ms (default: 1000)");
      Put_Line ("  --inverter-db-interval-ms <ms>  DB write interval after decimation (default: 5000)");
      Put_Line ("  --inverter-filter-tau-ms <ms>   PT1 time constant tau in ms (0 = off, default: 5000)");
      Put_Line ("  --ksem-host <ip>                KSEM host/IP (empty = disabled)");
      Put_Line ("  --ksem-port <port>              Modbus TCP port (default: 502)");
      Put_Line ("  --ksem-unit <id>                SunSpec unit ID (default: 1)");
      Put_Line ("  --ksem-interval-ms <ms>         Poll interval >= 100 ms (default: 200)");
      Put_Line ("  --ksem-db-interval-ms <ms>      DB write interval after decimation (default: 2000)");
      Put_Line ("  --ksem-filter-tau-ms <ms>       PT1 time constant tau in ms (0 = off, default: 2000)");
      Put_Line ("  --db <path>                  SQLite database path (default: kostal_monitor.db)");
      Put_Line ("  --flush-ms <ms>              SQLite batch flush interval (default: 1000)");
      Put_Line ("  --retention-days <days>      Delete rows older than N days (0 = unlimited)");
      Put_Line ("  --max-samples <n>               Max rows per table before eviction (0 = unlimited, default: 2000000)");
      Put_Line ("  --max-events <n>                Max recorded events before eviction (0 = unlimited, default: 10000)");
      Put_Line ("  --backup-dir <dir>              Directory for online VACUUM INTO backups (empty = disabled)");
      Put_Line ("  --backup-interval-hours <h>     Backup interval in hours (0 = disabled, default: 24)");
      Put_Line ("  --backup-keep <n>               Number of backups to retain (0 = unlimited, default: 7)");
      Put_Line ("  --event-v-high <V>              Over-voltage threshold in V (default: 253.0)");
      Put_Line ("  --event-v-low <V>               Under-voltage threshold in V (default: 207.0)");
      Put_Line ("  --event-v-unbalance <pct>       Voltage unbalance threshold in % (default: 2.0)");
      Put_Line ("  --event-f-high <Hz>             Over-frequency threshold in Hz (default: 50.20)");
      Put_Line ("  --event-f-low <Hz>              Under-frequency threshold in Hz (default: 49.80)");
      Put_Line ("  --event-temp-high <C>           Inverter over-temp threshold in C (default: 70.0)");
      Put_Line ("  --http-host <ip>             HTTP bind address (default: 0.0.0.0)");
      Put_Line ("  --http-port <port>           HTTP server port (default: 8080)");
      Put_Line ("  --web-root <dir>             Static React bundle directory (default: web/dist)");
      Put_Line ("  --auth-password <pass>       Optional login password (prefer config/env; empty = disabled)");
      Put_Line ("  --simulate                   Run built-in SunSpec Modbus simulator");
      Put_Line ("  -h, --help                   Show this help");
      Put_Line ("  -V, --version                Show version");
   end Print_Usage;

end Monitor.Config;
