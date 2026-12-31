--  Monitor.Modbus_KSEM - High-resolution KSEM SunSpec Modbus TCP poller
--  Copyright (c) 2026 Florian Fischer
--  SPDX-License-Identifier: MIT

with Ada_Modbus;
with Monitor.Types; use Monitor.Types;

package Monitor.Modbus_KSEM is

   type Discovery_Info is record
      Meter_Addr     : Ada_Modbus.Register_Address := 0;
      Meter_Model_Id : Natural := 0;
      Meter_Len      : Natural := 0;
      Meta           : Device_Metadata;
   end record;

   task type Poller_Task
     (Host_Access    : access constant String;
      Port           : Natural;
      Unit_Id        : Natural;
      Interval_Ms    : Positive;
      DB_Interval_Ms : Positive;
      Filter_Tau_Ms  : Natural)
   is
      entry Start (Thresholds : Event_Thresholds);
   end Poller_Task;

   procedure Run_Poll_Once_Test
     (Host      : String;
      Port      : Natural;
      Unit_Id   : Natural;
      Info      : out Discovery_Info;
      Sample    : out KSEM_Sample;
      OK        : out Boolean;
      Error_Msg : out Ada_Modbus.Status);

end Monitor.Modbus_KSEM;
