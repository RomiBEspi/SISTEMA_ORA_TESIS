# Diseño e implementación de un sistema automatizado de medición de consumo, control de pagos y corte del servicio automatizado para aguaterías en la Ciudad de Luque, 2026.
Primeros pasos para el proyecto. 
Estructura general pensada: 
```bash
SISTEMA_ORA_TESIS/
├── documentacion/
│	├── config.tex
│       ├── main.tex                 	# El archivo raíz (el que compila todo)
│	├── tesis.bib                	# Bibliografía (BibTeX)
│	├── capitulos/               	# Carpeta exclusiva para el contenido de texto
│	│		├── 00_resumen.tex
│	│		├── 01_introduccion.tex
│	│		├── 02_marco_teorico.tex
│	│		├── 03_metodologia.tex
│	│		├── 04_resultados.tex
│	│		└── 05_conclusiones.tex
│	└── diagramas/                	 # fotos, diagramas y mapas conceptuales
│    		├── diagrama_flujo.pdf  
│    		└── foto_experimento.png
├── sistema/
└── README.md
```

## documentación 
Tengo pensado usar las herraientas: overleaf + LaTeX + TeXstudio + git/github, para poder tener versionado incluso la documentación.

## sistema
1. Hardware:
Raspberry Pi
Caudalimetro
Electrovalvula

2. Software:
Oracle DB
Oracle Apex
