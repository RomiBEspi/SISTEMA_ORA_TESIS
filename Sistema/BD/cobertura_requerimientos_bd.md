# Cobertura de la base de datos frente a los objetivos y el alcance de la tesis

> **Nota:** el estado actualizado de cada punto esta en la seccion 8 (al final) y en `AVANCE_Y_HOJA_DE_RUTA.md`.

**Fuente:** tesis "Diseño e implementación de un sistema automatizado de medición de consumo, control de pagos y corte del servicio automatizado para aguaterías en la ciudad de Luque, 2026" (versión del proyecto de noviembre de 2026).

**Alcance de la lectura:** texto completo, salvo la bibliografía. El diccionario de datos (4.1.1) se revisó por muestreo (descripciones, reglas de cada tabla, tablas de planes, pagos, funciones y triggers), no campo por campo. Las figuras y anexos escaneados no se pudieron leer como texto.

**Qué significa "cubre":** que la base tiene la estructura de datos y las reglas de integridad para sostener el requerimiento. Varios requerimientos además necesitan procedimientos PL/SQL (Paso 13) y pantallas de APEX, que todavía no existen.

---

## 1. Resumen

| Aspecto | Resultado |
|---|---|
| Requerimientos funcionales (34) | 28 cubiertos, 6 parciales (RF-12, 16, 18, 21, 22, 34) |
| Requerimientos no funcionales (17) | 8 cubiertos, 4 no son de base de datos (RNF-07 a 10), 3 sin prueba de carga (RNF-01 a 03), 2 pendientes (RNF-11 y RNF-17) |
| Riesgos (13) | 6 cubiertos, 3 parciales (R05, R06, R08), 2 pendientes (R10 y R12, respaldos), 2 no son de base de datos (R03 y R07) |
| Alcance declarado (1.5.2) | Un punto **sin cobertura**: control de egresos |
| Cosas a modificar | 18 puntos (sección 4): 6 de prioridad alta |

La conclusión general: el modelo sostiene bien el flujo central (consumo, facturación, pago, mora, corte, notificación, auditoría, multiempresa). Los vacíos relevantes son **egresos**, **pagos que cubren varios comprobantes** y la **auditoría automática de cambios**.

---

## 2. Objetivos específicos y alcance

| Objetivo / alcance | Qué lo cubre en la base | Estado |
|---|---|---|
| Diseñar el modelo de datos (obj. 4) | 40 tablas, 75 claves foráneas, DER por grupos, diccionario | Cubierto |
| Módulo de medición automatizada con lecturas periódicas por usuario (obj. 5) | `NODO`, `DISPOSITIVO`, `PASARELA`, `CALIBRACION`, `LECTURA` | Estructura cubierta; falta el procedimiento de recepción |
| Registro de consumo, pagos reales, comprobantes automáticos y control de mora (obj. 6) | `COMPROBANTE`, `DETALLE_COMPROBANTE`, `PAGO`, `PAGO_CONCILIACION`, `EVENTO_SERVICIO` | Estructura cubierta; faltan los procedimientos de emisión y mora |
| Control de suministro integrado con comprobantes (obj. 7) | `EVENTO_SERVICIO`, `CONEXION.ESTADO_SERVICIO`, `TRG_EVSRV_REACTIVA` | Estructura cubierta |
| Validar con pruebas funcionales y de desempeño (obj. 8) | `07_prueba_humo.sql` (32 pruebas de reglas) | Parcial: falta la prueba de carga (50 usuarios, 5 tps) |
| Gestión de usuarios y roles (1.5.2) | `USUARIO`, `ROL`, `PERMISO`, `ROL_PERMISO`, `USUARIO_ROL` | Cubierto |
| Reportes básicos (1.5.2) | Los datos existen; no hay vistas de reporte | Parcial (G9) |
| Validación de datos (1.5.2) | más de 200 restricciones con nombre y 13 triggers | Cubierto |
| Registro de pagos para "ingresos y egresos" (1.5.2) | Ingresos: `PAGO`. Egresos: nada | **Egresos sin cobertura (G1)** |
| Seguridad: auditoría, permisos y roles (1.5.3) | `AUDITORIA_APLICATIVO`, `AUDITORIA_DB`, roles y permisos, hash de contraseña | Parcial: la auditoría no se captura sola (G4) |
| Aislamiento por empresa (RNF-06) | `ID_EMPRESA` y claves foráneas compuestas | Cubierto |

