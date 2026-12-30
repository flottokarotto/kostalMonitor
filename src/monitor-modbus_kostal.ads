--  Monitor.Modbus_Kostal - High-resolution Kostal SunSpec Modbus TCP poller
--  Copyright (c) 2026 Florian Fischer
--  SPDX-License-Identifier: MIT

with Ada_Modbus;
with Monitor.Types; use Monitor.Types;

package Monitor.Modbus_Kostal is

   type Discovery_Info is record
      Inv_Addr      : Ada_Modbus.Register_Address := 0;
      Inv_Model_Id  : Natural := 0;
      Inv_Len       : Natural := 0;
      Storage_Addr  : Ada_Modbus.Register_Address := 0;
      MPPT_Addr     : Ada_Modbus.Register_Address := 0;
      MPPT_Len      : Natural := 0;
      MPPT_Modules  : Natural := 0;
      Battery_Addr  : Ada_Modbus.Register_Address := 0;
      Meta          : Device_Metadata;
   end record;

   --  Run one discovery + poll session for unit testing or standalone use
   task type Poller_Task
     (Host_Access    : access constant String;
      Port           : Natural;
      Unit_Id        : Natural;
      Interval_Ms    : Positive;
      DB_Interval_Ms : Positive;
      Filter_Tau_Ms  : Natural)
   is
      entry Start
        (Thresholds   : Event_Thresholds;
         Monitor_Grid : Boolean);
   end Poller_Task;

   --  Filter physically impossible standby/OFF firmware glitches (e.g. |Q| >> |S|)
   procedure Sanitize_Sample (Sample : in out Inverter_Sample);

   --  Direct synchronous helpers (reused by integration tests)
   procedure Run_Poll_Once_Test
     (Host        : String;
      Port        : Natural;
      Unit_Id     : Natural;
      Info        : out Discovery_Info;
      Sample      : out Inverter_Sample;
      OK          : out Boolean;
      Error_Msg   : out Ada_Modbus.Status);

end Monitor.Modbus_Kostal;
