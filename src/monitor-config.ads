--  Monitor.Config - CLI, environment, and config-file parsing
--  Copyright (c) 2026 Florian Fischer
--  SPDX-License-Identifier: MIT

with Ada.Strings.Unbounded; use Ada.Strings.Unbounded;
with Monitor.Types;

package Monitor.Config is

   Version_String : constant String := "0.1.0";

   Sim_Inverter_Host : constant String := "127.0.0.1";
   Sim_Inverter_Port : constant Natural := 11502;
   Sim_Inverter_Unit : constant Natural := 71;

   Sim_KSEM_Host     : constant String := "127.0.0.1";
   Sim_KSEM_Port     : constant Natural := 10502;
   Sim_KSEM_Unit     : constant Natural := 1;

   type App_Config is record
      Inverter_Host           : Unbounded_String;
      Inverter_Port           : Natural := 1502;
      Inverter_Unit           : Natural := 71;
      Inverter_Interval_Ms    : Positive := 1000;
      Inverter_DB_Interval_Ms : Positive := 5000;
      Inverter_Filter_Tau_Ms  : Natural  := 5000;

      KSEM_Host               : Unbounded_String;
      KSEM_Port               : Natural := 502;
      KSEM_Unit               : Natural := 1;
      KSEM_Interval_Ms        : Positive := 200;
      KSEM_DB_Interval_Ms     : Positive := 2000;
      KSEM_Filter_Tau_Ms      : Natural  := 2000;

      DB_Path               : Unbounded_String := To_Unbounded_String ("kostal_monitor.db");
      Flush_Interval_Ms     : Positive := 1000;
      Retention_Days        : Natural := 0;
      Max_Samples           : Natural := 2_000_000;
      Max_Events            : Natural := 10_000;
      Backup_Dir            : Unbounded_String;
      Backup_Interval_Hours : Natural := 24;
      Backup_Keep           : Natural := 7;
      Events                : Monitor.Types.Event_Thresholds;

      HTTP_Host            : Unbounded_String := To_Unbounded_String ("0.0.0.0");
      HTTP_Port            : Positive := 8080;
      Web_Root             : Unbounded_String := To_Unbounded_String ("web/dist");
      Auth_Password        : Unbounded_String;

      Simulate             : Boolean := False;
      Config_File          : Unbounded_String;

      Show_Help            : Boolean := False;
      Show_Version         : Boolean := False;
   end record;

   Config_Error : exception;

   --  Load defaults -> env vars -> optional config file -> CLI args
   function Load return App_Config;

   procedure Print_Usage;

end Monitor.Config;
