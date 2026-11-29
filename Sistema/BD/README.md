# AGUATERA - Base de datos (Oracle Autonomous Database)

Plataforma de gestion para prestadoras de agua: usuarios, conexiones, nodos IoT
(LoRa), tarifas, comprobantes, pagos, planes de pago, mora, intimacion y corte,
pago online, egresos, notificaciones y auditoria.

**Contenido del modelo:** 57 tablas, 16 vistas (7 de la base y de reportes y 9 de la aplicacion, `V_APP_*`),
17 paquetes en el esquema `AGUATERA` (mas `PKG_SECRETO`, en `AGUA_SECRETOS`), 16 funciones, 2 procedimientos,
65 triggers (33 de reglas, 31 de auditoria automatica y 1 de auditoria de la base), 43 permisos y 3 roles. Los indices
son 266 en total, 150 creados explicitamente, ademas de los que Oracle crea para claves primarias y UNIQUE.

Esta carpeta forma parte del repositorio de la tesis (ver el [`README.md` de la raiz](../../README.md)). Enlaces utiles:

* Presupuesto del proyecto (Excel): [`Presupuesto/Presupuesto_proyecto.xlsx`](../../Presupuesto/Presupuesto_proyecto.xlsx)
* Manuales (tecnico, de usuario y de operacion y mantenimiento): [`Documentacion/Manuales/`](../../Documentacion/Manuales/)

## Arquitectura

```
Pasarela local (Raspberry Pi 5) --HTTPS/OAuth2--> ORDS (servicios REST) --> Esquema AGUATERA (Oracle ATP)
Aplicacion web (Oracle APEX) ---------------------------------------------> Esquema AGUATERA
Bancard vPOS <--redireccion / confirmacion POST--> ORDS + PKG_VPOS_* ---> Esquema AGUATERA
Esquema AGUA_SECRETOS (llave maestra y PKG_SECRETO) <-- DESCIFRAR solo desde PKG_VPOS_ADAPTADOR
```

* **`AGUATERA`:** tablas, vistas, paquetes, triggers y el job diario (`DBMS_SCHEDULER`, 02:00 hora de Asuncion).
* **`AGUA_SECRETOS`:** guarda la llave maestra y el paquete que cifra y descifra las claves de Bancard. Es un esquema aparte para que
  ninguna otra pieza pueda leer una clave.
* **ORDS:** `POST /v1/lecturas` y `POST /v1/ordenes/tomar` (pasarela local, con OAuth2) y `POST /vpos/confirmar/:id_config` (confirmacion de Bancard).
* **Vistas `V_APP_*`:** lo unico que lee la aplicacion; los cambios pasan por los paquetes `PKG_*`.

## Configuracion

* **Base:** Oracle Autonomous Database (Free Tier sirve), servicio `_tp` (sin paralelismo).
* **Herramientas (Linux Mint):** SQLcl (`sql`) y el wallet de la base. La ruta del wallet va en `set cloudconfig`; el wallet nunca se sube al repositorio.
* **Claves:** `00_crear_usuario.sql` trae `CAMBIAR_POR_TU_CLAVE`; hay que reemplazarlo en la copia local antes de ejecutarlo. `15_secretos_y_red_admin.sql`
  y `18A_2_admin_inicial.sql` piden las claves por la terminal, sin mostrarlas.
* **Red:** el `15` da permiso de salida HTTPS (ACL por servidor, sin puertos) hacia el servidor de Bancard.
* **Pasarela local:** `13_ords_seguridad.sql` crea un cliente `pasarela_empresa_<id>` por prestadora; su `client_id` y secreto se leen solo en la terminal
  y se cargan en la pasarela.

## Seguridad

* **Ninguna clave, token ni llave privada se guarda en el repositorio.** Las claves de Bancard se guardan cifradas.
* `PKG_SECRETO.DESCIFRAR` solo puede ser llamado por `AGUATERA.PKG_VPOS_ADAPTADOR` (`ACCESSIBLE BY`, script 18).
* Los servicios REST exigen OAuth2: sin token responden 401, y el cliente de una pasarela solo puede operar sobre su prestadora (si no, 403).
* La auditoria automatica registra los cambios de datos (31 triggers) y los de la base; sus triggers de proteccion se deshabilitan solo para limpiar datos de prueba.
* Si un secreto REST se expone, `despues_de_instalar/13b_ords_rotar_cliente.sql` genera uno nuevo y el anterior deja de servir.
* Las pruebas hacen rollback; las que confirman datos los borran al terminar.

