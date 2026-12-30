let
  # Use IPv4 for LAN checks. Bonjour can resolve to a disallowed link-local address.
  lanHost = "10.10.10.175";
  internalHost = "ohnezahn.internal";
  bonjourHost = "ohnezahn.local";
  tailnetHost = "grafana.diplodocus-barley.ts.net";
  viewerPort = 3030;
in
{
  inherit
    lanHost
    internalHost
    bonjourHost
    tailnetHost
    viewerPort
    ;
  backendPort = 13030;
  lanUrl = "http://${lanHost}:${toString viewerPort}";
  internalUrl = "http://${internalHost}:${toString viewerPort}";
  tailnetUrl = "https://${tailnetHost}";
  rootUrl = "http://${bonjourHost}:${toString viewerPort}/";
}
