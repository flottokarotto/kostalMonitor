--  Monitor.Simulator - Built-in SunSpec Modbus TCP simulator for Kostal & KSEM
--  Copyright (c) 2026 Florian Fischer
--  SPDX-License-Identifier: MIT

package Monitor.Simulator is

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
