# Sistema automatizado de medición de consumo, control de pagos y corte del servicio para aguaterías

Tesis de grado de Ingeniería en Sistemas, Universidad de la Integración de las Américas (UNIDA).
**Autora:** Romina Magali Benítez Espínola · **Ciudad de Luque, Paraguay, 2026.**

Este repositorio reúne todo el trabajo de la tesis: el documento escrito, el sistema (base de datos, pasarela de pago y firmware del nodo de medición), los diagramas, las normas consultadas y las evidencias. Este archivo es el punto de entrada; cada carpeta importante tiene su propio `README.md` con el detalle.

## Qué es el sistema

Una plataforma para prestadoras de agua potable de comunidades pequeñas (caso de estudio: la prestadora **Pytyvora**). Resuelve cuatro problemas de la gestión manual:

1. **Medición:** un nodo en el domicilio del usuario mide el consumo con un caudalímetro y lo envía por radio (LoRa) a una pasarela local.
2. **Facturación y cobro:** la plataforma emite el comprobante mensual según la tarifa vigente y registra pagos en efectivo o en línea (Bancard vPOS).
3. **Mora y corte:** detecta la morosidad, aplica la intimación previa que exige la normativa y ordena el corte o la reactivación con una electroválvula.
4. **Control y trazabilidad:** notificaciones por correo y WhatsApp, reportes para el ente regulador (ERSSAN) y auditoría automática de los cambios.

## Arquitectura

```
Caudalímetro + electroválvula
        │ pulsos / señal de control
Heltec WiFi LoRa 32 V3 (ESP32-S3 + SX1262)      ← nodo en el domicilio
        │ LoRa 915 MHz, mensajes cifrados con contador
Raspberry Pi 5 (8 GB) + receptor LoRa           ← pasarela local
        │ HTTPS 443, OAuth2 (servicios REST de ORDS)
Oracle Autonomous Database (Free Tier)          ← nube
   · Esquema AGUATERA: tablas, paquetes PL/SQL, vistas, jobs
   · Esquema AGUA_SECRETOS: claves cifradas (PKG_SECRETO)
   · Oracle APEX (aplicación web) + ORDS (servicios REST)
        │ HTTPS
Bancard vPOS (pago en línea)  ·  Correo y WhatsApp (notificaciones)
```

Los diagramas de arquitectura lógica, física y de seguridad están en [`Documentacion/Diagramas/arquitectura/`](Documentacion/Diagramas/arquitectura/).

## Estructura del repositorio

```
SISTEMA_ORA_TESIS/
├── README.md                      Este archivo
├── Sistema/                       El sistema desarrollado
│   ├── BD/                        Base de datos Oracle: scripts de instalación, pruebas y diccionario
│   ├── Bancard/                   Documentación de la pasarela de pago (guía de integración y reglamento)
│   └── hardware/lora-heltec/      Firmware del nodo (PlatformIO, Heltec WiFi LoRa 32 V3)
├── Documentacion/                 Tesis y manuales en LaTeX
│   ├── main.tex                   Raíz que compila la tesis completa
│   ├── Capitulos/                 Un archivo .tex por capítulo
│   ├── Manuales/                  Manual técnico, de usuario y de operación y mantenimiento
│   ├── Diagramas/                 Fuentes PlantUML (.puml) y sus exportaciones (.pdf, .png)
│   ├── Evidencias/                Consentimientos informados, entrevistas y encuesta
│   ├── Observaciones/             Evaluaciones de la mesa examinadora
│   ├── Img/ y Logos_UNIDA/        Imágenes y logos usados en el documento
│   └── tesis.bib                  Bibliografía (APA 7)
├── Anteproyecto/                  Anteproyecto aprobado y guía de normas APA
├── Leyes_Normativas/              Leyes, decretos y reglamentos citados (Ley 1614, ERSSAN, etc.)
├── Presupuesto/                   Presupuesto del proyecto (Excel y ODS)
├── cronograma.ods                 Cronograma de actividades
└── 2021100366_benitez_espinola_romina_magali.pdf   Versión PDF de la tesis
```

