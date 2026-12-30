--  Monitor.WS - Native Ada AWS RFC-6455 WebSocket push handler
--  Copyright (c) 2026 Florian Fischer
--  SPDX-License-Identifier: MIT

with AWS.Net;
with AWS.Net.WebSocket;
with AWS.Status;

package Monitor.WS is

   type Monitor_Socket is new AWS.Net.WebSocket.Object with null record;

   function Create
     (Socket  : AWS.Net.Socket_Access;
      Request : AWS.Status.Data) return AWS.Net.WebSocket.Object'Class;

   overriding procedure On_Open
     (Socket  : in out Monitor_Socket;
      Message : String);

   overriding procedure On_Close
     (Socket  : in out Monitor_Socket;
      Message : String);

   procedure Start_Broadcaster;
   procedure Stop_Broadcaster;

end Monitor.WS;
