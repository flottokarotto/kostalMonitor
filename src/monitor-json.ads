--  Monitor.JSON - Safe, allocation-friendly JSON serialization helpers
--  Copyright (c) 2026 Florian Fischer
--  SPDX-License-Identifier: MIT

with Ada.Strings.Unbounded; use Ada.Strings.Unbounded;
with Interfaces;
with Monitor.Types; use Monitor.Types;

package Monitor.JSON is

   function Escape_String (S : String) return String;
   function Quote (S : String) return String;
   function Quote (U : Unbounded_String) return String;

   function Fmt_Float (Val : Float; Decimals : Natural := 2) return String;
   function Fmt_Double
     (Val      : Interfaces.IEEE_Float_64;
      Decimals : Natural := 2) return String;

   function Fmt_I64 (Val : Interfaces.Integer_64) return String;
   function Fmt_U64 (Val : Interfaces.Unsigned_64) return String;
   function Fmt_Int (Val : Integer) return String;
   function Fmt_Bool (Val : Boolean) return String;

   function Device_Meta_JSON (Meta : Device_Metadata) return String;
   function Poller_Stats_JSON (Stats : Poller_Stats) return String;
   function Live_Snapshot_JSON (Snap : Live_Snapshot) return Unbounded_String;
   function DB_Stats_JSON (Stats : DB_Stats) return String;

   function System_Status_JSON
     (Snap       : Live_Snapshot;
      DB         : DB_Stats;
      Inv_Int_Ms : Positive;
      KSEM_Int_Ms : Positive;
      DB_Path    : String;
      Retention_Days : Natural) return Unbounded_String;

end Monitor.JSON;
