# AGUATERA - Avance y hoja de ruta de la base de datos

Estado: hasta el Paso 11M (inclusive) y consolidado del Paso 12 armado. Base real verificada paso a
paso con las pruebas de `pasos_ejecutados/`. El consolidado (01 a 06) se actualizo a partir de esos
pasos y falta comprobarlo con `07_comparar_instalacion.sql` y `08_prueba_humo.sql` sobre una
instalacion nueva (ver README).

## Inventario actual

| Objeto | Cantidad |
|---|---|
| Tablas | 57 (48 hasta el 11I y 9 nuevas: `PLAN_PAGO`, `PLAN_PAGO_COMPROBANTE`, `PLAN_PAGO_CUOTA`, `FERIADO`, `INTIMACION`, `PROVEEDOR_PAGO`, `CONFIG_PAGO_EMPRESA`, `PEDIDO_PAGO`, `EVENTO_PAGO`) |
| Vistas | 3 (`V_NOTIFICACION_RESUMEN`, `V_NODO_SEGUIMIENTO`, `V_AUDITORIA`) |
| Funciones | 16 (10 de reglas y 6 de auditoria) |
| Procedimientos | 2 (`PR_AUDITAR`, `PR_AUDITAR_DB`) |
| Triggers | 65 (33 de reglas, 31 de auditoria de datos y 1 de auditoria de la base) |
| Permisos | 42 (ADMINISTRADOR 29, USUARIO_FINAL 7, ADMIN_PLATAFORMA 6) |
| Planes | 2 (`BASICO` y `ESTANDAR`) |
| Proveedores de pago | 2 (`BANCARD_VPOS` y `SIMULADOR`) |
| Feriados cargados | 18 (2 de 2026, 9 confirmados y 7 provisorios de 2027) |
| Pruebas de `08_prueba_humo.sql` | 89 |
| Codigos de error propios | ORA-20001 a ORA-20068 |

## Pasos completados

| Paso | Que se hizo |
|---|---|
| 11E-0 | Planes: desaparece Premium; el dashboard es beneficio del Estandar |
| 11F | Egresos: categorias, beneficiarios, egreso en cuotas con borrador/confirmacion, detalle opcional; conexion opcional |
| 11G | `PAGO` pasa a transaccion por conexion; `PAGO_APLICACION`; saldo a favor derivado; reversion de pagos; reactivacion segun aplicaciones |
| 11H | Consumo base de la tarifa (15 m3); tasa retributiva por regimen, tipo y tramo de conexiones; porcentaje y monto de tasa en el comprobante; parte de tasa en cada aplicacion de pago; limites legales de plazos |
| 11I | Seguimiento del nodo: estado de valvula, senal, bateria y firmware en cada lectura; `ORDEN_NODO` con contador anti-repeticion, una sola orden abierta por nodo y confirmacion con el estado de la valvula; un corte o reactivacion por nodo solo se ejecuta con orden confirmada |
| 11J | Plan de pago: entrega y cuotas iguales, un plan activo por conexion, interes limitado, un plan vigente y al dia bloquea el corte y no bloquea la reactivacion |
| 11K | Intimacion previa al corte (telegrama colacionado o nota) con plazo de 15 dias habiles desde la notificacion; calendario de feriados con fail-safe; aviso del corte al ERSSAN; cargos de desconexion y reconexion como tipos de cargo |
| 11L | Pago online con varios proveedores por prestadora: `PROVEEDOR_PAGO`, `CONFIG_PAGO_EMPRESA`, `PEDIDO_PAGO` y la traza `EVENTO_PAGO`; simulador solo en pruebas; Bancard como primer proveedor real |
| 11M | Auditoria automatica: un trigger por tabla critica con una fila por columna cambiada, claves nunca registradas, actor tomado de la sesion de la aplicacion; auditoria de la base (DDL); vista `V_AUDITORIA`; permiso `AUDITORIA_PLATAFORMA_VER` |
| 12 | Consolidado: 01 a 06 incluyen todo hasta el 11M; DER regenerado con las 57 tablas en 12 grupos de 2 a 8 tablas, mas el general, el mapa de grupos y `RELACIONES.md`; comparador y prueba de humo renumerados (07 y 08) con 17 pruebas nuevas |

## Decisiones tomadas

* Solo dos planes: Basico y Estandar.
* Egresos: se registran los pagados y los por vencer, en cuotas; la conexion es opcional.
* Un pago se aplica a uno o varios comprobantes. El excedente queda como saldo a favor
  y se aplica solo al siguiente comprobante; APEX lo mostrara como "saldo a favor aplicado".
* Plan de pago del moroso: entrega (porcentaje por prestadora; Pytyvora 30 %) y saldo en cuotas
  mensuales iguales; sigue pagando el consumo del mes. La base guarda solo la parte financiada de cada
  cuota. El art. 54 de la Ley 1614 permite reponer el servicio tras el pago total "o su novacion".
* Base incluida en el cargo fijo de los permisionarios: 15 m3 (precio por m3 adicional: a averiguar).
  Los 20.000 Gs de Pytyvora son la base sin la tasa.
* Tasa retributiva: 2 % (Res. ERSSAN 3/2009), tope legal 2 %. Se guarda por tramos de conexiones:
  se carga el tramo de mas de 200 conexiones. Pytyvora (100 usuarios) no la aplica hoy.
  Pendiente: confirmar con el ERSSAN la vigencia en 2026 y si rige por debajo de 200 conexiones.
