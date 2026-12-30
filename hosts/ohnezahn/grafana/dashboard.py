"""Generate the provisioned Grafana dashboard from the rack metric names."""
from pathlib import Path
import json
import re
from collector import DEVICES

source = {"type":"prometheus","uid":"rack-prom"}
panels = []
def panel(title, kind, pos, expr, legend="", *, instant=False, defaults=None, overrides=None, options=None, description=""):
    panel = dict(id=len(panels)+1, title=title, description=description, type=kind, datasource=source,
                 gridPos=dict(zip(("x","y","w","h"),pos)),
                 targets=[dict(refId="A",datasource=source,editorMode="code",expr=expr,legendFormat=legend,
                               range=not instant,instant=instant,format="table" if kind=="table" else "time_series")],
                 fieldConfig=dict(defaults=defaults or {},overrides=overrides or []),options=options or {})
    panels.append(panel)
    return panel

def override(name, **properties):
    return {"matcher":{"id":"byName","options":name},
            "properties":[{"id":key,"value":value} for key,value in properties.items()]}

def color(value):
    return dict(mode="fixed",fixedColor=value)

def thresholds(*steps):
    return dict(mode="absolute",steps=[dict(value=n,color=c) for n,c in steps])

def stat(title,x,expr,fields,description):
    pos = (x,0,4 if x == 20 else 5,4)
    if title in ("Erreichbarkeit", "Internet"):
        pos = (0,13 if title=="Erreichbarkeit" else 18,5,5)
    panel(title,"stat",pos,expr,instant=True,description=description,
          defaults=dict(noValue="Fehlt",**fields),
          options=dict(reduceOptions=dict(values=False,calcs=["last"],fields=""),
                       orientation="horizontal",textMode="value",colorMode="value",graphMode="none",
                       justifyMode="center",wideLayout=True))

# Only show current readings while the exporter itself is healthy.
live = ' and on() (up{job="rack"} == 1)'
# Restrict historical graphs to today's inventory even on longer time ranges.
device_pattern = "|".join(re.escape(name).replace(r"\ ", " ") for name in DEVICES)
def active(metric, extra=""):
    return metric + "{device=~" + json.dumps(device_pattern) + extra + "}"

zones = 'rack_temperature_celsius{device="U7 Pro",sensor=~"Zone [0-4]"}'
hottest = 'max by (device) (' + zones + ')'
overview = (active("rack_temperature_celsius", ',device!="U7 Pro"') +
            ' or label_replace(' + hottest + ', "sensor", "Maximum", "device", "U7 Pro")')

colors = []
for i,(device,sensor,hue) in enumerate([("Ohnezahn","CPU","#56C9CF"),("Ohnezahn","GPU","#A58BFA"),("Beholder","CPU","#F4B657"),("Gateway","CPU","#8CCB65")]):
    key = device+" · "+sensor
    colors.append(override(key,color=color(hue)))
    stat(key,5*i,'rack_temperature_celsius{device="'+device+'",sensor="'+sensor+'"}'+live,
         dict(unit="celsius",decimals=1,color=dict(mode="thresholds"),
              thresholds=thresholds((None,hue),(75,"orange"),(85,"red"))),
         "Interner Sensor. Farbmarkierungen ab 75 und 85 °C dienen zur Orientierung. Keine Herstellergrenzwerte.")
stat("Erreichbarkeit",15,"avg("+active("rack_reachable")+") * 100"+live,
     dict(unit="percent",decimals=0,color=dict(mode="thresholds"),
          thresholds=thresholds((None,"orange"),(100,"green"))),
     "Anteil der erfolgreichen Prüfungen. Geräte ohne bekannte Adresse sind ausgenommen. Ohnezahn prüft die lokale LAN-Schnittstelle.")
stat("Internet",20,"rack_internet_up"+live,
     dict(mappings=[dict(type="value",options={"0":dict(text="Offline",color="orange",index=0),
                                               "1":dict(text="Online",color="green",index=1)})]),
     "Internetstatus laut UniFi OS. Fehlt die Antwort des Gateways, bleibt der Status unbekannt.")
graph = dict(legend=dict(displayMode="table",placement="right",showLegend=True,calcs=["lastNotNull","max"]),
             tooltip=dict(mode="multi",sort="desc"))
style = dict(drawStyle="line",lineInterpolation="linear",lineWidth=2,fillOpacity=8,gradientMode="opacity",
             showPoints="auto",spanNulls=False,pointSize=4,axisBorderShow=False)
colors.append(override("U7 Pro · Maximum",color=color("#F37D99")))
panel("Temperaturverlauf  ·  Gerätesensoren","timeseries",(0,4,24,9),overview,
      "{{device}} · {{sensor}}",defaults=dict(unit="celsius",decimals=1,custom=style,color=dict(mode="palette-classic")),
      overrides=colors,options=graph,
      description="Die Sensoren messen im Gerät. Für die Luft im Schrank wird ein separater Fühler benötigt. Lücken bedeuten fehlende Messungen.")
map_status=[dict(type="value",options={"-1":dict(text="Ungeprüft",color="text",index=0),
                                       "0":dict(text="Keine Antwort",color="orange",index=1),
                                       "1":dict(text="Erreichbar",color="green",index=2)})]
