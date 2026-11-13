# AGUATERA - Base de datos (Oracle Autonomous Database)

Plataforma de gestion para prestadoras de agua: usuarios, conexiones, nodos IoT
(LoRa), tarifas, comprobantes, pagos, planes de pago, mora, intimacion y corte,
pago online, egresos, notificaciones y auditoria.

**Contenido del modelo (estado: hasta el Paso 11M):** 57 tablas, 3 vistas,
16 funciones, 2 procedimientos, 65 triggers (33 de reglas, 31 de auditoria
automatica y 1 de auditoria de la base), 42 permisos y 3 roles. Los indices son 148
creados explicitamente, ademas de los que Oracle crea para claves primarias y UNIQUE.

## Archivos

| Archivo | Se ejecuta como | Contenido |
|---|---|---|
| `00_crear_usuario.sql` | ADMIN | Crea el usuario `AGUATERA` y sus privilegios |
| `01_esquema.sql` | AGUATERA | 57 tablas, 148 indices propios y las vistas `V_NOTIFICACION_RESUMEN`, `V_NODO_SEGUIMIENTO` y `V_AUDITORIA` |
| `02_programacion.sql` | AGUATERA | 10 funciones y 33 triggers de validacion (codigos ORA-20001 a ORA-20068) |
| `03_catalogos.sql` | AGUATERA | Datos de referencia (tipos, roles, permisos, planes, categorias de egreso, parametros con limites legales, proveedores de pago) |
| `04_caso_pytyvora.sql` | AGUATERA | Pytyvora, Plataforma, usuario del sistema, tarifa pendiente (base de 15 m3), tasa retributiva, calendario de feriados, plantillas y dispositivos de ejemplo |
| `05_comentarios.sql` | AGUATERA | Comentarios de las 57 tablas (base del diccionario de datos) |
| `06_auditoria.sql` | AGUATERA | Auditoria automatica: funciones, 31 triggers de cambios de datos (generados) y la auditoria de la base. **Va despues del 04** (necesita el usuario del sistema) |
| `07_comparar_instalacion.sql` | ADMIN | Compara dos esquemas para verificar una instalacion |
| `08_prueba_humo.sql` | AGUATERA | 89 pruebas de las reglas de la base; hace rollback al final |
| `generar_puml.py` | cualquiera | Genera los diagramas ER (`der/*.puml`) leyendo `01_esquema.sql` |
| `generar_auditoria.py` | cualquiera | Genera los triggers de auditoria leyendo `01_esquema.sql` (la lista de tablas auditadas esta dentro del programa) |
| `der/` | - | 14 diagramas ER (`.puml` y `.png`): el general, un mapa de dependencias entre grupos y 12 grupos de 2 a 8 tablas; ademas `RELACIONES.md`, que lista las 118 claves foraneas y los diagramas donde aparece cada una |
| `pasos_ejecutados/` | AGUATERA | Scripts de cada paso (11E-0 a 11M y 12B) con sus pruebas, tal como se ejecutaron sobre la base real |
| `cobertura_requerimientos_bd.md` | - | Analisis de la tesis frente a la base: que cubre y que falta |
| `analisis_ley1614_tasa_retributiva.md` | - | Analisis de la Ley 1614, el Decreto 18.880 y los reglamentos: tasa retributiva, plazos y otros hallazgos legales |
| `integracion_bancard_vpos.md` | - | Investigacion de la pasarela de pago Bancard vPOS: proceso, operaciones, reglas y como conectarla con Oracle |
| `AVANCE_Y_HOJA_DE_RUTA.md` | - | Decisiones tomadas, pasos hechos y pendientes |

Los archivos 01 a 06 incluyen todos los cambios de `pasos_ejecutados/`: no hay que
ejecutar esos scripts para instalar desde cero (sirven como historial y como prueba).
**Numeracion:** desde el Paso 12 el comparador es el `07` y la prueba de humo el `08`
(antes eran el `06` y el `07`); el `06` es ahora la auditoria.

