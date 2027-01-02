--  Monitor.JSON - JSON serialization backed by flottokarotto/ada-json
--  Copyright (c) 2026 Florian Fischer
--  SPDX-License-Identifier: MIT

with Ada.Strings.Unbounded; use Ada.Strings.Unbounded;
with Ada_JSON;
with Interfaces;
with Monitor.Types;         use Monitor.Types;

package Monitor.JSON is

   procedure Set_Safe_Float
     (Obj      : Ada_JSON.JSON_Value;
      Name     : String;
      Val      : Float;
      Decimals : Natural := 2);

   procedure Set_Safe_Double
     (Obj      : Ada_JSON.JSON_Value;
      Name     : String;
      Val      : Interfaces.IEEE_Float_64;
      Decimals : Natural := 2);

   procedure Set_U64
     (Obj  : Ada_JSON.JSON_Value;
      Name : String;
      Val  : Interfaces.Unsigned_64);

   function Error_JSON (Message : String) return Unbounded_String;

   function Device_Meta_Object (Meta : Device_Metadata) return Ada_JSON.JSON_Value;
   function Poller_Stats_Object (Stats : Poller_Stats) return Ada_JSON.JSON_Value;
   function DB_Stats_Object (Stats : DB_Stats) return Ada_JSON.JSON_Value;

   function Live_Snapshot_JSON (Snap : Live_Snapshot) return Unbounded_String;

   --  WebSocket push message builders
   function WS_Live_JSON (Snap : Live_Snapshot) return Unbounded_String;

   function WS_Sample_JSON
     (Has_Inv  : Boolean;
      Inv      : Inverter_Sample;
      Has_KSEM : Boolean;
      KSEM     : KSEM_Sample;
      Derived  : Derived_Metrics) return Unbounded_String;

   function WS_Event_JSON (Ev : Event_Record) return Unbounded_String;

   function System_Status_JSON
     (Snap           : Live_Snapshot;
      DB             : DB_Stats;
      Inv_Int_Ms     : Positive;
      Inv_DB_Int_Ms  : Positive;
      Inv_Tau_Ms     : Natural;
      KSEM_Int_Ms    : Positive;
      KSEM_DB_Int_Ms : Positive;
      KSEM_Tau_Ms    : Natural;
      DB_Path        : String;
      Retention_Days : Natural;
      Max_Samples    : Natural;
      Max_Events     : Natural;
      Thresholds     : Event_Thresholds) return Unbounded_String;

   procedure Build_Health_JSON
     (Snap              : Live_Snapshot;
      DB_Health         : DB_Health_Status;
      Now_Mono_Ms       : Interfaces.Integer_64;
      Flush_Interval_Ms : Positive;
      Shutting_Down     : Boolean;
      Healthy           : out Boolean;
      Body_JSON         : out Unbounded_String);

end Monitor.JSON;
