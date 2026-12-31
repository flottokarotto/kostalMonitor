--  Monitor.Simulator - Built-in SunSpec Modbus TCP simulator for Kostal & KSEM
--  Copyright (c) 2026 Florian Fischer
--  SPDX-License-Identifier: MIT

package Monitor.Simulator is

   type Event_Disturbance is record
      Scenario       : Natural := 0;     --  0 = nominal, 1 .. 7 = active scenario
      DV_L1          : Float   := 0.0;   --  L1-N voltage delta (V)
      DV_L2          : Float   := 0.0;   --  L2-N voltage delta (V)
      DV_L3          : Float   := 0.0;   --  L3-N voltage delta (V)
      DFreq_Hz       : Float   := 0.0;   --  Grid frequency delta (Hz)
      DTemp_HS_C     : Float   := 0.0;   --  Inverter heatsink temperature delta (°C)
      DTemp_Cab_C    : Float   := 0.0;   --  Inverter cabinet temperature delta (°C)
      Inverter_Fault : Boolean := False; --  SunSpec Model 103 Op_State = 7
      Battery_Alarm  : Boolean := False; --  SunSpec Model 802 Evt1 /= 0
   end record;

   --  Returns the cyclic demo disturbance active at simulation time T (seconds).
   --  Remains completely nominal (Scenario = 0) for T < 15.0 s so startup and
   --  integration tests always observe clean nominal telemetry.
   function Evaluate_Event_Disturbance (T : Float) return Event_Disturbance;

   --  Starts simulated Kostal Plenticore (Models 1, 103, 124, 160, 802) and
   --  KSEM G2 (Models 1, 203) Modbus TCP servers on 127.0.0.1.
   procedure Start
     (Inv_Port  : Natural := 11502;
      Inv_Unit  : Natural := 71;
      KSEM_Port : Natural := 10502;
      KSEM_Unit : Natural := 1);

   --  Signals simulator tasks to stop and closes listening sockets.
   procedure Stop;

end Monitor.Simulator;
