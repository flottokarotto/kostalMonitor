--  Monitor.Web_Server - Ada AWS HTTP server, REST API, and SPA static host
--  Copyright (c) 2026 Florian Fischer
--  SPDX-License-Identifier: MIT

with Monitor.Config;

package Monitor.Web_Server is

   procedure Start (Cfg : Monitor.Config.App_Config);
   procedure Stop;

end Monitor.Web_Server;