## Instalacion desde cero

Conexion recomendada: servicio `_tp` (sin paralelismo).

```
sql /nolog
set cloudconfig /home/roma/oracle/wallet/Wallet_ORACLOUDATP.zip
connect admin@oracloudatp_tp
@00_crear_usuario.sql
connect aguatera@oracloudatp_tp
@01_esquema.sql
@02_programacion.sql
@03_catalogos.sql
@04_caso_pytyvora.sql
@05_comentarios.sql
@06_auditoria.sql
@08_prueba_humo.sql
```

Si un comando falla, 01 a 04 se detienen (`whenever sqlerror`). Corregir la causa
y volver a empezar con un esquema limpio. El `06` va despues del `04` porque la
auditoria necesita el usuario del sistema; si se instalara antes, el alta de los
datos iniciales fallaria.

## Verificar que el consolidado reproduce la base real

Los archivos 01 a 06 se actualizan a partir de los pasos ejecutados, y esta
comprobacion confirma que coinciden con la base real. La version de 47 tablas (hasta
el 11H) dio sin diferencias y 61 pruebas correctas. **Pendiente de repetir con la
version del Paso 11M (57 tablas).**

1. Como ADMIN, borrar el esquema de prueba anterior si existe:
   `drop user aguatera_prueba cascade;`
2. Crearlo de nuevo: copiar `00_crear_usuario.sql`, reemplazar `aguatera` por
   `aguatera_prueba` y ejecutarlo.
3. Conectarse como `aguatera_prueba` y ejecutar 01, 02, 03, 04, 05 y 06.
4. Conectarse como ADMIN y ejecutar `07_comparar_instalacion.sql`. Las consultas
   "solo en A" y "solo en B" deben dar "ninguna fila seleccionada", y los conteos
   deben coincidir (57 tablas, 65 triggers, 16 funciones, 2 procedimientos, 3 vistas).
   La consulta 13 cuenta tambien las filas de `TASA_RETRIBUTIVA` (10), `FERIADO` (18)
   y `PROVEEDOR_PAGO` (2).
5. Conectarse como `aguatera_prueba` y ejecutar `08_prueba_humo.sql`: debe dar
   89 correctas y 0 con fallo.
6. Borrar el esquema de prueba: `drop user aguatera_prueba cascade;`

## Diagramas ER

Los diagramas se generan leyendo `01_esquema.sql`, asi que no pueden quedar desactualizados: si
cambia el esquema, se vuelve a ejecutar el programa.

```
python3 generar_puml.py
sudo apt install plantuml graphviz
plantuml -tpng der/*.puml
```

* `der_00_general`: las 57 tablas agrupadas en 12 paquetes, con las relaciones entre ellas.
* `der_00_mapa_de_grupos`: de que grupo depende cada grupo y con cuantas relaciones. Sirve para leer el modelo de un vistazo.
* `der_01` a `der_12`: un grupo por diagrama, con todas las columnas. Cada diagrama dibuja las relaciones
  de sus tablas **en ambos sentidos** (las tablas de otros grupos aparecen en gris), de modo que ninguna
  relacion se pierde al partir el modelo. El programa comprueba esto y se detiene si falla.
* `EMPRESA` y `USUARIO` son el centro del modelo: casi todas las tablas llevan `ID_EMPRESA` e `ID_USUARIO`.
  Esas relaciones no se dibujan como lineas (saturarian cada diagrama) y figuran como columnas FK; estan listadas
  en `RELACIONES.md`.

Una tabla nueva debe sumarse a un grupo en la lista `GRUPOS` del programa; si falta, el programa avisa y se detiene.

## Notas

* La clave LoRa de `04_caso_pytyvora.sql` es de prueba. Las claves reales deben
  protegerse (ver pendientes de seguridad).