---

## 3. Requerimientos funcionales

| RF | Descripción | Tablas | Estado |
|---|---|---|---|
| RF-01 | Registrar usuarios | `USUARIO`, `PERSONA` | Cubierto |
| RF-02 | Autenticación | `CLAVE_HASH`, `INTENTOS_FALLIDOS`, `ESTADO` | Cubierto en la base; la función va en APEX |
| RF-03 | Asignar roles | `USUARIO_ROL`, `ROL_PERMISO` | Cubierto |
| RF-04 | Modificar usuarios | `FECHA_MODIFICACION` | Cubierto (auditoría: G4) |
| RF-05 | Desactivar usuarios | `USUARIO.ESTADO = DESACTIVADO` | Cubierto |
| RF-06 | Asociar usuarios a medidores | `PERSONA`, `CONEXION`, `NODO` | Cubierto con otro modelo (el RF habla de "medidores") |
| RF-07 a 11 | Personas, cambio de rol sin duplicar | `PERSONA`, `USUARIO_ROL` | Cubierto |
| RF-12 | Recepcionar consumo | `LECTURA` | Parcial: falta el procedimiento y el estado que reporta el nodo (G5) |
| RF-13 | Almacenar consumo | `LECTURA` | Cubierto |
| RF-14 | Visualizar consumo por usuario | `LECTURA`, `NODO`, `CONEXION` | Cubierto (vistas: G9) |
| RF-15 | Corregir consumo por fecha | `CONSUMO_CORREGIDO_L`, motivo, usuario, fecha | Cubierto; el valor original se conserva |
| RF-16 | Monitorear nodos y alertas | `ALERTA_NODO`, `TIPO_ALERTA` | Parcial: falta el estado que reporta el nodo (G5) |
| RF-17 | Tarifa vigente con histórico | `TARIFA`, `TARIFA_CARGO` | Cubierto |
| RF-18 | Calcular consumo con la tarifa | Cargo fijo, variable, presunto | Parcial: falta consumo base incluido (G3) y tasa retributiva (G6) |
| RF-19 | Comprobante mensual automático | `COMPROBANTE`, `DETALLE_COMPROBANTE` | Cubierto (procedimiento pendiente) |
| RF-20 | Histórico de comprobantes | `COMPROBANTE` | Cubierto |
| RF-21 | Integración con pasarela | `PAGO`, `PAGO_CONCILIACION` | Parcial: falta la configuración de la pasarela (G12) |
| RF-22 | Registrar pagos | `PAGO` | Parcial: un pago no puede cubrir varios comprobantes (G2) |
| RF-23 | Histórico de pagos | `PAGO` | Cubierto |
| RF-24 | Plazos de mora | `EVENTO_SERVICIO` (MORA), parámetros | Cubierto |
| RF-25 | Activar el corte | `EVENTO_SERVICIO` (CORTE) | Cubierto |
| RF-26 | Reactivar tras el pago | `EVENTO_SERVICIO`, `TRG_EVSRV_REACTIVA` | Cubierto (se refina con G2) |
| RF-27 a 30 | Notificaciones | `NOTIFICACION`, `NOTIFICACION_ENVIO`, plantillas | Cubierto |
| RF-31 | Registrar prestadoras | `EMPRESA`, `SUSCRIPCION` | Cubierto |
| RF-32, 33 | Inactivar y reactivar prestadoras | `EMPRESA.ESTADO` | Cubierto |
| RF-34 | Auditar empresas | Tablas de auditoría | Parcial: falta el permiso de plataforma (G11) |

## Requerimientos no funcionales

