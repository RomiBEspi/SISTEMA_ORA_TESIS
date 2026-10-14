from openpyxl import load_workbook

ARCHIVO = "presupuesto_trabajo.xlsx"
NOMBRE_PROYECTO = ("Sistema automatizado de medición de consumo, control de pagos "
                   "y corte del servicio para aguaterías – Luque, 2026")
PERIODO = "Año 2026 (12 meses)"

wb = load_workbook(ARCHIVO)

# ---------- 1) RESUMEN: datos generales ----------
res = wb["Resumen"]
res["B5"] = NOMBRE_PROYECTO
res["B6"] = PERIODO

# Las demás hojas tienen su propio campo de nombre/periodo (vacío): lo vinculamos a Resumen
wb["Precios"]["B5"]         = "=Resumen!B5"
wb["Impacto"]["B5"]         = "=Resumen!B5"
wb["Impacto"]["B6"]         = "=Resumen!B6"
wb["Costo-Beneficio"]["B5"] = "=Resumen!B5"
wb["Costo-Beneficio"]["B6"] = "=Resumen!B6"

# ---------- 2) HARDWARE: prototipo (1 gateway + 2 nodos) ----------
hw = wb["Hardware"]
EST = "ESTIMADO – cotizar"
LINK_RPI = hw["I6"].value      # conservamos tus links reales
LINK_HEL = hw["I7"].value

# (Categoría, Descripción, Especificación mínima, Cant, Unidad, Costo unit., Fuente, Observaciones)
items = [
 ("Equipos informáticos", "Computadora portátil (desarrollo)",
  "HP i5, 16 GB RAM, 256 GB SSD + 500 GB HDD", 1, "unidad", 5500000, None,
  "Equipo de desarrollo. Confirmar con tutora si se valoriza o va en 0."),
 ("Equipos IoT", "Raspberry Pi 5 (pasarela local)",
  "Raspberry Pi 5, 8 GB RAM, Ethernet Gigabit, GPIO 40 pines", 1, "kit", 1848240, LINK_RPI,
  "COTIZADO. Verificar variante de 8 GB y qué incluye el kit."),
 ("Equipos IoT", "Heltec WiFi LoRa 32 V3",
  "ESP32-S3 + SX1262, 863–928 MHz, OLED, USB-C", 3, "unidad", 320000, LINK_HEL,
  "COTIZADO. 1 receptor (USB a la Raspberry) + 2 nodos de medición."),
 ("Sensores", "Caudalímetro de efecto Hall",
  "Rosca 1/2\", rango aprox. 1–30 L/min, salida por pulsos", 2, "unidad", 45000, None,
  EST + ". No es medidor homologado (ver factibilidad legal)."),
 ("Actuadores", "Electroválvula solenoide",
  "12 V, 1/2\", normalmente cerrada, apta para agua", 2, "unidad", 70000, None, EST),
 ("Actuadores", "Módulo relé",
  "1 canal, 5 V, optoacoplado", 2, "unidad", 15000, None, EST),
 ("Energía", "Fuente para Raspberry Pi 5",
  "USB-C 5 V / 5 A (27 W)", 1, "unidad", 130000, None,
  EST + ". Quitar si el kit ya la incluye."),
 ("Energía", "Fuente 12 V para nodo",
  "12 V, 2 A, alimenta electroválvula y placa", 2, "unidad", 45000, None, EST),
 ("Refrigeración", "Disipador / ventilador para Raspberry Pi 5",
  "Active cooler compatible con Pi 5", 1, "unidad", 50000, None,
  EST + ". Mitiga riesgo R07 (calor). Quitar si el kit lo incluye."),
 ("Almacenamiento", "Tarjeta microSD",
  "64 GB, clase A2", 1, "unidad", 70000, None, EST),
 ("Protección", "Gabinete estanco IP65",
  "Caja plástica IP65 para el nodo (IEC 60529)", 2, "unidad", 60000, None,
  EST + ". Mitiga riesgos R07 y R11."),
 ("Conexiones", "Kit de cableado y electrónica auxiliar",
  "Jumpers, borneras, protoboard, conversor reductor 12→5 V", 1, "lote", 100000, None, EST),
 ("Energía", "UPS pequeña para la Raspberry Pi",
  "600 VA aprox.", 1, "unidad", 250000, None,
  EST + ". Mitiga riesgo R07 (fuente con respaldo)."),
 ("Plomería", "Adaptadores y accesorios de cañería",
  "Roscas, niples, cinta teflón, tramo de caño", 1, "lote", 60000, None, EST),
]
assert len(items) == 14   # filas 5 a 18 del template

for i, (cat, desc, spec, cant, uni, costo, fuente, obs) in enumerate(items):
    r = 5 + i
    hw[f"B{r}"] = cat
    hw[f"C{r}"] = desc
    hw[f"D{r}"] = spec
    hw[f"E{r}"] = cant
    hw[f"F{r}"] = uni
    hw[f"G{r}"] = costo
    hw[f"I{r}"] = fuente
    hw[f"J{r}"] = obs
    # H (costo total) NO se toca: conserva la fórmula =E*G del template

wb.save(ARCHIVO)
print("Listo. Hardware y datos generales actualizados.")
