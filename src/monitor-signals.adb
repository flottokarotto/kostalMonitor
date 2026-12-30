--  Monitor.Signals - Implementation (POSIX signal + atomic flag)
--  Copyright (c) 2026 Florian Fischer
--  SPDX-License-Identifier: MIT

with Interfaces.C;
with System;

package body Monitor.Signals is

   use type Interfaces.C.int;

   SIGINT  : constant Interfaces.C.int := 2;
   SIGTERM : constant Interfaces.C.int := 15;

   Stop_Flag : aliased Interfaces.C.int := 0
     with Atomic, Volatile;

   type Signal_Handler_Access is access procedure (Sig : Interfaces.C.int)
     with Convention => C;

   procedure On_Signal (Sig : Interfaces.C.int)
     with Convention => C;

   procedure On_Signal (Sig : Interfaces.C.int) is
      pragma Unreferenced (Sig);
   begin
      Stop_Flag := 1;
   end On_Signal;

   function C_Signal
     (Sig     : Interfaces.C.int;
      Handler : Signal_Handler_Access) return System.Address
     with Import,
          Convention    => C,
          External_Name => "signal";

   -------------
   -- Install --
   -------------

   procedure Install is
      Ignored : System.Address;
      pragma Unreferenced (Ignored);
   begin
      Stop_Flag := 0;
      Ignored := C_Signal (SIGINT, On_Signal'Access);
      Ignored := C_Signal (SIGTERM, On_Signal'Access);
   end Install;

   ------------------------
   -- Shutdown_Requested --
   ------------------------

   function Shutdown_Requested return Boolean is
   begin
      return Stop_Flag /= 0;
   end Shutdown_Requested;

end Monitor.Signals;