table=panel("Geräte im Heimnetz","table",(5,13,19,10),active("rack_device_status")+live,instant=True,
      defaults={"custom":{"align":"left","cellOptions":{"type":"auto"}}},
      overrides=[override("Status",mappings=map_status,**{"custom.cellOptions":{"type":"color-text"},"custom.width":130}),
                 override("Gerät",**{"custom.width":130}),override("Adresse",**{"custom.width":145})],
      options=dict(showHeader=True,cellHeight="sm",sortBy=[dict(displayName="Gerät",desc=False)]),
      description="Beholder über Tailscale, Apple TV über die AirPlay-Adresse. Die Spalte Temperatur zeigt die verfügbaren Sensoren oder den Grund für fehlende Werte.")
table["transformations"]=[{"id":"organize","options":{
    "excludeByName":{k:True for k in ("Time","__name__","instance","job")},
    "indexByName":dict(device=0,model=1,address=2,Value=3,temperature=4),
    "renameByName":dict(device="Gerät",model="Modell",address="Adresse",Value="Status",temperature="Temperatur")}}]
panel("Erreichbarkeit im Zeitverlauf","state-timeline",(0,29,24,8),active("rack_reachable")+" or rack_internet_up","{{device}}",
      defaults=dict(mappings=map_status,color=dict(mode="thresholds"),
                    thresholds=thresholds((None,"orange"),(1,"green")),custom=dict(fillOpacity=70,lineWidth=0,spanNulls=False)),
      options=dict(mergeValues=True,showValue="never",rowHeight=0.74,legend=dict(showLegend=False),tooltip=dict(mode="single")))
panel("Antwortzeit","timeseries",(0,37,16,8),active("rack_ping_seconds")+" * 1000","{{device}}",options=graph,
      defaults=dict(unit="ms",decimals=1,custom=style,min=0,color=dict(mode="palette-classic")))
panel("Laufzeit seit Neustart","bargauge",(16,37,8,8),active("rack_uptime_seconds")+live,"{{device}}",instant=True,
      defaults=dict(unit="s",min=0,color=color("#56C9CF")),options=dict(orientation="horizontal",displayMode="basic",
      reduceOptions=dict(values=False,calcs=["last"],fields="")))
# Append new panels to keep existing panel IDs stable.
stat("U7 Pro · Maximum",20,hottest+live,
     dict(unit="celsius",decimals=1,color=dict(mode="thresholds"),
          thresholds=thresholds((None,"#F37D99"),(75,"orange"),(85,"red"))),
     "Höchste aktuelle Temperatur der verfügbaren internen Zonen. Die Geräteliste zeigt die Anzahl der gültigen Werte.")
panel("U7 Pro · Interne Temperaturzonen","timeseries",(0,45,24,9),zones,
      "{{sensor}}",defaults=dict(unit="celsius",decimals=1,custom=style,color=dict(mode="palette-classic")),
      options=graph,description="Die Zonen 0 bis 4 werden alle 30 Sekunden per SSH ausgelesen. Fehlende Messungen bleiben leer.")
heat_fields = dict(
    noValue="Unbekannt", color=dict(mode="thresholds"),
    thresholds=thresholds((None,"#888888"),(0,"green"),(1,"red")),
    mappings=[dict(type="value", options={
        "-1":dict(text="Unbekannt",color="#888888",index=0),
        "0":dict(text="Keine Warnung",color="green",index=1),
        "1":dict(text="Überhitzung",color="red",index=2)})])
heat_note = ("UniFi meldet den Warnstatus für beide Switches und das Gateway. "
             "Keine Warnung bedeutet nur, dass UniFi keine Überhitzung meldet. "
             "Fehlende oder über zwei Minuten alte Angaben gelten als unbekannt. "
             "Der U7 Pro liefert Temperaturen, aber kein Warnsignal.")
heat = active("rack_overheating") + live
panel("UniFi · Überhitzung","stat",(0,23,9,6),heat,"{{device}}",instant=True,
      defaults=heat_fields,description=heat_note,
      options=dict(reduceOptions=dict(values=False,calcs=["last"],fields=""),
                   orientation="horizontal",textMode="value_and_name",colorMode="value",
                   graphMode="none",wideLayout=True,justifyMode="auto",text=dict(titleSize=15,valueSize=18)))
panel("Überhitzung im Zeitverlauf","state-timeline",(9,23,15,6),heat,"{{device}}",
      defaults=dict(**heat_fields,custom=dict(fillOpacity=75,lineWidth=0,spanNulls=False)),
      description=heat_note,
      options=dict(mergeValues=True,showValue="never",rowHeight=0.7,
                   legend=dict(showLegend=True,placement="bottom",displayMode="list"),tooltip=dict(mode="single")))
panels.sort(key=lambda p: (p["gridPos"]["y"],p["gridPos"]["x"]))
dashboard = dict(uid="serverschrank",title="Serverschrank",schemaVersion=41,version=1,editable=False,
                 tags=["Heimnetz","Temperatur"],timezone="browser",refresh="30s",time={"from":"now-3h","to":"now"},
                 timepicker=dict(refresh_intervals=["30s","1m","5m","15m"]),panels=panels)
Path(__file__).with_name("dashboards").joinpath("rack.json").write_text(json.dumps(dashboard,ensure_ascii=False,indent=2)+"\n")