## Archivos

| Archivo | Se ejecuta como | Contenido |
|---|---|---|
| `instalar_aguatera.sql` | ADMIN | Instalador del nucleo: ejecuta en orden 00 a 06, 08, 09, 11, 14 y 10, y termina con un resumen (57 tablas, 266 indices, 65 triggers, 13 paquetes, 16 vistas, 43 permisos, 0 invalidos) |
| `instalar_bancard.sql` | ADMIN | Instalador del pago en linea: 15 a 19 con las conexiones a cada esquema; al terminar deja 17 paquetes en `AGUATERA` |
| `00_crear_usuario.sql` | ADMIN | Crea el usuario `AGUATERA` y sus privilegios |
| `01_esquema.sql` | AGUATERA | 57 tablas, 150 indices propios y las vistas `V_NOTIFICACION_RESUMEN`, `V_NODO_SEGUIMIENTO` y `V_AUDITORIA` |
| `02_programacion.sql` | AGUATERA | 10 funciones y 33 triggers de validacion (codigos ORA-20001 a ORA-20068) |
| `03_catalogos.sql` | AGUATERA | Datos de referencia (tipos, roles, permisos, planes, categorias de egreso, parametros con limites legales, proveedores de pago) |
| `04_caso_pytyvora.sql` | AGUATERA | Pytyvora, Plataforma, usuario del sistema, tarifa pendiente (base de 15 m3), tasa retributiva, calendario de feriados, plantillas y dispositivos de ejemplo |
| `05_comentarios.sql` | AGUATERA | Comentarios de las 57 tablas (base del diccionario de datos) |
| `06_auditoria.sql` | AGUATERA | Auditoria automatica: funciones, 31 triggers de cambios de datos (generados) y la auditoria de la base. **Va despues del 04** (necesita el usuario del sistema) |
| `07_comparar_instalacion.sql` | ADMIN | Compara dos esquemas para verificar una instalacion |
| `08_prueba_humo.sql` | AGUATERA | 89 pruebas de las reglas de la base; hace rollback al final |
| `09_procesos.sql` | AGUATERA | Procesos de negocio (Paso 13): 9 paquetes (`PKG_NODO`, `PKG_FACTURACION`, `PKG_PAGOS`, `PKG_MORA`, `PKG_CORTE`, `PKG_PLAN_PAGO`, `PKG_NOTIFICACION`, `PKG_PAGO_ONLINE`, `PKG_PROCESO_DIARIO`) y 4 vistas de reportes (`V_MES_EMPRESA`, `V_ERSSAN_ANEXO_XVI`, `V_ERSSAN_ANEXO_XVII`, `V_TASA_RETRIBUTIVA`). Falla si algo queda invalido |
| `10_job_diario.sql` | AGUATERA | Job de DBMS_SCHEDULER que ejecuta el proceso diario a las 02:00 (hora de Asuncion). Se crea despues de las pruebas |
| `11_pruebas_procesos.sql` | AGUATERA | 193 pruebas de los procesos (carpeta `pruebas_procesos/`); cada una arma datos en Pytyvora y los deshace con rollback |
| `12_ords_servicios.sql` | AGUATERA | Servicios REST (ORDS) para la pasarela local: habilita el esquema con proteccion automatica y publica `POST /v1/lecturas` y `POST /v1/ordenes/tomar`. Va despues del `09` y se puede repetir |
| `13_ords_seguridad.sql` | AGUATERA | Seguridad OAuth2 de esos servicios: rol, privilegio y el cliente `pasarela_empresa_<id>`, uno por pasarela (el servicio exige que coincida con la prestadora del mensaje; si no, responde 403). Si el cliente ya existe no lo toca, asi que repetirlo no cambia el secreto |
| `14_app_gestion.sql` | AGUATERA | Permiso `CONEXION_GESTIONAR`, 9 vistas de la aplicacion (`V_APP_COMPROBANTE`, `V_APP_MOROSO`, `V_APP_PLAN_PAGO`, `V_APP_CONEXION`, `V_APP_PAGO`, `V_APP_DOCUMENTO_USUARIO`, `V_APP_EVENTO_SERVICIO`, `V_APP_MI_COMPROBANTE` y `V_APP_USUARIO`) y 4 paquetes: `PKG_SEGURIDAD`, `PKG_USUARIOS`, `PKG_CONEXION` y `PKG_ANULACION`. Consolida los pasos 18A, 18B, 20A, 21A, 22A, 22B y 23A |
| `15_secretos_y_red_admin.sql` | ADMIN | Esquema `AGUA_SECRETOS` (pide su clave sin mostrarla) y permiso de red HTTPS hacia el servidor de Bancard. Pasos 24C_1 y 26A_1 |
| `16_secretos_paquete.sql` | AGUA_SECRETOS | Llave maestra (se crea una sola vez) y `PKG_SECRETO`, con EXECUTE para AGUATERA. Paso 24C_2 |
| `17_pago_online_bancard.sql` | AGUATERA | Pago en linea: `PKG_PAGO_ONLINE` (reemplaza al del 09), `PKG_VPOS_TOKEN`, `PKG_VPOS_MENSAJES`, `PKG_VPOS_HTTP`, `PKG_VPOS_ADAPTADOR` y `PKG_PROCESO_DIARIO` (reemplaza al del 09). Termina verificando que no queden objetos invalidos. Pasos 24B, 25A, 26B, 26D_1, 27A y 27B |
| `18_secretos_restringir.sql` | AGUA_SECRETOS | `DESCIFRAR` solo lo puede llamar `AGUATERA.PKG_VPOS_ADAPTADOR` (`ACCESSIBLE BY`). Va despues del 17. Paso 26E_1 |
| `19_ords_confirmacion_bancard.sql` | AGUATERA | Servicio REST publico `POST /vpos/confirmar/:id_config` para la confirmacion de Bancard. Paso 28A_1 |
| `pruebas_procesos/` | AGUATERA | Las suites `13A` a `13I` (193 pruebas), las que ejecuta el `11`. Estan pensadas para el esquema de prueba |
| `despues_de_instalar/` | varios | Puesta en marcha, migraciones (`M01_quitar_sms.sql`), datos de demostracion y pruebas `P14` a `P18` de los scripts 14 a 19. Ver su [`README.md`](despues_de_instalar/README.md) |
| `pasos_ejecutados/` | AGUATERA | Scripts de cada paso (11E-0 a 28A) con sus pruebas, tal como se ejecutaron sobre la base real |

