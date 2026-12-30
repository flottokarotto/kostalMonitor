--  Kostal_Monitor - High-resolution Kostal inverter & KSEM monitor
--  Copyright (c) 2026 Florian Fischer
--  SPDX-License-Identifier: MIT

with Ada.Exceptions;
with Ada.Real_Time;
with Ada.Strings.Unbounded; use Ada.Strings.Unbounded;
with Ada.Text_IO;           use Ada.Text_IO;
with Interfaces;            use Interfaces;

with Monitor.Config;
with Monitor.Database;
with Monitor.Modbus_Kostal;
with Monitor.Modbus_KSEM;
with Monitor.Signals;
with Monitor.Simulator;
with Monitor.State;
with Monitor.Time;
with Monitor.Types;
with Monitor.Web_Server;

procedure Kostal_Monitor is

   Cfg : Monitor.Config.App_Config;

   task type DB_Writer_Task
     (Flush_Ms       : Positive;
      Retention_Days : Natural;
      Max_Samples    : Natural;
      Max_Events     : Natural)
   is
      entry Start;
      entry Stop;
   end DB_Writer_Task;

   task body DB_Writer_Task is
      use Ada.Real_Time;
      DB_Path    : constant String := To_String (Cfg.DB_Path);
      Writer     : Monitor.Database.Writer_Handle;
      Inv_Buf    : Monitor.Types.Inverter_Sample_Array (1 .. Monitor.State.Queue_Capacity);
      KSEM_Buf   : Monitor.Types.KSEM_Sample_Array (1 .. Monitor.State.Queue_Capacity);
      Ev_Buf     : Monitor.Types.Event_Record_Array (1 .. Monitor.State.Event_Queue_Capacity);
      Inv_Cnt    : Natural := 0;
      KSEM_Cnt   : Natural := 0;
      Ev_Cnt     : Natural := 0;
      Inv_Meta   : Monitor.Types.Device_Metadata;
      KSEM_Meta  : Monitor.Types.Device_Metadata;
      Inv_Dirty  : Boolean := False;
      KSEM_Dirty : Boolean := False;
      Next_Flush : Ada.Real_Time.Time;
      Last_Prune : Integer_64 := Monitor.Time.Monotonic_Ms;
      Stopped    : Boolean := False;

      procedure Do_Flush is
         New_Inv_Meta   : Monitor.Types.Device_Metadata;
         New_KSEM_Meta  : Monitor.Types.Device_Metadata;
         New_Inv_Dirty  : Boolean := False;
         New_KSEM_Dirty : Boolean := False;
         Added          : Natural := 0;
      begin
         --  Stage 1: device metadata (keep dirty flags on error for retry)
         begin
            Monitor.State.Live_State.Pop_Dirty_Meta
              (New_Inv_Meta, New_Inv_Dirty, New_KSEM_Meta, New_KSEM_Dirty);
            if New_Inv_Dirty then
               Inv_Meta  := New_Inv_Meta;
               Inv_Dirty := True;
            end if;
            if New_KSEM_Dirty then
               KSEM_Meta  := New_KSEM_Meta;
               KSEM_Dirty := True;
            end if;

            if Inv_Dirty then
               Monitor.Database.Upsert_Device (Writer, Inv_Meta);
               Inv_Dirty := False;
            end if;
            if KSEM_Dirty then
               Monitor.Database.Upsert_Device (Writer, KSEM_Meta);
               KSEM_Dirty := False;
            end if;
         exception
            when E : others =>
               Put_Line (Standard_Error,
                         "[db-writer] metadata flush error: "
                         & Ada.Exceptions.Exception_Message (E));
         end;

         --  Stage 2: samples (retain pending buffers across failed inserts)
         begin
            if Inv_Cnt < Inv_Buf'Last then
               Monitor.State.Live_State.Drain_Inverter
                 (Inv_Buf (Inv_Cnt + 1 .. Inv_Buf'Last), Added);
               Inv_Cnt := Inv_Cnt + Added;
            end if;
            if KSEM_Cnt < KSEM_Buf'Last then
               Monitor.State.Live_State.Drain_KSEM
                 (KSEM_Buf (KSEM_Cnt + 1 .. KSEM_Buf'Last), Added);
               KSEM_Cnt := KSEM_Cnt + Added;
            end if;
            if Inv_Cnt > 0 or else KSEM_Cnt > 0 then
               Monitor.Database.Flush_Batch
                 (Writer, Inv_Buf (1 .. Inv_Cnt), KSEM_Buf (1 .. KSEM_Cnt));
               Inv_Cnt  := 0;
               KSEM_Cnt := 0;
               Monitor.Database.Enforce_Max_Samples (Writer, Max_Samples);
            end if;
         exception
            when E : others =>
               Put_Line (Standard_Error,
                         "[db-writer] sample flush error: "
                         & Ada.Exceptions.Exception_Message (E));
         end;

         --  Stage 3: events (retain pending buffer across failed inserts)
         begin
            if Ev_Cnt < Ev_Buf'Last then
               Monitor.State.Live_State.Drain_Events
                 (Ev_Buf (Ev_Cnt + 1 .. Ev_Buf'Last), Added);
               Ev_Cnt := Ev_Cnt + Added;
            end if;
            if Ev_Cnt > 0 then
               Monitor.Database.Upsert_Events (Writer, Ev_Buf (1 .. Ev_Cnt));
               Ev_Cnt := 0;
               Monitor.Database.Enforce_Max_Events (Writer, Max_Events);
            end if;
         exception
            when E : others =>
               Put_Line (Standard_Error,
                         "[db-writer] event flush error: "
                         & Ada.Exceptions.Exception_Message (E));
         end;
      end Do_Flush;
   begin
      accept Start;
      Monitor.Database.Open_Writer (Writer, DB_Path);
      Monitor.Database.Enforce_Max_Samples (Writer, Max_Samples);
      Next_Flush := Clock + Milliseconds (Flush_Ms);

      while not Stopped loop
         select
            accept Stop do
               Stopped := True;
            end Stop;
         or
            delay until Next_Flush;
         end select;

         Do_Flush;

         if Retention_Days > 0 then
            declare
               Now_M : constant Integer_64 := Monitor.Time.Monotonic_Ms;
            begin
               if Now_M - Last_Prune >= 3_600_000 then
                  Last_Prune := Now_M;
                  Monitor.Database.Prune_Old_Data
                    (Writer,
                     Monitor.Time.Now_Ms - Integer_64 (Retention_Days) * 86_400_000);
               end if;
            end;
         end if;

         Next_Flush := Next_Flush + Milliseconds (Flush_Ms);
         if Next_Flush < Clock then
            Next_Flush := Clock + Milliseconds (Flush_Ms);
         end if;
      end loop;

      --  Final flush on exit
      Do_Flush;
      Monitor.Database.Close_Writer (Writer);
   exception
      when E : others =>
         Put_Line (Standard_Error,
                   "[db-writer] fatal: " & Ada.Exceptions.Exception_Message (E));
         Monitor.Database.Close_Writer (Writer);
   end DB_Writer_Task;

   type String_Access is access constant String;
   type Inv_Poller_Access is access Monitor.Modbus_Kostal.Poller_Task;
   type KSEM_Poller_Access is access Monitor.Modbus_KSEM.Poller_Task;

   Inv_Host_Ptr  : String_Access;
   KSEM_Host_Ptr : String_Access;
   Inv_Poller    : Inv_Poller_Access := null;
   KSEM_Poller   : KSEM_Poller_Access := null;

begin
   begin
      Cfg := Monitor.Config.Load;
   exception
      when E : Monitor.Config.Config_Error =>
         Put_Line (Standard_Error, "Config error: " & Ada.Exceptions.Exception_Message (E));
         Monitor.Config.Print_Usage;
         return;
   end;

   if Cfg.Show_Help then
      Monitor.Config.Print_Usage;
      return;
   end if;

   if Cfg.Show_Version then
      Put_Line ("kostal_monitor " & Monitor.Config.Version_String);
      return;
   end if;

   declare
      Inv_Enabled  : constant Boolean := Length (Cfg.Inverter_Host) > 0;
      KSEM_Enabled : constant Boolean := Length (Cfg.KSEM_Host) > 0;
   begin
      Put_Line ("=== kostal_monitor " & Monitor.Config.Version_String & " ===");
      Put_Line ("Database:  " & To_String (Cfg.DB_Path));
      Put_Line ("Max smpl:  " & Cfg.Max_Samples'Image & " per table (0 = unlimited)");
      Put_Line ("Events:    U=" & Integer (Cfg.Events.Voltage_Low_V)'Image & ".."
                & Integer (Cfg.Events.Voltage_High_V)'Image & " V, f="
                & Float'Image (Cfg.Events.Freq_Low_Hz) & ".."
                & Float'Image (Cfg.Events.Freq_High_Hz) & " Hz, Tmax="
                & Integer (Cfg.Events.Temp_High_C)'Image & " C (max"
                & Cfg.Max_Events'Image & ")");
      Put_Line ("Web root:  " & To_String (Cfg.Web_Root));
      Put_Line ("HTTP:      http://" & To_String (Cfg.HTTP_Host) & ":" & Cfg.HTTP_Port'Image);

      if Cfg.Simulate then
         Put_Line ("Mode:      SIMULATION (SunSpec Modbus TCP on 127.0.0.1:11502 & 10502)");
         Monitor.Simulator.Start
           (Inv_Port  => Monitor.Config.Sim_Inverter_Port,
            Inv_Unit  => Monitor.Config.Sim_Inverter_Unit,
            KSEM_Port => Monitor.Config.Sim_KSEM_Port,
            KSEM_Unit => Monitor.Config.Sim_KSEM_Unit);
         delay 0.15;
      end if;

      if Inv_Enabled then
         Put_Line ("Inverter:  " & To_String (Cfg.Inverter_Host)
                   & ":" & Cfg.Inverter_Port'Image
                   & " (unit" & Cfg.Inverter_Unit'Image
                   & ", poll" & Cfg.Inverter_Interval_Ms'Image & " ms"
                   & " -> db" & Cfg.Inverter_DB_Interval_Ms'Image & " ms"
                   & ", PT1 tau" & Cfg.Inverter_Filter_Tau_Ms'Image & " ms)");
      else
         Put_Line ("Inverter:  disabled");
      end if;

      if KSEM_Enabled then
         Put_Line ("KSEM:      " & To_String (Cfg.KSEM_Host)
                   & ":" & Cfg.KSEM_Port'Image
                   & " (unit" & Cfg.KSEM_Unit'Image
                   & ", poll" & Cfg.KSEM_Interval_Ms'Image & " ms"
                   & " -> db" & Cfg.KSEM_DB_Interval_Ms'Image & " ms"
                   & ", PT1 tau" & Cfg.KSEM_Filter_Tau_Ms'Image & " ms)");
      else
         Put_Line ("KSEM:      disabled");
      end if;

      Monitor.Database.Initialize_Schema (To_String (Cfg.DB_Path));

      Monitor.State.Live_State.Initialize
        (Start_Ms     => Monitor.Time.Now_Ms,
         Simulate     => Cfg.Simulate,
         Inv_Enabled  => Inv_Enabled,
         KSEM_Enabled => KSEM_Enabled);

      declare
         Writer_Task : DB_Writer_Task
           (Cfg.Flush_Interval_Ms, Cfg.Retention_Days, Cfg.Max_Samples, Cfg.Max_Events);

         procedure Wait_Pollers (Max_Wait_Ms : Natural) is
            Waited : Natural := 0;
         begin
            while Waited < Max_Wait_Ms loop
               exit when (Inv_Poller = null or else Inv_Poller'Terminated)
                 and then (KSEM_Poller = null or else KSEM_Poller'Terminated);
               delay 0.05;
               Waited := Waited + 50;
            end loop;
         end Wait_Pollers;

         procedure Stop_Writer is
         begin
            if not Writer_Task'Terminated then
               select
                  Writer_Task.Stop;
               or
                  delay 5.0;
                  Put_Line (Standard_Error, "[shutdown] timed out waiting for db-writer Stop");
               end select;
            end if;
         exception
            when Tasking_Error =>
               Put_Line (Standard_Error, "[shutdown] db-writer already terminated");
         end Stop_Writer;
      begin
         Writer_Task.Start;

         if Inv_Enabled then
            Inv_Host_Ptr := new String'(To_String (Cfg.Inverter_Host));
            Inv_Poller := new Monitor.Modbus_Kostal.Poller_Task
              (Host_Access    => Inv_Host_Ptr,
               Port           => Cfg.Inverter_Port,
               Unit_Id        => Cfg.Inverter_Unit,
               Interval_Ms    => Cfg.Inverter_Interval_Ms,
               DB_Interval_Ms => Cfg.Inverter_DB_Interval_Ms,
               Filter_Tau_Ms  => Cfg.Inverter_Filter_Tau_Ms);
            Inv_Poller.Start
              (Thresholds   => Cfg.Events,
               Monitor_Grid => not KSEM_Enabled);
         end if;

         if KSEM_Enabled then
            KSEM_Host_Ptr := new String'(To_String (Cfg.KSEM_Host));
            KSEM_Poller := new Monitor.Modbus_KSEM.Poller_Task
              (Host_Access    => KSEM_Host_Ptr,
               Port           => Cfg.KSEM_Port,
               Unit_Id        => Cfg.KSEM_Unit,
               Interval_Ms    => Cfg.KSEM_Interval_Ms,
               DB_Interval_Ms => Cfg.KSEM_DB_Interval_Ms,
               Filter_Tau_Ms  => Cfg.KSEM_Filter_Tau_Ms);
            KSEM_Poller.Start (Thresholds => Cfg.Events);
         end if;

         Monitor.Web_Server.Start (Cfg);
         Monitor.Signals.Install;
         Put_Line ("Running. Press Ctrl+C to stop.");

         while not Monitor.State.Live_State.Is_Shutdown
           and then not Monitor.Signals.Shutdown_Requested
         loop
            delay 0.25;
         end loop;
         Monitor.State.Live_State.Request_Shutdown;

         Put_Line ("Shutting down...");
         Monitor.Web_Server.Stop;

         if Cfg.Simulate then
            Monitor.Simulator.Stop;
         end if;

         --  Wait for pollers to finish in-flight polls and flush events before stopping writer
         Wait_Pollers (Max_Wait_Ms => 4_000);
         Stop_Writer;
      exception
         when others =>
            Monitor.State.Live_State.Request_Shutdown;
            Monitor.Web_Server.Stop;
            if Cfg.Simulate then
               Monitor.Simulator.Stop;
            end if;
            Wait_Pollers (Max_Wait_Ms => 4_000);
            Stop_Writer;
            raise;
      end;
   end;

   Put_Line ("Shutdown complete.");
exception
   when E : others =>
      Put_Line (Standard_Error, "Fatal error: " & Ada.Exceptions.Exception_Information (E));
      Monitor.State.Live_State.Request_Shutdown;
      Monitor.Web_Server.Stop;
      if Cfg.Simulate then
         Monitor.Simulator.Stop;
      end if;
end Kostal_Monitor;
