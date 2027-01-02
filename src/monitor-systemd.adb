--  Monitor.Systemd - Implementation backed by src/sd_notify_shim.c
--  Copyright (c) 2026 Florian Fischer
--  SPDX-License-Identifier: MIT

with Ada.Environment_Variables;
with Interfaces;
with Interfaces.C;
with Interfaces.C.Strings;

package body Monitor.Systemd is

   use type Interfaces.C.int;
   use type Interfaces.Integer_64;

   function C_SD_Notify (State : Interfaces.C.Strings.chars_ptr) return Interfaces.C.int
     with Import,
          Convention    => C,
          External_Name => "kostal_sd_notify";

   function C_Getpid return Interfaces.C.long
     with Import,
          Convention    => C,
          External_Name => "kostal_getpid";

   ------------
   -- Notify --
   ------------

   function Notify (State : String) return Boolean is
      C_State : Interfaces.C.Strings.chars_ptr := Interfaces.C.Strings.New_String (State);
      RC      : Interfaces.C.int;
   begin
      RC := C_SD_Notify (C_State);
      Interfaces.C.Strings.Free (C_State);
      return RC > 0;
   exception
      when others =>
         Interfaces.C.Strings.Free (C_State);
         return False;
   end Notify;

   ------------------
   -- Notify_Ready --
   ------------------

   procedure Notify_Ready is
      Ignored : Boolean;
      pragma Unreferenced (Ignored);
   begin
      Ignored := Notify ("READY=1");
   end Notify_Ready;

   ---------------------
   -- Notify_Watchdog --
   ---------------------

   procedure Notify_Watchdog is
      Ignored : Boolean;
      pragma Unreferenced (Ignored);
   begin
      Ignored := Notify ("WATCHDOG=1");
   end Notify_Watchdog;

   ---------------------
   -- Notify_Stopping --
   ---------------------

   procedure Notify_Stopping is
      Ignored : Boolean;
      pragma Unreferenced (Ignored);
   begin
      Ignored := Notify ("STOPPING=1");
   end Notify_Stopping;

   -------------------
   -- Notify_Status --
   -------------------

   procedure Notify_Status (Msg : String) is
      Ignored : Boolean;
      pragma Unreferenced (Ignored);
   begin
      Ignored := Notify ("STATUS=" & Msg);
   end Notify_Status;

   --------------------------
   -- Watchdog_Interval_Ms --
   --------------------------

   function Watchdog_Interval_Ms return Natural is
      package Env renames Ada.Environment_Variables;
      Usec_Str : constant String :=
        (if Env.Exists ("WATCHDOG_USEC") then Env.Value ("WATCHDOG_USEC") else "");
      Usec     : Interfaces.Integer_64;
      Ms       : Interfaces.Integer_64;
   begin
      if Usec_Str'Length = 0 then
         return 0;
      end if;

      if Env.Exists ("WATCHDOG_PID") then
         declare
            Pid_Str : constant String := Env.Value ("WATCHDOG_PID");
         begin
            if Pid_Str'Length > 0 then
               if Long_Integer'Value (Pid_Str) /= Long_Integer (C_Getpid) then
                  return 0;
               end if;
            end if;
         exception
            when Constraint_Error =>
               return 0;
         end;
      end if;

      Usec := Interfaces.Integer_64'Value (Usec_Str);
      if Usec <= 0 then
         return 0;
      end if;

      Ms := Usec / 1_000;
      if Ms < 1_000 then
         return 1_000;
      elsif Ms > Interfaces.Integer_64 (Natural'Last) then
         return Natural'Last;
      else
         return Natural (Ms);
      end if;
   exception
      when Constraint_Error =>
         return 0;
   end Watchdog_Interval_Ms;

end Monitor.Systemd;