| Carpeta | Contenido | Más información |
|---|---|---|
| [`Sistema/BD/`](Sistema/BD/) | Scripts 00 a 19, instaladores, pruebas, migraciones y diagramas ER | [`Sistema/BD/README.md`](Sistema/BD/README.md) |
| [`Sistema/BD/despues_de_instalar/`](Sistema/BD/despues_de_instalar/) | Puesta en marcha, migraciones y pruebas posteriores a la instalación | [`README.md`](Sistema/BD/despues_de_instalar/README.md) |
| [`Sistema/hardware/lora-heltec/`](Sistema/hardware/lora-heltec/) | Prototipo de radio del nodo (inicialización del SX1262 y envío de prueba) | `platformio.ini`, `src/main.cpp` |
| [`Documentacion/Manuales/`](Documentacion/Manuales/) | Tres manuales independientes, cada uno con su `main_*.tex` | Ver "Compilar la documentación" |
| [`Documentacion/Diagramas/`](Documentacion/Diagramas/) | Casos de uso, actividades, secuencia, clases, componentes, despliegue, DER y cronograma | Ver "Diagramas" |
| [`Presupuesto/`](Presupuesto/) | Presupuesto del proyecto | `Presupuesto_proyecto.xlsx` |

## Inicio rápido: instalar la base de datos

Requisitos: una Oracle Autonomous Database (Free Tier sirve), el wallet de conexión y SQLcl. En Linux Mint:

```bash
git clone https://github.com/RomiBEspi/SISTEMA_ORA_TESIS.git
cd SISTEMA_ORA_TESIS/Sistema/BD
```

1. Editar `00_crear_usuario.sql` y reemplazar `CAMBIAR_POR_TU_CLAVE` por una clave propia (no subirla nunca al repositorio).
2. Conectarse como `ADMIN` y ejecutar los scripts en el orden indicado en [`Sistema/BD/README.md`](Sistema/BD/README.md), sección "Instalación desde cero". Los instaladores `instalar_aguatera.sql` (núcleo) e `instalar_bancard.sql` (pago en línea) ejecutan ese orden y terminan con una verificación del estado.
3. Para probar sin tocar datos reales, instalar primero en un esquema aparte (`AGUATERA_PRUEBA`) y compararlo con `07_comparar_instalacion.sql`.

El detalle de cada script, las pruebas (más de 450) y la verificación de la instalación están en el README de `Sistema/BD/`.

## Compilar la documentación

La tesis y los manuales se escriben en LaTeX (TeX Live con `biber`). En Linux Mint:

```bash
sudo apt install texlive-full biber
cd Documentacion
pdflatex main.tex && biber main && makeglossaries main && pdflatex main.tex && pdflatex main.tex
```

Cada manual se compila de la misma forma desde su carpeta (`Documentacion/Manuales/manual_tecnico/main_tecnico.tex`, `manual_de_usuario/main_usuario.tex` y `documento_operacion_mantenimiento/main_mantenimiento.tex`).

## Diagramas

Los diagramas están escritos en PlantUML. Los `.puml` son la fuente y los `.pdf` o `.png` las exportaciones. Para regenerarlos:

```bash
sudo apt install plantuml graphviz
plantuml -tpdf Documentacion/Diagramas/*/*.puml
```

Los diagramas entidad-relación (14 diagramas y la lista de las 118 claves foráneas en `RELACIONES.md`) están en [`Documentacion/Diagramas/DER/`](Documentacion/Diagramas/DER/).

## Seguridad y datos personales

* **Ninguna clave, token ni llave privada se guarda en el repositorio.** Los scripts piden las claves por la terminal (sin mostrarlas) y las claves de Bancard se guardan cifradas en la base, en un esquema separado (`AGUA_SECRETOS`) cuya función de descifrado solo puede invocar el paquete del adaptador de pago.
* Los servicios REST usan OAuth2: un cliente por pasarela, que solo puede operar sobre su propia prestadora.
* Las claves LoRa y los datos que aparecen en `04_caso_pytyvora.sql` son de prueba.
* El tratamiento de datos personales de las personas usuarias sigue la Ley N.º 4868/2013 y las pautas de la Ley N.º 7593/2025. Los consentimientos informados del caso de estudio están en `Documentacion/Evidencias/`.

## Estado del proyecto

* Base de datos: **57 tablas, 16 vistas, 17 paquetes PL/SQL (más `PKG_SECRETO`), 65 triggers y 43 permisos**, verificados en un esquema de prueba y en la base real.
* Pago en línea con Bancard vPOS: adaptador, confirmación y proceso diario implementados y probados con Bancard simulado; las claves reales se cargan desde la terminal.
* Nodo de medición: prototipo de radio (`Sistema/hardware/lora-heltec`); la integración completa con el caudalímetro y la electroválvula no está en el repositorio todavía.

## Autoría

Romina Magali Benítez Espínola · Trabajo académico de la UNIDA.
