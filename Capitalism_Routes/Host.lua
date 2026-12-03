-- Capitalism! route data: data only, loaded on demand by Capitalism! (RouteData.lua). A load-on-demand addon has its own private table,
-- so for the moment of the load Capitalism! hands over its own in Capitalism_RouteHost: the data files below then fill Capitalism!'s
-- FG.Data. Loaded any other way (no host), they fill a table of their own and nothing else happens.
local _, ns = ...
local host = Capitalism_RouteHost
if type(host) == "table" and type(host.Data) == "table" then ns.Data = host.Data end
