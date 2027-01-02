--  Monitor.WS - RFC-6455 WebSocket push implementation using AWS
--  Copyright (c) 2026 Florian Fischer
--  SPDX-License-Identifier: MIT

with Ada.Exceptions;
with Ada.Strings.Unbounded; use Ada.Strings.Unbounded;
with Ada.Text_IO;
with AWS.Messages;
with AWS.Net.WebSocket.Handshake_Error;
with AWS.Net.WebSocket.Registry;
with AWS.Net.WebSocket.Registry.Control;
with Interfaces;

with Monitor.Auth;
with Monitor.JSON;
with Monitor.State;
with Monitor.Types;

package body Monitor.WS is

   task type Broadcaster_Task is
      entry Start;
      entry Stop;
   end Broadcaster_Task;

   type Broadcaster_Access is access Broadcaster_Task;

   Worker    : Broadcaster_Access := null;
   WS_Target : constant AWS.Net.WebSocket.Registry.Recipient :=
     AWS.Net.WebSocket.Registry.Create (URI => "/ws");

   ------------
   -- Create --
   ------------

   function Create
     (Socket  : AWS.Net.Socket_Access;
      Request : AWS.Status.Data) return AWS.Net.WebSocket.Object'Class
   is
   begin
      if not Monitor.Auth.Is_Request_Authorized (Request) then
         return AWS.Net.WebSocket.Handshake_Error.Create
           (Status_Code   => AWS.Messages.S401,
            Reason_Phrase => "Unauthorized");
      end if;
      return Monitor_Socket'
        (AWS.Net.WebSocket.Object (AWS.Net.WebSocket.Create (Socket, Request))
         with null record);
   end Create;

   -------------
   -- On_Open --
   -------------

   overriding procedure On_Open
     (Socket  : in out Monitor_Socket;
      Message : String)
   is
      pragma Unreferenced (Message);
   begin
      AWS.Net.WebSocket.Send
        (AWS.Net.WebSocket.Object (Socket),
         Monitor.JSON.WS_Live_JSON (Monitor.State.Live_State.Get_Snapshot));
   exception
      when E : others =>
         Ada.Text_IO.Put_Line
           (Ada.Text_IO.Standard_Error,
            "[ws] On_Open send error: " & Ada.Exceptions.Exception_Message (E));
   end On_Open;

   --------------
   -- On_Close --
   --------------

   overriding procedure On_Close
     (Socket  : in out Monitor_Socket;
      Message : String)
   is
      pragma Unreferenced (Socket, Message);
   begin
      null;
   end On_Close;

   ----------------------
   -- Broadcaster_Task --
   ----------------------

   task body Broadcaster_Task is
      Heartbeat_Ticks : constant Natural := 12;  --  12 x 250 ms = 3.0 s

      Last_Live_Seq    : Interfaces.Unsigned_64 := 0;
      Last_Inv_Seq     : Interfaces.Unsigned_64 := 0;
      Last_KSEM_Seq    : Interfaces.Unsigned_64 := 0;
      Ticks_Since_Send : Natural := 0;
      Stopped          : Boolean := False;

      Live_Changed    : Boolean;
      Snap            : Monitor.Types.Live_Snapshot;
      Has_Inv_Sample  : Boolean;
      Inv_S           : Monitor.Types.Inverter_Sample;
      Has_KSEM_Sample : Boolean;
      KSEM_S          : Monitor.Types.KSEM_Sample;
      Events          : Monitor.Types.Event_Record_Array
                          (1 .. Monitor.State.WS_Event_Queue_Capacity);
      Ev_Count        : Natural;

      procedure Broadcast (Msg : Unbounded_String) is
      begin
         --  Use synchronous Send_To_Recipients with bounded timeout instead of
         --  AWS 25.2.0's Asynchronous => True queue, whose Message_Sender task can
         --  die with CONSTRAINT_ERROR on abrupt client disconnect.
         AWS.Net.WebSocket.Registry.Send
           (To           => WS_Target,
            Message      => Msg,
            Timeout      => 1.5,
            Asynchronous => False);
      exception
         when E : others =>
            Ada.Text_IO.Put_Line
              (Ada.Text_IO.Standard_Error,
               "[ws] send error: " & Ada.Exceptions.Exception_Message (E));
      end Broadcast;
   begin
      accept Start;

      while not Stopped loop
         select
            accept Stop do
               Stopped := True;
            end Stop;
         or
            delay 0.25;
         end select;

         exit when Stopped;

         begin
            Monitor.State.Live_State.Poll_WS_Updates
              (Last_Live_Seq   => Last_Live_Seq,
               Last_Inv_Seq    => Last_Inv_Seq,
               Last_KSEM_Seq   => Last_KSEM_Seq,
               Live_Changed    => Live_Changed,
               Snap            => Snap,
               Has_Inv_Sample  => Has_Inv_Sample,
               Inv_S           => Inv_S,
               Has_KSEM_Sample => Has_KSEM_Sample,
               KSEM_S          => KSEM_S,
               Events          => Events,
               Ev_Count        => Ev_Count);

            if Live_Changed then
               Ticks_Since_Send := 0;
               Broadcast (Monitor.JSON.WS_Live_JSON (Snap));
            else
               Ticks_Since_Send := Ticks_Since_Send + 1;
               if Ticks_Since_Send >= Heartbeat_Ticks then
                  Ticks_Since_Send := 0;
                  Broadcast
                    (Monitor.JSON.WS_Live_JSON
                       (Monitor.State.Live_State.Get_Snapshot));
               end if;
            end if;

            if Has_Inv_Sample or else Has_KSEM_Sample then
               declare
                  Eff_Inv  : constant Monitor.Types.Inverter_Sample :=
                    (if Has_Inv_Sample then Inv_S else Snap.Inverter);
                  Eff_KSEM : constant Monitor.Types.KSEM_Sample :=
                    (if Has_KSEM_Sample then KSEM_S else Snap.KSEM);
                  Der      : constant Monitor.Types.Derived_Metrics :=
                    Monitor.Types.Compute_Derived (Eff_Inv, Eff_KSEM);
               begin
                  Broadcast
                    (Monitor.JSON.WS_Sample_JSON
                       (Has_Inv  => Has_Inv_Sample,
                        Inv      => Inv_S,
                        Has_KSEM => Has_KSEM_Sample,
                        KSEM     => KSEM_S,
                        Derived  => Der));
               end;
            end if;

            for I in 1 .. Ev_Count loop
               Broadcast (Monitor.JSON.WS_Event_JSON (Events (I)));
            end loop;
         exception
            when E : others =>
               Ada.Text_IO.Put_Line
                 (Ada.Text_IO.Standard_Error,
                  "[ws] broadcast error: " & Ada.Exceptions.Exception_Message (E));
         end;
      end loop;
   end Broadcaster_Task;

   -----------------------
   -- Start_Broadcaster --
   -----------------------

   procedure Start_Broadcaster is
   begin
      AWS.Net.WebSocket.Registry.Control.Start;
      AWS.Net.WebSocket.Registry.Register ("/ws", Create'Access);
      Worker := new Broadcaster_Task;
      Worker.Start;
   end Start_Broadcaster;

   ----------------------
   -- Stop_Broadcaster --
   ----------------------

   procedure Stop_Broadcaster is
   begin
      if Worker /= null then
         Worker.Stop;
         Worker := null;
      end if;
   end Stop_Broadcaster;

end Monitor.WS;