* La tarifa de Pytyvora queda `PENDIENTE_APROBACION` hasta contar con la resolucion
  del ERSSAN. La base de 15 m3 y los 20.000 Gs son datos de la entrevista; los 20.000 Gs
  no incluyen la tasa retributiva.
* La tasa retributiva se carga al 2 % para prestadoras con mas de 200 conexiones activas
  (Res. ERSSAN 3/2009). Pytyvora tiene menos, asi que hoy no la aplica. Hay que confirmar
  con el ERSSAN la vigencia del 2 % y si la tasa rige tambien por debajo de 200 conexiones.
* Los limites de los plazos siguen la Ley 1614: gracia de 15 a 60 dias (art. 54),
  mora de 92 a 365 dias (art. 54) y vencimiento de 10 a 30 dias (art. 35 g).
* Los triggers de auditoria (`TRG_AUDAPP_INMUTABLE`, `TRG_AUDDB_INMUTABLE`) solo se
  deshabilitan para limpiar datos de prueba; nunca en produccion. Con la auditoria automatica
  instalada, la limpieza de una prueba que confirma datos debe borrar tambien su auditoria
  (ver `pasos_ejecutados/11M_4_pruebas.sql`).
* Este paquete no incluye los procedimientos PL/SQL (recepcion de lecturas, emision,
  mora, corte, pagos, notificaciones, el simulador y los adaptadores de pago online) ni los
  scripts de respaldo.
* El estado que reporta el nodo (valvula, senal, bateria y firmware) es un conjunto minimo
  supuesto: hay que confirmarlo con el firmware. Las ordenes de cierre y apertura llevan un
  contador que asigna la base; el contador de los mensajes del nodo hacia la plataforma sigue
  en `LECTURA.CONTADOR_MENSAJE`.
* El saldo a favor no es una tabla: se calcula con `FN_SALDO_A_FAVOR`. Aplicarlo al
  siguiente comprobante lo hara el procedimiento de emision (Paso 13).
* Despues de un `ALTER TABLE` que agrega columnas, Oracle marca como invalidos los
  objetos que dependen de la tabla; se recompilan solos al usarse, o con
  `ALTER TRIGGER ... COMPILE` y `ALTER FUNCTION ... COMPILE`.
* **Plazos en dias habiles:** el plazo de la intimacion previa al corte se cuenta de lunes a viernes,
  sin los feriados de `FERIADO` (los sabados no cuentan). Si falta el calendario del ano de un plazo,
  `FN_FECHA_LIMITE` da error `ORA-20062` en lugar de calcular un plazo equivocado. Los feriados
  movibles de 2027 estan marcados como no confirmados.
* **Pago online:** cada prestadora elige su proveedor en `CONFIG_PAGO_EMPRESA`. La clave privada
  se guarda cifrada; donde vive la clave de cifrado se define en el Paso 13. El modelo se adaptara
  cuando llegue la guia 1.22 de Bancard. El simulador solo funciona en el ambiente de pruebas.
* **Auditoria:** quien hizo el cambio sale del usuario que informa la aplicacion (APEX informa el de la
  sesion); sin sesion se atribuye a `proceso_sistema`. Si cambia el esquema, hay que volver a ejecutar
  `generar_auditoria.py` y el script resultante.
* `PAGO.MEDIO_PAGO` admite hoy `EFECTIVO` y `PASARELA`; si se suman transferencia o QR por el
  sistema de pagos instantaneos del BCP, hay que extender esa lista.

* **Respaldos:** el Always Free no permite restaurar la base desde la consola. El respaldo es una exportacion
  del esquema a un bucket de Object Storage (`pasos_ejecutados/12B_1` a `12B_3`) y se prueba restaurandolo en un
  esquema aparte (`12B_4` a `12B_7`). Ese respaldo no incluye la aplicacion APEX ni los servicios REST, que se
  exportan aparte cuando existan. Nunca guardar el token de OCI en un archivo del paquete.
