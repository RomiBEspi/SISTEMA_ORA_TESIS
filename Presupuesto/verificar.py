import subprocess, shutil
from openpyxl import load_workbook

ARCHIVO = "Presupuesto_IngSistemas.xlsx"

shutil.rmtree("recalc", ignore_errors=True)
subprocess.run(["libreoffice", "--headless", "--convert-to", "xlsx",
                "--outdir", "recalc", ARCHIVO], check=True,
               stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)

ws = load_workbook(f"recalc/{ARCHIVO}", data_only=True)["Resumen"]
print(f"{'Concepto':<22}{'Monto (Gs.)':>18}")
for fila in range(11, 18):
    print(f"{ws[f'A{fila}'].value:<22}{ws[f'B{fila}'].value:>18,.0f}")
print("\nIngreso proyectado:", f"{ws['B26'].value:,.0f}")
print("Relación B/C:", round(ws["B28"].value, 2), "| ROI:", round(ws["B29"].value, 2))