| RNF | Estado |
|---|---|
| RNF-01 a 03 (rendimiento, 50 usuarios, más de 100 registrados) | Índices creados en todas las claves; sin prueba de carga |
| RNF-04, 05 (autenticación, roles) | Cubierto en la base |
| RNF-06 (aislamiento por empresa) | Cubierto |
| RNF-07 a 09 (usabilidad) | No es de base de datos |
| RNF-10 (disponibilidad 90 %) | No es de base de datos. Ojo: el Always Free se detiene a los 7 días sin actividad |
| RNF-11 (respaldos) | **Pendiente** (Paso 12B) |
| RNF-12, 13 (escalabilidad) | Cubierto |
| RNF-14, 15 (mantenibilidad, modularidad) | Cubierto: scripts versionados y grupos de tablas |
| RNF-16 (Oracle) | Cubierto |
| RNF-17 (APEX) | Pendiente |

---

## 3b. Matriz de riesgos (2.6)

| Riesgo | Mitigación en la base | Estado |
|---|---|---|
| R01 Corte indebido | Gracia, aviso previo, eventos, anulación manual, reactivación con saldo cero | Cubierto |
| R02 Pérdida de enlace | Contador de mensaje, alerta por ausencia de datos | Cubierto |
| R04 Repetición de paquetes | `CONTADOR_MENSAJE`, `ID_LORA`, `CLAVE_LORA` | Cubierto; la clave está en claro (opción C acordada) |
| R05 Acceso no autorizado | Roles, hash, intentos fallidos | Parcial: va en APEX |
| R06 Fuga de datos | Aislamiento por empresa | Parcial: faltan plazos de conservación y consentimiento (G13) |
| R08 Lecturas imprecisas | `CALIBRACION`, factor calculado | Parcial: falta la verificación periódica (G14) |
| R09 Pagos duplicados | Referencia única, `PAGO_CONCILIACION` | Cubierto |
| R10 Dependencia del plan gratuito | Exportaciones periódicas | Pendiente (12B) |
| R11 Manipulación física | Alertas de consumo cero y sensor desconectado | Cubierto |
| R12 Pérdida de datos | Respaldos y prueba de restauración | Pendiente (12B) |
| R13 Proveedores de mensajería | Tres canales, resultado por canal | Cubierto |

## 3c. Indicadores (Tabla 1)

| Indicador | ¿Se puede medir desde la base? |
|---|---|
| % de usuarios con consumo registrado automáticamente | Sí: conexiones con lecturas frente al total |
| Disminución de morosos | Después, sí. El "antes" necesita datos históricos migrados (G8) |
| Tiempo de generación de comprobantes | Sí: el planificador de Oracle guarda la duración de cada ejecución |
| Reducción de errores frente a los registros manuales | Comparación contra las planillas; no es de base de datos |
| Usuarios concurrentes | Prueba de carga; no es de base de datos |
| % de cortes ejecutados automáticamente | Sí: `EVENTO_SERVICIO` (tipo, estado, medio) |

---

## 4. Cosas a modificar

### Prioridad alta

**G1. Egresos (ABM).** Está en el alcance (1.5.2: "control de ingresos y egresos"; 1.4: "reportes precisos sobre usuarios, pagos y **gastos**"; 3.5.1: la tesorera lleva "ingresos y egresos a mano alzada") y no tiene RF, caso de uso ni tablas. Propuesta en la sección 5.

**G2. Un pago que cubre varios comprobantes.** `PAGO` apunta a un solo comprobante y su referencia externa es única. Pero la reactivación exige pagar **toda** la deuda, y el 38 % de los usuarios paga de forma irregular (Anexo K). Una sola transacción de la pasarela, o un solo recibo, no puede registrarse contra varios comprobantes. Propuesta: separar `PAGO` (la transacción: referencia, medio, monto total) de una tabla de aplicación (`PAGO_APLICACION`: pago, comprobante, monto aplicado). El saldo y `TRG_EVSRV_REACTIVA` leerían las aplicaciones. Con la base vacía es barato.

**G3. Consumo base incluido en el cargo fijo.** La sección 4.2.5 dice que el abonado paga el "monto fijo base establecido por el ERSSAN" más "los litros en metros cúbicos superiores a la base establecida por reglamento". `TARIFA` solo tiene el consumo presunto de 15 m³. Falta un campo de consumo base incluido. Confirmar el valor con la resolución del ERSSAN de Pytyvora.