Los archivos 01 a 06 y 09 incluyen los cambios de `pasos_ejecutados/` hasta el 16A y el 17A, y los archivos 14 a 19 los de
los pasos 18A a 28A: no hay que ejecutar los scripts de `pasos_ejecutados/` para instalar desde cero (sirven como historial y como prueba).
**Los archivos 14 a 19 se armaron a partir de los pasos ya ejecutados, sin cambiar su codigo, pero todavia no se ejecutaron como instalacion
completa: la verificacion de abajo es el paso que lo confirma.**
**Numeracion:** desde el Paso 12 el comparador es el `07` y la prueba de humo el `08`
(antes eran el `06` y el `07`); el `06` es ahora la auditoria.

## Instalacion desde cero

Conexion recomendada: servicio `_tp` (sin paralelismo).

```
sql /nolog
set cloudconfig /ruta/a/tu/Wallet_ORACLOUDATP.zip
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
@09_procesos.sql
@11_pruebas_procesos.sql
@10_job_diario.sql
@12_ords_servicios.sql
@13_ords_seguridad.sql
@14_app_gestion.sql

connect admin@oracloudatp_tp
@15_secretos_y_red_admin.sql

connect agua_secretos@oracloudatp_tp
@16_secretos_paquete.sql

connect aguatera@oracloudatp_tp
@17_pago_online_bancard.sql

connect agua_secretos@oracloudatp_tp
@18_secretos_restringir.sql

connect aguatera@oracloudatp_tp
@19_ords_confirmacion_bancard.sql
```

Despues se crea el primer administrador y se cargan, desde la terminal, las claves de Bancard. Ambos pasos piden
los datos sin mostrarlos y no forman parte del consolidado (en `pasos_ejecutados/`: `18A_2_admin_inicial.sql`).

