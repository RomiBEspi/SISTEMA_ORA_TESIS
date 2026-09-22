# Diseño e implementación de un sistema automatizado de medición de consumo, control de pagos y corte del servicio automatizado para aguaterías en la Ciudad de Luque, 2026.

## documentación 
Overleaf + LaTeX + TeXstudio + git/github, para poder tener versionado la documentación.
 
Estructura general pensada: 
```bash
SISTEMA_ORA_TESIS/
├── documentacion/
│	├── config.tex
│	├── main.tex                 	# El archivo raíz (el que compila todo)
│	├── tesis.bib                	# Bibliografía (BibTeX)
│	├── acronimos.tex		# Acronimos, abreviaturas
│	├── capitulos/			# Carpeta exclusiva para el contenido de texto
│	│		├── 00_portada.tex
│	│		├── 01_caratula.tex
│	│		├── 02_dedicatoria_agradecimientos.tex
│	│		├── 03_resumen.tex
│	│		├── 04_introducción.tex
│	│		├── 05_problema.tex				# Capitulo 1
│	│		├── 06_marco_teorico.tex			# Capitulo 2
│	│		├── 07_marco_metodologico.tex			# Capitulo 3
│	│		├── 08_modelado_del_sistema.tex			# Capitulo 4
│	│		├── 09_resultados.tex				# Capitulo 5
│	│		└── 10_conclusiones_recomendaciones.tex		# Capitulo 6
│	├── Logos_UNIDA/
│	└── diagramas/                	 # fotos, diagramas y mapas conceptuales
│    		├── diagrama_flujo.pdf  
│    		└── foto_experimento.png
├── sistema/
└── README.md
```


## sistema
1. Hardware:
Raspberry Pi
Heltec ESP32 LoRa32 V3
Caudalimetro
Electrovalvula

2. Software:
Oracle Free Tier: DB + Apex
Arduino IDE (placas programables)