**G4. Auditoría automática de cambios.** El alcance (1.5.3) pide verificar que "los registros de auditoría reflejen los cambios hechos", y CU-005, 006, 008, 011, 015, 019 y 024 dicen que cada cambio se registra. Hoy solo se audita solo `PARAMETRO_EMPRESA`. Propuesta: triggers (o un paquete) que escriban en `AUDITORIA_APLICATIVO`, con el usuario de APEX, en las tablas sensibles: `USUARIO`, `PERSONA`, `USUARIO_ROL`, `TARIFA`, `LECTURA` (correcciones), `PAGO`, `COMPROBANTE` (anulación), `EVENTO_SERVICIO`, `SUSCRIPCION`, `EMPRESA`.

**G5. Estado del nodo y órdenes al nodo.** CU-025 dice que "el nodo envía periódicamente su estado junto con las lecturas", y las anomalías (sensor desconectado, falla del actuador) dependen de ese estado. `LECTURA` no guarda estado de la electroválvula, señal ni batería. Tampoco hay dónde registrar las órdenes de cierre y apertura con su contador (CU-021: "que no esté repetida"). Definir qué reporta el nodo y qué se persiste.

**G6. Tasa retributiva del ERSSAN.** La Ley 1614, art. 22 (citada en 2.4.1.2), crea una tasa de hasta el 2 % de cada facturación, que debe incluirse y discriminarse en la factura individual, y que los prestadores perciben. Hoy no hay un cargo porcentual en la tarifa. Además, su remesa al ERSSAN es un egreso (G1). Confirmar con el ERSSAN si aplica a una comisión vecinal.

### Prioridad media

**G7. Plan de pago.** La sección 4.2.5 dice que el moroso debe "recurrir al pago de su deuda o una negociación con plan de pago para la reactivación". La regla implementada exige la deuda total. Decidir: quitar el plan de pago de la tesis, o modelar un convenio de pago (con cuotas) y adaptar la regla de reactivación.

**G8. Migración de datos históricos.** La tarea 24 del cronograma ("Registro histórico, existentes y nuevo") y el indicador de morosidad "antes y después" necesitan cargar los 100 usuarios actuales y sus pagos históricos. Falta definir cómo: comprobantes históricos con una tarifa histórica `REEMPLAZADA`, y las conexiones como `ACTIVA`.

**G9. Vistas de reportes e indicadores.** CU-023 exige reportes de usuarios, consumo, comprobantes, pagos, mora y cortes, y la Tabla 1 pide indicadores. No hay vistas. Propuesta: estado de cuenta, morosidad, consumo mensual, balance de ingresos y egresos, indicadores.

**G10. Documentos de la prestadora para el usuario.** En la encuesta, los usuarios piden acceder a la documentación de su conexión (contrato, reglamentaciones, bases y condiciones). La base guarda los documentos que **presenta** el usuario, no los que **publica** la prestadora.

**G11. Permiso de plataforma para auditar (RF-34).** `ADMIN_PLATAFORMA` tiene solo `PRESTADORA_GESTIONAR` y `TASA_REFERENCIA_GESTIONAR`. Auditar empresas activas e inactivas necesita un permiso propio.

**G12. Configuración de la pasarela de pagos (RF-21).** No hay dónde guardar el proveedor, su estado ni la clave de firma del webhook por prestadora. Se puede resolver con credenciales de APEX en vez de una tabla.

**G13. Consentimiento y conservación de datos personales.** La sección 2.4.3 pide consentimiento informado, términos y condiciones, plazos de conservación y responsables de acceso (R06). Falta registrar la aceptación de términos y el consentimiento por canal de notificación.

### Prioridad baja o de decisión

**G14. Recalibración periódica.** La Ley 937/1982 (2.4.1.2) y R08 hablan de calibración y verificación periódicas. `CALIBRACION` no guarda una fecha de vencimiento. Opcional: un parámetro y una alerta.

**G15. Cobrador y rendición de efectivo.** Hoy un encargado cobra casa por casa y entrega los pagos a la tesorera al final del día (4.2.4). Solo el `ADMINISTRADOR` puede registrar pagos en efectivo. Decidir si hace falta un rol de cobrador y un registro de la rendición diaria.

**G16. Validez fiscal del comprobante.** La tesis cita la ley de factura electrónica (2.4.1.2 y 2.5.4). `COMPROBANTE` no tiene RUC ni timbrado. Decidir si es un comprobante de cobro (y redactarlo así) o una factura.

