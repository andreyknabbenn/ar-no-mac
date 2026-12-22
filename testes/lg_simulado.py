"""LG ThinQ de mentira, para testar sem um ar de verdade. Recusa o que o perfil não permite.
Uso: python3 testes/lg_simulado.py  (porta 8791; códigos: codigo-bom, codigo-sem-ar)"""
import json, re
from http.server import BaseHTTPRequestHandler, HTTPServer

def enum(*v): return {"type": "enum", "mode": ["r", "w"], "value": {"r": list(v), "w": list(v)}}
def faixa(a, b): return {"type": "range", "mode": ["w"], "value": {"w": {"min": a, "max": b, "step": 1}}}
LER, BOOL = {"type": "number", "mode": ["r"]}, {"type": "boolean", "mode": ["r", "w"], "value": {"r": [False, True], "w": [False, True]}}
def temp(u, frio, calor): return {"currentTemperature": LER, "targetTemperature": LER, "coolTargetTemperature": faixa(*frio),
                                  "heatTargetTemperature": faixa(*calor), "unit": u}
PERFIL = {
    "airConJobMode": {"currentJobMode": enum("COOL", "AIR_DRY", "FAN", "HEAT", "AIR_CLEAN")},
    "operation": {"airConOperationMode": enum("POWER_ON", "POWER_OFF")},
    "temperatureInUnits": [temp("F", (64, 86), (60, 86)), temp("C", (18, 30), (16, 30))],
    "airFlow": {"windStrength": enum("LOW", "MID", "HIGH", "AUTO")},
    "windDirection": {"rotateUpDown": BOOL, "rotateLeftRight": BOOL},
    "powerSave": {"powerSaveEnabled": BOOL},
}
estado = {"airConJobMode": {"currentJobMode": "COOL"}, "operation": {"airConOperationMode": "POWER_ON"},
          "temperatureInUnits": [{"currentTemperature": 77, "targetTemperature": 72, "unit": "F"},
                                 {"currentTemperature": 25, "targetTemperature": 22, "unit": "C"}],
          "airFlow": {"windStrength": "MID"}, "windDirection": {"rotateUpDown": False, "rotateLeftRight": False},
          "powerSave": {"powerSaveEnabled": False}}

class Erro(Exception): pass

def controlar(c):
    if len(c) != 1: raise Erro("1000", "um recurso por comando")
    (r, campos), = c.items()
    if estado["operation"]["airConOperationMode"] == "POWER_OFF" and r != "operation": raise Erro("2304", "desligado")
    if r == "temperatureInUnits":
        campos = dict(campos)
        u = campos.pop("unit")
        (k, v), = campos.items()
        esperado = {"COOL": "coolTargetTemperature", "HEAT": "heatTargetTemperature"}.get(estado["airConJobMode"]["currentJobMode"])
        if k != esperado: raise Erro("2305", f"{k} fora do modo")
        f = next(p for p in PERFIL[r] if p["unit"] == u)[k]["value"]["w"]
        if not f["min"] <= v <= f["max"]: raise Erro("1102", "fora da faixa")
        next(e for e in estado[r] if e["unit"] == u)["targetTemperature"] = v
        return
    for k, v in campos.items():
        if v not in PERFIL[r][k]["value"]["w"] or type(v) is not type(PERFIL[r][k]["value"]["w"][0]): raise Erro("1102", f"{r}.{k}={v}")
        estado[r][k] = v

class H(BaseHTTPRequestHandler):
    def log_message(self, *a): pass
    def tratar(self, corpo=None):
        try:
            for h in ("x-client-id", "x-api-key", "x-country"):
                if not self.headers[h]: raise Erro("1216", h)
            if self.headers["x-service-phase"] != "OP" or not re.fullmatch(r"[\w-]{22}", self.headers["x-message-id"] or ""): raise Erro("1104", "id")
            codigo = (self.headers["Authorization"] or "").removeprefix("Bearer ")
            if codigo not in ("codigo-bom", "codigo-sem-ar"): raise Erro("1218", "token")
            tv = {"deviceId": "tv", "deviceInfo": {"deviceType": "DEVICE_WASHER", "alias": "Lavadora"}}
            ar = {"deviceId": "ar1", "deviceInfo": {"deviceType": "DEVICE_AIR_CONDITIONER", "alias": "Sala", "modelName": "X"}}
            if self.path == "/devices": r = [tv, ar] if codigo == "codigo-bom" else [tv]
            elif self.path == "/devices/ar1/profile": r = {"property": PERFIL}
            elif self.path == "/devices/ar1/state": r = estado
            elif self.path == "/devices/ar1/control" and corpo is not None:
                if self.headers["x-conditional-control"] != "true": raise Erro("1216", "conditional")
                controlar(corpo); r = {}
            else: raise Erro("1205", self.path)
            status, o = 200, {"messageId": "x", "response": r}
        except Erro as e:
            status, o = 400, {"messageId": "x", "error": {"code": e.args[0], "message": e.args[1]}}
        print(self.command, self.path, json.dumps(corpo) if corpo else "", status, o.get("error", ""), flush=True)
        b = json.dumps(o).encode()
        self.send_response(status); self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(b))); self.end_headers(); self.wfile.write(b)
    def do_GET(self): self.tratar()
    def do_POST(self): self.tratar(json.loads(self.rfile.read(int(self.headers["Content-Length"]))))

HTTPServer(("127.0.0.1", 8791), H).serve_forever()