Luego se lee el `client_id` y el secreto **solo en la terminal** (`select client_id, client_secret from
user_ords_clients where name = 'pasarela_empresa_1'`) y se cargan en la pasarela local; nunca en
archivos ni en un chat. Los servicios REST no los cubre el comparador `07`: se verifican con `curl` (sin token
debe dar 401; con token, `POST /v1/lecturas` con un nodo inexistente da 422, con el `id_empresa` de otra prestadora da 403 y `POST /v1/ordenes/tomar` con la
cola vacia da `{"ordenes":[]}`).

Si un comando falla, 01 a 04 se detienen (`whenever sqlerror`). Corregir la causa
y volver a empezar con un esquema limpio. El `06` va despues del `04` porque la
auditoria necesita el usuario del sistema; si se instalara antes, el alta de los
datos iniciales fallaria.

## Verificar que el consolidado reproduce la base real

Los archivos 01 a 06 se actualizan a partir de los pasos ejecutados, y esta
comprobacion confirma que coinciden con la base real. La version de 47 tablas (hasta
el 11H) dio sin diferencias y 61 pruebas correctas. **Repetida el 13/11/2026 con la
version del Paso 11M (57 tablas, archivo 06 incluido): el comparador no dio ninguna diferencia y las 89
pruebas dieron correctas.**

1. Como ADMIN, borrar el esquema de prueba anterior si existe:
   `drop user aguatera_prueba cascade;`
2. Crearlo de nuevo: copiar `00_crear_usuario.sql`, reemplazar `aguatera` por
   `aguatera_prueba` y ejecutarlo.
3. Conectarse como `aguatera_prueba` y ejecutar 01, 02, 03, 04, 05, 06, 09 y 14. Para 17 y 19 hay que darle antes a `aguatera_prueba` el permiso de red y el EXECUTE sobre `AGUA_SECRETOS.PKG_SECRETO` (copiar el 15 y el grant del 16 reemplazando `aguatera` por `aguatera_prueba`); el 18 no hace falta, porque su `ACCESSIBLE BY` nombra a `AGUATERA`.
4. Conectarse como ADMIN y ejecutar `07_comparar_instalacion.sql`. Las consultas
   "solo en A" y "solo en B" deben dar "ninguna fila seleccionada", y los conteos
   deben coincidir (57 tablas, 65 triggers, 16 funciones, 2 procedimientos, 16 vistas, 17 paquetes y 17 cuerpos de paquete). Las consultas 17 a 19 comparan el codigo de los paquetes linea por linea y el largo del texto de las vistas.
   La consulta 13 cuenta tambien las filas de `TASA_RETRIBUTIVA` (10), `FERIADO` (18)
   y `PROVEEDOR_PAGO` (2).
5. Conectarse como `aguatera_prueba` y ejecutar `08_prueba_humo.sql`: debe dar
   89 correctas y 0 con fallo.
6. Borrar el esquema de prueba: `drop user aguatera_prueba cascade;`

## Notas

* La clave LoRa de `04_caso_pytyvora.sql` es de prueba.
* La base de 15 m3 y los 20.000 Gs son datos de la entrevista; los 20.000 Gs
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
* Los procedimientos PL/SQL de negocio estan incluidos (scripts 09, 14 y 17). No se incluyen los scripts de respaldo ni la aplicacion APEX.
* Las ordenes de cierre y apertura llevan un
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
  se guarda cifrada; donde vive la clave de cifrado se define en el Paso 13. El simulador solo funciona en el ambiente de pruebas.
* **Auditoria:** quien hizo el cambio sale del usuario que informa la aplicacion (APEX informa el de la
  sesion); sin sesion se atribuye a `proceso_sistema`. Los 31 triggers de auditoria estan en `06_auditoria.sql`; si cambia
  el esquema hay que regenerarlos para las tablas nuevas.
* `PAGO.MEDIO_PAGO` admite hoy `EFECTIVO` y `PASARELA`; si se suman transferencia o QR por el
  sistema de pagos instantaneos del BCP, hay que extender esa lista.

* **Respaldos:** el Always Free no permite restaurar la base desde la consola. El respaldo es una exportacion
  del esquema a un bucket de Object Storage (`pasos_ejecutados/12B_1` a `12B_3`) y se prueba restaurandolo en un
  esquema aparte (`12B_4` a `12B_7`). Ese respaldo no incluye la aplicacion APEX ni los servicios REST, que se
  exportan aparte cuando existan. Nunca guardar el token de OCI en un archivo del paquete.