**G17. Planes.** Resuelto: solo existen Básico y Estándar. El dashboard es un beneficio del Estándar (`INCLUYE_DASHBOARDS = 'S'`). El plan Premium se eliminó.

**G18. Dirección de Pytyvora.** El `04_caso_pytyvora.sql` carga "Barrio San Cayetano". La sección 3.5.1 dice "barrio Kurusu Ñuatí". Unificar.

---

## 5. Propuesta: módulo de egresos

Cubre los tres casos pedidos: pago de la luz (ANDE), pago a plomero o electricista, y compra de insumos de oficina o de plomería (caños).

| Tabla | Contenido |
|---|---|
| `CATEGORIA_EGRESO` | Catálogo global: `ENERGIA_ANDE`, `MANO_OBRA` (plomero, electricista), `INSUMOS_OFICINA`, `INSUMOS_PLOMERIA`, `TASA_ERSSAN`, `OTROS` |
| `BENEFICIARIO` | A quién se paga, por empresa: ANDE, un plomero, una ferretería. Nombre, documento, tipo, contacto, estado |
| `EGRESO` | El gasto: empresa, categoría, beneficiario, usuario que lo registró, número del comprobante del proveedor, fecha, monto en guaraníes, medio de pago, observación, anulación con motivo, usuario y fecha |
| `DETALLE_EGRESO` | Una fila por ítem de una compra (caños, resmas): descripción, cantidad, precio, subtotal |

Reglas, iguales a las del resto del modelo:
- **Aislamiento:** `ID_EMPRESA` y claves compuestas.
- **Nada se borra:** un egreso se anula con motivo, usuario y fecha. Un `CHECK` exige esos tres datos.
- **Sin carga doble:** el mismo comprobante de un beneficiario no se registra dos veces (índice único sobre los no anulados).
- **Monto mayor que cero**; el subtotal del detalle es cantidad por precio.
- **Atribución opcional a una conexión** (`ID_CONEXION`, el único campo vacío justificado): sirve para el costo de una instalación o de un corte. Los reglamentos incluyen estos costos en el cargo de conexión.
- **Permisos:** `EGRESO_GESTIONAR` y `EGRESO_VER`.
- **Planes:** todos, incluido Básico.
- **Informes:** balance mensual de ingresos (pagos confirmados) menos egresos, por categoría.

**Decisión necesaria:** ¿solo gastos **ya pagados**, o también facturas **por pagar**? La deuda con la ANDE es uno de los problemas centrales de Pytyvora (1.1.2). Si se quiere controlarla, `EGRESO` necesita estado (`PENDIENTE`, `PAGADO`, `ANULADO`), fecha de vencimiento y fecha de pago, y se puede alertar el vencimiento de la factura de la luz. Mi recomendación es incluirlo: cuesta tres columnas.

Para la tesis: dos RF nuevos (registrar egresos; consultar egresos y balance), un CU nuevo "Gestionar egresos", el CU-023 con balance, y un DER nuevo "Egresos".

---

## 6. Incongruencias del documento (no son de base de datos)

| Dónde | Qué pasa |
|---|---|
| Tabla 23 y texto de planes | Aún dice `BASICO, MEDICION o PREMIUM`; ahora son `BASICO` y `ESTANDAR` |
| CU-002 | Cita RF-30 (activación tras pago). La notificación de cuenta aprobada o rechazada no tiene RF |
| CU-007 | "Clave única", "factor de calibración" y nodo "Activo": ahora la clave va en la placa, el factor se calcula y el nodo nace pendiente |
| CU-008 | "Tarifa por unidad de volumen": el modelo es por cargos. "Valor menor o igual a cero se rechaza" |
| CU-012 | Falta el cierre del último día del mes y el vencimiento configurable |
| CU-014 | Falta mencionar la conciliación como tabla |
| CU-022 | "Por el canal registrado": ahora son tres canales a la vez |
| CU-027 | Lista 3 de los 5 tipos de prestadora; cita RF-32 a 34 sin flujos |
| RF-06 y RF-18 | Hablan de "medidores" y de "tarifa estipulada" |
| 1.1.2, 4.2.1 y 4.2.2 | "La junta" y "aguatería Pytyvora" en un texto que ya dice "comisión vecinal" |
| 1.1.2 frente a 3.5.1 | Barrio San Cayetano frente a Kurusu Ñuatí; 15 años frente a "más de diez" |
| 4.2.5 | "Monto fijo más litros sobre la base" frente a CU-008 y CU-012; "plan de pago" frente a la regla de reactivación |
| 1.5.2 frente a 3.10 | El alcance incluye egresos; ningún RF los cubre |
| Secciones vacías | 2.5.2, 3.13, 3.14, 4.2.8 a 4.2.13 (incluye la matriz de trazabilidad), 4.3 a 4.5, capítulos V y VI |