* Limites legales: gracia 15 a 60 dias (art. 54), mora 92 a 365 dias (art. 54), vencimiento 10 a 30 dias (art. 35 g).
* Intimacion: telegrama colacionado (o nota) con la deuda, los recargos y los costos de desconexion y
  reconexion; 15 dias **habiles** contados desde la notificacion (Reglamento de Calidad, art. 3 y 81);
  dias habiles = lunes a viernes sin feriados (Decreto 11.783/2001: los sabados no cuentan). Un mensaje
  digital no es fehaciente. Sin intimacion notificada y vencida no se corta.
* Reconexion: Pytyvora no la cobra. El honorario del plomero por corte y reposicion no va en el
  comprobante mientras no exista un cargo aprobado (Ley art. 32; reglamento art. 61).
* Pasarela de pago: cada prestadora elige y contrata la suya; el sistema lo maneja por prestadora.
  Pagopar se descarto (segun la informacion del usuario); se sigue con Bancard vPOS y un simulador de
  desarrollo. Dinelco queda como segundo adaptador cuando haya documentacion. La comision del medio
  electronico no se traslada al usuario (Reglamento de Calidad, art. 78 inc. 4 y art. 106).
* Pago por transferencia o QR del sistema de pagos instantaneos del BCP: opcion futura (topes de
  comision: 0 % transferencia, 1,5 % QR, 2 % debito, 3 % credito; reglamento tarifario de julio de 2026).
* Auditoria: una fila por columna cambiada en `AUDITORIA_APLICATIVO`; el actor sale de la sesion de la
  aplicacion y, sin sesion, es `proceso_sistema`; los datos de la plataforma quedan a nombre de la empresa
  del sistema; `AUDITORIA_DB` registra cada DDL del esquema. No se audita cada lectura ni cada
  notificacion, solo las correcciones de lectura.
* Nodo: el contador de las ordenes lo asigna la base (continuo, por nodo). El conjunto de datos que reporta el nodo es un supuesto minimo a confirmar con el firmware.
* `EVENTO_SERVICIO.INTENTOS` queda sin uso para los cortes por nodo (los reintentos viven en `ORDEN_NODO`);
  se mantiene en la tabla y se revisa al construir los procedimientos de corte (Paso 13).
* Documentos de la prestadora: se arman con JavaScript (no pasan por la base).

## Pasos pendientes (en orden)

| Paso | Tema | Datos que faltan |
|---|---|---|
| 12 (cierre) | Comprobar el consolidado: instalacion nueva, `07` y `08` | Resultados de la ejecucion |
| 11L (ajuste) | Adaptar el modelo de pago online a la guia 1.22 de Bancard | La guia 1.22 (pedida a Bancard) |
| 12B | Respaldos y prueba de restauracion | - |
| 13 | Procedimientos PL/SQL: recepcion de lecturas, emision (saldo a favor y tasa), mora, corte y reactivacion, pagos con el orden legal de imputacion, cuota del plan de pago, notificaciones, deposito mensual de la tasa, declaracion jurada, reportes al ERSSAN (anexos XVI y XVII); simulador de Bancard y su validador de conformidad; adaptador de Bancard y servicio REST de confirmacion; cifrado de la clave privada de pago; vistas de reportes | Donde vive la clave de cifrado; guia 1.22 |
| 13B | Conservacion de datos | Validacion legal de los plazos |

## Fuera de la base de datos (chats aparte)

1. Requerimientos, casos de uso, DER y diccionario de la tesis (egresos, plan de pago, conexion,
   tasa, ordenes al nodo, intimacion, pago online, auditoria) y correccion de las incongruencias de la
   seccion 6 de `cobertura_requerimientos_bd.md`. Cambios de redaccion por la ley: gracia de 15 dias
   habiles (2.7.3), Decreto 18.880 y Res. ERSSAN 3/2009 en 2.4, telegrama colacionado y notificacion
   al ERSSAN en CU-017 y CU-018. Requerimientos propuestos: RF-35 a RF-59.
2. Firmware: confirmar que reporta el nodo (valvula, senal, bateria, firmware) y como valida el contador de las ordenes.
3. Integracion con la pasarela de pago: servicio REST de confirmacion, llamadas salientes (el ambiente de pruebas de
   Bancard usa el puerto 8888 y la base solo sale por el 443: hace falta un relevo), formulario de pago en APEX.
4. APEX y front: documentos de la prestadora en JavaScript, pantallas, consulta de auditoria (CU-024).
5. Consultas externas: ERSSAN (vigencia del 2 % en 2026; si la tasa rige por debajo de 200 conexiones; precio por m3
   adicional; si se acepta una nota en lugar del telegrama); Bancard (acceso al ambiente de pruebas, comision,
   tarjetas de prueba, guia 1.22); Bepsa/Dinelco (documentacion tecnica); Pytyvora (historico de los 100 usuarios,
   pagos a la ANDE, banco de la cuenta); contrastar el calendario de feriados con el MTESS y los decretos.
6. Asesoria legal: plazos de conservacion de datos.
7. Diferidos: rol de cobrador y validez fiscal del comprobante (la guia vigente de Bancard admite datos de factura electronica).

## Codigos de error propios (ORA-20001 a ORA-20068)

Estan documentados al inicio de `02_programacion.sql`. Nuevos desde el 11F:
20020 a 20030 (egresos y cuotas), 20031 a 20038 (pagos, aplicaciones y comprobantes),
20039 a 20041 (tasa retributiva), 20042 a 20046 (ordenes al nodo y ejecucion por nodo),
20047 a 20056 (planes de pago), 20057 a 20062 (feriados, intimacion y plazos habiles),
20063 a 20067 (pago online) y 20068 (auditoria).