---

## 7. Decisiones que necesito de ti

1. Egresos: ¿incluir facturas por pagar con vencimiento? (sección 5)
2. G2: ¿hacemos el cambio de `PAGO` a `PAGO` + `PAGO_APLICACION`?
3. G3: ¿cuál es el consumo base incluido en el cargo fijo? (depende de la resolución del ERSSAN)
4. G7: ¿se mantiene el "plan de pago" en la tesis o se quita?
5. G15: ¿hay un rol de cobrador?
6. G16: ¿comprobante de cobro o factura?
7. G17: resuelto (solo Básico y Estándar).

---

## 8. Estado de los puntos al cierre del Paso 11M

| Punto | Estado |
|---|---|
| G1 Egresos | Tablas hechas (11F). Faltan los requerimientos y el caso de uso en la tesis |
| G2 Pago a varios comprobantes | Hecho (11G), con saldo a favor y reversion |
| G3 Base incluida | Hecho (11H): `CONSUMO_BASE_M3` obligatorio, 15 para Pytyvora; el precio por m3 adicional sigue pendiente |
| G4 Auditoria automatica | Hecho (11M): un trigger por tabla critica, una fila por columna cambiada, claves nunca registradas, auditoria de la base y vista `V_AUDITORIA` |
| G5 Estado del nodo y ordenes | Hecho (11I): estado de valvula, senal, bateria y firmware en cada lectura; `ORDEN_NODO` con contador anti-repeticion; vista `V_NODO_SEGUIMIENTO` |
| G6 Tasa retributiva | Hecho (11H): tabla por regimen, tipo y tramo de conexiones; 2 % para mas de 200 conexiones; falta confirmar vigencia y umbral con el ERSSAN |
| G7 Plan de pago | Hecho (11J): `PLAN_PAGO`, `PLAN_PAGO_COMPROBANTE`, `PLAN_PAGO_CUOTA`; falta el procedimiento que calcula las cuotas (Paso 13) |
| G8 Migracion historica | A la espera del historico de los 100 usuarios |
| G9 Vistas de reportes | Se hacen junto con los procedimientos (Paso 13) |
| G10 Documentos de la prestadora | Fuera de la base: JavaScript |
| G11 Permiso de plataforma para auditar | Hecho (11M): `AUDITORIA_PLATAFORMA_VER` |
| G12 Configuracion de la pasarela | Hecho el modelo (11L): proveedores, configuracion por prestadora, pedidos y traza. Falta adaptarlo a la guia 1.22 de Bancard y construir el simulador y los adaptadores (Paso 13) |
| G13 Consentimiento y conservacion | Propuesta entregada; implementacion en el 13B |
| G14, G15, G16 | Diferidos |
| G17 Planes | Resuelto: solo Basico y Estandar |
| G18 Direccion de Pytyvora | Pendiente de unificar en la tesis y en `04_caso_pytyvora.sql` |
| G19 Notificar el corte al ERSSAN (Ley, art. 54) | Hecho (11K): fecha y constancia en `EVENTO_SERVICIO` |
| G20 Cargos ocasionales (corte y reposicion, desconexion, medidor) | Hechos los tipos de cargo de desconexion y reconexion; Pytyvora no cobra reposicion; el valor se carga cuando haya tarifa aprobada |
| G21 Intimacion fisica previa al corte | Hecho (11K): `INTIMACION` con telegrama colacionado o nota, plazo de 15 dias habiles y calendario de feriados |
